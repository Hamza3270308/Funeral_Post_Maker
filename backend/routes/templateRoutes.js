const express = require('express');
const router = express.Router();
const {
  getTemplates,
  getAdminTemplates,
  getTemplateById,
  createTemplate,
  updateTemplate,
  deleteTemplate,
  trackTemplateAction
} = require('../controllers/templateController');
const {
  requireAdmin,
  requireAdminOrBot,
  enforceBotDraftOnly
} = require('../middleware/auth');

// Public (mobile app): read published admin templates + engagement tracking.
// The app edits a local copy; it never writes templates to this server.
router.get('/', getTemplates);
router.post('/:id/track', trackTemplateAction);

// Admin/bot only. Single-template reads are protected too, so drafts are
// never exposed publicly; the bot may read one template to verify a draft.
router.get('/admin', requireAdmin, getAdminTemplates);
router.get('/:id', requireAdminOrBot, getTemplateById);
router.post('/', requireAdminOrBot, enforceBotDraftOnly, createTemplate);
router.put('/:id', requireAdmin, updateTemplate);
router.delete('/:id', requireAdmin, deleteTemplate);

module.exports = router;
