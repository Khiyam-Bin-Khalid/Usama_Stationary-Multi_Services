const mongoose = require('mongoose');
const { PRODUCT_CATEGORIES } = require('../utils/constants');

const promotionSchema = new mongoose.Schema(
  {
    name: { type: String, required: true, trim: true },
    description: { type: String, trim: true },
    discountType: { type: String, enum: ['percent', 'flat'], required: true },
    discountValue: { type: Number, required: true, min: 0 },
    categories: [{ type: String, enum: Object.values(PRODUCT_CATEGORIES) }],
    products: [{ type: mongoose.Schema.Types.ObjectId, ref: 'Product' }],
    startDate: { type: Date, required: true },
    endDate: { type: Date, required: true },
    isActive: { type: Boolean, default: true },
    createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  },
  { timestamps: true }
);

promotionSchema.methods.isWithinDates = function isWithinDates(at) {
  return at >= this.startDate && at <= this.endDate;
};

promotionSchema.methods.covers = function covers(product) {
  return this.products.some((p) => p.equals(product._id)) || this.categories.includes(product.category);
};

// Discount per unit; never more than the price itself.
promotionSchema.methods.discountFor = function discountFor(price) {
  const discount = this.discountType === 'percent' ? (price * this.discountValue) / 100 : this.discountValue;
  return Math.min(discount, price);
};

module.exports = mongoose.model('Promotion', promotionSchema);
