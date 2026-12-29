const { app, request, loginAs } = require('./helpers');
const Sale = require('../src/models/Sale');
const Order = require('../src/models/Order');
const Product = require('../src/models/Product');
const Promotion = require('../src/models/Promotion');
const { ROLES } = require('../src/utils/constants');
const { stripeLineItems } = require('../src/services/paymentService');
const { startOfShopDay } = require('../src/utils/shopTime');

const DAY = 86400000;
const send = (method, url, token, body) => request(app)[method](url).set('Authorization', `Bearer ${token}`).send(body);

async function setup({ promo = {}, price = 100 } = {}) {
  const { token, user } = await loginAs(ROLES.ADMIN);
  const pen = (await send('post', '/api/products', token, { name: 'Pen', category: 'stationery', price, currentStock: 100 })).body.product;
  const ball = (await send('post', '/api/products', token, { name: 'Ball', category: 'sports', price: 500, currentStock: 100 })).body.product;
  const promotion = await Promotion.create({
    name: 'Winter deal', discountType: 'percent', discountValue: 10, categories: ['stationery'],
    startDate: new Date(Date.now() - DAY), endDate: new Date(Date.now() + DAY), createdBy: user._id, ...promo,
  });
  return { token, user, pen, ball, promotion };
}

describe('Counter promotions', () => {
  test('a sale gets the active deal on the covered lines, and reports show net revenue', async () => {
    const { token, pen, ball, promotion } = await setup();
    const res = await send('post', '/api/sales', token, {
      clientTxnId: 'promo-sale-1', items: [{ product: pen._id, quantity: 2 }, { product: ball._id, quantity: 1 }], taxRate: 10, expectedTotal: 748,
    });
    expect(res.status).toBe(201);
    expect(res.body.sale).toMatchObject({
      subtotal: 700, discountTotal: 20, taxAmount: 68, total: 748, promotion: promotion._id.toString(), promotionName: 'Winter deal',
    });
    expect(res.body.sale.items.map((i) => i.discount)).toEqual([20, 0]);

    const { summary } = (await send('get', '/api/reports/sales?source=pos', token)).body;
    expect(summary).toMatchObject({ totalRevenue: 680, totalTax: 68 });
    const { products } = (await send('get', '/api/reports/products', token)).body;
    expect(products.find((p) => p.name === 'Pen').revenue).toBe(180);
    const { categories } = (await send('get', '/api/reports/categories', token)).body;
    expect(categories.find((c) => c.category === 'stationery').revenue).toBe(180);
  });

  test('a total that differs from what the till showed is refused and stock is untouched', async () => {
    const { token, pen } = await setup();
    const body = { clientTxnId: 'promo-sale-2', items: [{ product: pen._id, quantity: 2 }], expectedTotal: 200 };
    const res = await send('post', '/api/sales', token, body);
    expect(res.status).toBe(409);
    expect(res.body.error).toMatch(/180/);
    expect((await Product.findById(pen._id)).currentStock).toBe(100);
  });

  test('a discount never exceeds the price', async () => {
    const { token, pen } = await setup({ promo: { discountValue: 150 } });
    const res = await send('post', '/api/sales', token, { clientTxnId: 'promo-sale-3', items: [{ product: pen._id, quantity: 1 }] });
    expect(res.body.sale.total).toBe(0);
  });

  test('offline sales keep exactly the discount the till gave', async () => {
    const { token, pen, promotion } = await setup({ promo: { isActive: false } });
    const sale = (id, extra) => ({ clientTxnId: id, items: [{ product: pen._id, quantity: 1 }], soldAt: new Date(Date.now() - 60000), ...extra });
    await Promotion.create({ ...promotion.toObject(), _id: undefined, name: 'New deal', discountValue: 50, isActive: true });

    const { results } = (await send('post', '/api/sync/push', token, {
      sales: [
        sale('offline-deal-1', { promotion: promotion._id }), // switched off since
        sale('offline-deal-2', { promotion: null }), // sold at full price before the till knew of the new deal
        sale('offline-deal-3', { promotion: promotion._id, soldAt: new Date(Date.now() - 3 * DAY) }), // before it began
      ],
    })).body;
    expect(results.map((r) => r.status)).toEqual(['ok', 'ok', 'error']);
    expect(results[0].sale.total).toBe(90);
    expect(results[1].sale.total).toBe(100);
  });
});

describe('Report figures', () => {
  test('online revenue excludes discounts, also on orders from before per-line discounts', async () => {
    const { token, pen, ball } = await setup();
    const { token: customer } = await loginAs(ROLES.CUSTOMER);
    const order = (await send('post', '/api/orders', customer, {
      items: [{ product: pen._id, quantity: 1 }, { product: ball._id, quantity: 1 }], paymentMethod: 'cash_on_delivery',
      delivery: { address: { line1: '1 St', city: 'Kotli', phone: '0300' } },
    })).body.order;
    await send('patch', `/api/orders/${order._id}/status`, token, { status: 'confirmed' });
    const revenue = async () => (await send('get', '/api/reports/sales?source=online', token)).body.summary.totalRevenue;
    expect(await revenue()).toBe(590);

    await Order.updateOne({ _id: order._id }, { $unset: { 'items.0.discount': 1, 'items.1.discount': 1 } });
    expect(await revenue()).toBe(590);
  });

  test('a sale at 2 am in Pakistan counts on that day, not the previous UTC day', async () => {
    const { token, pen } = await setup();
    await send('post', '/api/sales', token, { clientTxnId: 'night-sale-1', items: [{ product: pen._id, quantity: 1 }] });
    await Sale.collection.updateOne({ clientTxnId: 'night-sale-1' }, { $set: { createdAt: new Date('2026-11-30T21:00:00Z') } });
    const bucket = async (period) => (await send('get', `/api/reports/sales?source=pos&period=${period}`, token)).body.buckets[0].date;
    expect(await bucket('daily')).toBe('2026-12-01');
    expect(await bucket('monthly')).toBe('2026-12-01');
  });

  test('the shop day starts at midnight in Pakistan', () => {
    expect(startOfShopDay(new Date('2026-12-27T19:00:00Z')).toISOString()).toBe('2026-12-27T19:00:00.000Z');
    expect(startOfShopDay(new Date('2026-12-27T18:59:59.500Z')).toISOString()).toBe('2026-12-26T19:00:00.000Z');
  });
});

describe('Card payment amount', () => {
  const charged = (lines) => lines.reduce((sum, l) => sum + l.price_data.unit_amount * l.quantity, 0);

  test('includes discount, tax and delivery, to the paisa', () => {
    const lines = stripeLineItems({
      items: [
        { name: 'Pen', sku: 'STN-1', quantity: 3, lineTotal: 100, discount: 10 },
        { name: 'Pad', quantity: 3, lineTotal: 100, discount: 0 },
      ],
      taxAmount: 9.5, deliveryFee: 150, total: 349.5,
    });
    expect(charged(lines)).toBe(34950);
    expect(lines.map((l) => [l.price_data.product_data.name, l.quantity])).toEqual([['Pen', 3], ['3 × Pad', 1], ['Tax', 1], ['Delivery', 1]]);
  });

  test('matches the total of a real order', async () => {
    const { pen, ball } = await setup({ price: 33.33 });
    const { token: customer } = await loginAs(ROLES.CUSTOMER);
    const { order } = (await send('post', '/api/orders', customer, {
      items: [{ product: pen._id, quantity: 7 }, { product: ball._id, quantity: 2 }], paymentMethod: 'cash_on_delivery',
      delivery: { address: { line1: '1 St', city: 'Kotli', phone: '0300' } },
    })).body;
    expect(order.discountTotal).toBeGreaterThan(0);
    expect(charged(stripeLineItems(order))).toBe(Math.round(order.total * 100));
  });

  test('refuses to charge an amount that is not the order total', () => {
    expect(() => stripeLineItems({ items: [{ name: 'Pen', quantity: 1, lineTotal: 100 }], total: 90 })).toThrow(/does not match/);
  });
});

test('admins create and list staff only', async () => {
  const { token } = await loginAs(ROLES.ADMIN);
  await loginAs(ROLES.SUPERADMIN);
  const account = (role) => ({ name: 'New Person', email: `${role}.new@example.com`, password: 'Password123', role });
  const staff = await send('post', '/api/auth/staff', token, account('staff'));
  expect(staff.status).toBe(201);
  expect((await send('post', '/api/auth/staff', token, account('admin'))).status).toBe(403);
  expect((await send('post', '/api/auth/register-admin', token, account('staff'))).status).toBe(403);

  for (const query of ['', '?role=admin', '?role=customer']) {
    const { users } = (await send('get', `/api/users${query}`, token)).body; // eslint-disable-line no-await-in-loop
    expect(users.map((u) => u.role)).toEqual(['staff']);
  }
  const url = `/api/users/${staff.body.user._id}`;
  expect((await send('patch', url, token, { isActive: false })).status).toBe(403);
  expect((await send('patch', `${url}/role`, token, { role: 'admin' })).status).toBe(403);
  expect((await send('delete', url, token)).status).toBe(403);
});
