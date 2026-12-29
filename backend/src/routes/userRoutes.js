const express = require('express');
const validate = require('../middleware/validate');
const { authenticate, requireRole } = require('../middleware/auth');
const { updateUserSchema, changeRoleSchema, listUsersQuerySchema } = require('../validators/userValidators');
const userController = require('../controllers/userController');
const { ROLES } = require('../utils/constants');

const router = express.Router();

router.use(authenticate);

// Admins see the Staff accounts only (enforced in the controller).
router.get('/', requireRole(ROLES.SUPERADMIN, ROLES.ADMIN), validate(listUsersQuerySchema, 'query'), userController.listUsers);

// Spec §2: edit, delete and assign roles — Super Admin only.
router.use(requireRole(ROLES.SUPERADMIN));
router.get('/:id', userController.getUser);
router.patch('/:id', validate(updateUserSchema), userController.updateUser);
router.patch('/:id/role', validate(changeRoleSchema), userController.changeRole);
router.delete('/:id', userController.deleteUser);

module.exports = router;
