const crypto = require('crypto');

// API-key auth for admin/bot routes.
// - ADMIN_API_KEY: full admin (dashboard proxy attaches it server-side).
// - BOT_API_KEY: draft-only automation (create drafts, upload images,
//   read a single template for verification). It cannot publish,
//   update, delete, or list admin templates.
// Protected routes fail closed: 503 when no allowed key is configured,
// 401 for a missing/wrong key, 403 for a valid key of the wrong role.

function hashKey(value) {
  return crypto.createHash('sha256').update(String(value)).digest();
}

function keysMatch(provided, expected) {
  if (!provided || !expected) return false;
  return crypto.timingSafeEqual(hashKey(provided), hashKey(expected));
}

function extractKey(req) {
  const auth = req.get('authorization') || '';
  if (auth.toLowerCase().startsWith('bearer ')) {
    return auth.slice(7).trim();
  }
  const headerKey = req.get('x-api-key');
  return headerKey ? headerKey.trim() : '';
}

function configuredKeys() {
  return {
    admin: process.env.ADMIN_API_KEY || '',
    bot: process.env.BOT_API_KEY || '',
  };
}

// Returns 'admin' | 'bot' | null for the key on this request.
function roleForRequest(req) {
  const provided = extractKey(req);
  if (!provided) return null;
  const keys = configuredKeys();
  if (keys.admin && keysMatch(provided, keys.admin)) return 'admin';
  if (keys.bot && keysMatch(provided, keys.bot)) return 'bot';
  return null;
}

function requireRoles(allowedRoles) {
  return (req, res, next) => {
    const keys = configuredKeys();
    const anyAllowedConfigured = allowedRoles.some((role) => Boolean(keys[role]));
    if (!anyAllowedConfigured) {
      return res.status(503).json({
        message: 'Server auth is not configured for this route',
      });
    }
    const role = roleForRequest(req);
    if (!role) {
      return res.status(401).json({ message: 'Unauthorized' });
    }
    if (!allowedRoles.includes(role)) {
      return res.status(403).json({ message: 'Forbidden for this API key' });
    }
    req.authRole = role;
    return next();
  };
}

const requireAdmin = requireRoles(['admin']);
const requireAdminOrBot = requireRoles(['admin', 'bot']);

// Bot keys may only ever create drafts of admin templates. User designs
// are local-only on the phone and must never reach this backend.
function enforceBotDraftOnly(req, res, next) {
  if (req.authRole === 'bot') {
    const thumb = String((req.body && req.body.thumbnailUrl) || '')
      .trim()
      .toLowerCase();
    if (thumb.startsWith('user:')) {
      return res.status(403).json({
        message: 'User designs are local-only and cannot be saved to the server',
      });
    }
    if (req.body && typeof req.body === 'object') {
      req.body.status = 'draft';
    }
  }
  return next();
}

module.exports = {
  requireAdmin,
  requireAdminOrBot,
  requireRoles,
  enforceBotDraftOnly,
  roleForRequest,
};
