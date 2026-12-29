const Sale = require('../models/Sale');
const Product = require('../models/Product');
const AppError = require('../utils/AppError');
const { applyStockChange } = require('./inventoryService');
const { generateInvoiceNumber } = require('../utils/invoiceNumber');
const { currentOpenShift } = require('./shiftService');
const { pickBestPromotion, promotionUsedOffline } = require('./promotionService');
const { round2 } = require('../utils/money');
const { INVENTORY_LOG_TYPES, JOB_STATUSES } = require('../utils/constants');

/**
 * Creates a POS sale. Idempotent by clientTxnId so a sale queued offline and
 * pushed more than once (retry after a dropped connection) is never double-
 * counted — a repeat call just returns the already-recorded sale.
 *
 * The best active promotion is applied, as for online orders. `offlinePromotion`
 * ({ promotionId }) replaces that for sales a till already completed offline.
 * `expectedTotal` is what the till showed the customer: if prices or deals have
 * changed since, the sale is refused rather than recorded at another amount.
 *
 * Note: without a MongoDB replica set there is no multi-document transaction
 * available, so stock sufficiency is checked up-front for all items before
 * any stock is decremented. This narrows, but does not eliminate, the race
 * window under concurrent sales of the same item — acceptable for a single
 * counter/branch deployment; revisit with transactions if scaling to a
 * multi-terminal, high-concurrency setup.
 */
async function createSale({
  clientTxnId,
  items,
  paymentMethod,
  taxRate,
  branch,
  recordedOffline,
  cashierId,
  cashierRole,
  soldAt,
  expectedTotal,
  offlinePromotion,
}) {
  const existing = await Sale.findOne({ clientTxnId });
  if (existing) return { sale: existing, alreadyExisted: true };

  const products = await Product.find({ _id: { $in: items.map((i) => i.product) } });
  const productMap = new Map(products.map((p) => [p._id.toString(), p]));

  const saleItems = items.map(({ product: productId, quantity }) => {
    const product = productMap.get(productId);
    if (!product) throw new AppError(404, `Product not found: ${productId}`);
    if (!product.isMadeToOrder && product.currentStock < quantity) {
      throw new AppError(400, `Insufficient stock for ${product.name} (have ${product.currentStock}, need ${quantity})`);
    }
    const lineTotal = Number((product.price * quantity).toFixed(2));
    return {
      product: product._id,
      name: product.name,
      sku: product.sku,
      imageUrl: product.imageUrl,
      category: product.category,
      unitPrice: product.price,
      quantity,
      lineTotal,
      jobStatus: product.isMadeToOrder ? JOB_STATUSES.QUEUED : JOB_STATUSES.NONE,
    };
  });

  // Offline sales keep the time they really happened so they count on the
  // right day in reports. A device clock ahead of the server can't date a
  // sale in the future.
  const now = new Date();
  const saleTime = soldAt && new Date(soldAt) < now ? new Date(soldAt) : now;

  const lines = saleItems.map((i) => ({ productId: i.product.toString(), quantity: i.quantity, unitPrice: i.unitPrice }));
  const { promotion, lineDiscounts, discountTotal } = offlinePromotion
    ? await promotionUsedOffline({ ...offlinePromotion, soldAt: saleTime, items: lines, products: productMap })
    : await pickBestPromotion(lines, productMap);
  saleItems.forEach((item, i) => {
    item.discount = lineDiscounts[i];
  });

  const subtotal = round2(saleItems.reduce((sum, i) => sum + i.lineTotal, 0));
  const taxAmount = round2(((subtotal - discountTotal) * taxRate) / 100);
  const total = round2(subtotal - discountTotal + taxAmount);
  if (expectedTotal !== undefined && Math.abs(total - expectedTotal) > 0.01 * (saleItems.length + 1)) {
    throw new AppError(409, `Prices or deals have changed: the total is now Rs. ${total}. Check the cart and try again.`);
  }

  for (const item of saleItems) {
    const product = productMap.get(item.product.toString());
    if (!product.isMadeToOrder) {
      await applyStockChange({
        productId: item.product,
        category: item.category, // spec §4.1: decrement within the product's own category
        delta: -item.quantity,
        type: INVENTORY_LOG_TYPES.SALE,
        reference: clientTxnId,
        reason: 'POS sale',
        actor: cashierId,
        actorRole: cashierRole,
        branch,
      });
    }
  }

  // Only attach to the open shift if the sale happened during it; a sale from
  // before this shift opened must not land in this drawer's cash count.
  const openShift = await currentOpenShift(cashierId);
  const shift = openShift && openShift.openedAt <= saleTime ? openShift : null;

  const sale = await Sale.create({
    clientTxnId,
    shift: shift ? shift._id : undefined,
    invoiceNumber: generateInvoiceNumber('INV'),
    items: saleItems,
    subtotal,
    discountTotal,
    promotion: promotion ? promotion._id : undefined,
    promotionName: promotion ? promotion.name : undefined,
    taxRate,
    taxAmount,
    total,
    paymentMethod,
    cashier: cashierId,
    branch,
    recordedOffline: Boolean(recordedOffline),
    createdAt: saleTime,
  });

  return { sale, alreadyExisted: false };
}

module.exports = { createSale };
