const Promotion = require('../models/Promotion');
const AppError = require('../utils/AppError');
const { round2 } = require('../utils/money');

/**
 * What [promotion] takes off each line. Rounded per line so the line discounts
 * always add up to exactly the total discount (reports rely on this).
 */
function applyPromotion(promotion, items, products) {
  const lineDiscounts = items.map(({ productId, quantity, unitPrice }) =>
    promotion.covers(products.get(productId)) ? round2(promotion.discountFor(unitPrice) * quantity) : 0
  );
  return { promotion, lineDiscounts, discountTotal: round2(lineDiscounts.reduce((sum, d) => sum + d, 0)) };
}

const noPromotion = (items) => ({ promotion: null, lineDiscounts: items.map(() => 0), discountTotal: 0 });

/**
 * Evaluates every currently-active promotion against the cart and returns
 * the one that yields the largest total discount (SRS models promotions as
 * seasonal storewide/category deals, not stackable promo codes, so exactly
 * one is applied per order or counter sale). The POS app mirrors this rule in
 * app/lib/data/models/promotion.dart.
 *
 * `items` are { productId, quantity, unitPrice }.
 */
async function pickBestPromotion(items, products) {
  const now = new Date();
  const active = await Promotion.find({ isActive: true, startDate: { $lte: now }, endDate: { $gte: now } }).sort({ _id: 1 });
  let best = noPromotion(items);
  for (const promotion of active) {
    const applied = applyPromotion(promotion, items, products);
    if (applied.discountTotal > best.discountTotal) best = applied;
  }
  return best;
}

/**
 * The discount a till already gave while offline. The customer has paid, so
 * this follows what the till applied (nothing, when `promotionId` is null)
 * even if the deal was switched off, or a new one added, before the sync.
 */
async function promotionUsedOffline({ promotionId, soldAt, items, products }) {
  if (!promotionId) return noPromotion(items);
  const promotion = await Promotion.findById(promotionId);
  if (!promotion || !promotion.isWithinDates(soldAt)) {
    throw new AppError(400, 'The deal used on this sale was not running when it was made');
  }
  return applyPromotion(promotion, items, products);
}

module.exports = { pickBestPromotion, promotionUsedOffline };
