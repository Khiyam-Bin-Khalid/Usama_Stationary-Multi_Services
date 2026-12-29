const express = require('express');
const rateLimit = require('express-rate-limit');
const validate = require('../middleware/validate');
const { authenticate, requireRole } = require('../middleware/auth');
const {
  registerCustomerSchema,
  loginSchema,
  refreshSchema,
  createStaffSchema,
} = require('../validators/authValidators');
const authController = require('../controllers/authController');
const { ROLES } = require('../utils/constants');
const env = require('../config/env');

const router = express.Router();

// Tighter limit than the global /api limiter, specifically on the
// credential-guessing surface (login + customer self-registration).
const bruteForceGuard = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 20,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many attempts. Please try again later.' },
  // Test suites log in dozens of times per process; the limiter is a
  // production safeguard, not something to exercise in unit tests.
  skip: () => env.nodeEnv === 'test',
});

router.post('/register-customer', bruteForceGuard, validate(registerCustomerSchema), authController.registerCustomer);
router.post('/login', bruteForceGuard, validate(loginSchema), authController.login);
router.post('/refresh', validate(refreshSchema), authController.refresh);
router.get('/me', authenticate, authController.me);
// Both map to the same handler with `role` in the body, which stops an Admin
// from creating anything but Staff. `/staff` is the path the app uses.
const adminUp = [authenticate, requireRole(ROLES.SUPERADMIN, ROLES.ADMIN), validate(createStaffSchema)];
router.post('/staff', ...adminUp, authController.createStaffAccount);
router.post('/register-staff', ...adminUp, authController.createStaffAccount);
router.post(
  '/register-admin',
  authenticate,
  requireRole(ROLES.SUPERADMIN),
  validate(createStaffSchema),
  authController.createStaffAccount
);

module.exports = router;
