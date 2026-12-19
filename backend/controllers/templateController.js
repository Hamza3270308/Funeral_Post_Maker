const Template = require('../models/Template');

// @desc    Get all active templates
// @route   GET /api/templates
// @access  Public (for mobile app)
exports.getTemplates = async (req, res) => {
  try {
    const templates = await Template.find({
      status: 'active',
      thumbnailUrl: { $not: /^user:/i }
    }).sort({ createdAt: -1 });
    res.json(templates);
  } catch (error) {
    res.status(500).json({ message: 'Server Error', error: error.message });
  }
};

// @desc    Get all templates (including drafts)
// @route   GET /api/templates/admin
// @access  Admin (for web dashboard)
exports.getAdminTemplates = async (req, res) => {
  try {
    const templates = await Template.find({
      thumbnailUrl: { $not: /^user:/i }
    }).sort({ createdAt: -1 });
    res.json(templates);
  } catch (error) {
    res.status(500).json({ message: 'Server Error', error: error.message });
  }
};

// @desc    Get single template by ID
// @route   GET /api/templates/:id
// @access  Public
exports.getTemplateById = async (req, res) => {
  try {
    const template = await Template.findById(req.params.id);
    if (!template) {
      return res.status(404).json({ message: 'Template not found' });
    }
    res.json(template);
  } catch (error) {
    res.status(500).json({ message: 'Server Error', error: error.message });
  }
};

// @desc    Create new template
// @route   POST /api/templates
// @access  Admin
exports.createTemplate = async (req, res) => {
  try {
    if (String(req.body?.thumbnailUrl || '').trim().toLowerCase().startsWith('user:')) {
      return res.status(400).json({ message: 'User designs are local-only and cannot be saved to the server' });
    }
    const newTemplate = new Template(req.body);
    const savedTemplate = await newTemplate.save();
    res.status(201).json(savedTemplate);
  } catch (error) {
    res.status(400).json({ message: 'Validation Error', error: error.message });
  }
};

// @desc    Update template
// @route   PUT /api/templates/:id
// @access  Admin
exports.updateTemplate = async (req, res) => {
  try {
    if (String(req.body?.thumbnailUrl || '').trim().toLowerCase().startsWith('user:')) {
      return res.status(400).json({ message: 'User designs are local-only and cannot be saved to the server' });
    }
    const template = await Template.findByIdAndUpdate(
      req.params.id, 
      { $set: req.body, updatedAt: Date.now() }, 
      { new: true, runValidators: true }
    );
    if (!template) {
      return res.status(404).json({ message: 'Template not found' });
    }
    res.json(template);
  } catch (error) {
    res.status(400).json({ message: 'Update Error', error: error.message });
  }
};

// @desc    Delete template
// @route   DELETE /api/templates/:id
// @access  Admin
exports.deleteTemplate = async (req, res) => {
  try {
    const template = await Template.findByIdAndDelete(req.params.id);
    if (!template) {
      return res.status(404).json({ message: 'Template not found' });
    }
    res.json({ message: 'Template removed successfully' });
  } catch (error) {
    res.status(500).json({ message: 'Server Error', error: error.message });
  }
};

// @desc    Track template engagement (view, download, favorite, unfavorite)
// @route   POST /api/templates/:id/track
// @access  Public
exports.trackTemplateAction = async (req, res) => {
  try {
    const { action } = req.body || {};
    const validActions = ['view', 'download', 'favorite', 'unfavorite'];
    if (!validActions.includes(action)) {
      return res.status(400).json({ message: 'Invalid action' });
    }

    const inc = {};
    if (action === 'view') {
      inc.viewsCount = 1;
      inc.recentActivityCount = 1;
    } else if (action === 'download') {
      inc.downloadsCount = 1;
      inc.recentActivityCount = 3;
    } else if (action === 'favorite') {
      inc.favoritesCount = 1;
      inc.recentActivityCount = 2;
    } else if (action === 'unfavorite') {
      inc.favoritesCount = -1;
    }

    const update = { $inc: inc };
    if (action !== 'unfavorite') {
      update.$set = { lastEngagedAt: new Date() };
    }

    const template = await Template.findByIdAndUpdate(
      req.params.id,
      update,
      { new: true }
    );
    if (!template) {
      return res.status(404).json({ message: 'Template not found' });
    }

    if (template.favoritesCount < 0) {
      template.favoritesCount = 0;
      await template.save();
    }

    res.json({
      viewsCount: template.viewsCount || 0,
      downloadsCount: template.downloadsCount || 0,
      favoritesCount: template.favoritesCount || 0,
      recentActivityCount: template.recentActivityCount || 0,
    });
  } catch (error) {
    res.status(500).json({ message: 'Server Error', error: error.message });
  }
};
