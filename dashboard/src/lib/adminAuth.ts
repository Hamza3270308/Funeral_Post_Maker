import crypto from 'crypto';

export const SESSION_COOKIE_NAME = 'fpm_admin_session';

// Admin credentials come only from the environment. There are no
// fallback/default credentials: if any variable is missing, login
// fails closed (503) and no session token can be created or verified.
export function getAdminCredentials(): { username: string; password: string } | null {
  const username = process.env.ADMIN_USERNAME;
  const password = process.env.ADMIN_PASSWORD;
  if (!username || !password) return null;
  return { username, password };
}

export function isAdminConfigured(): boolean {
  return Boolean(
    process.env.ADMIN_USERNAME &&
      process.env.ADMIN_PASSWORD &&
      process.env.ADMIN_SESSION_SECRET
  );
}

function getSecret(): string | null {
  return process.env.ADMIN_SESSION_SECRET || null;
}

function timingSafeStringEqual(a: string, b: string): boolean {
  const hashA = crypto.createHash('sha256').update(a).digest();
  const hashB = crypto.createHash('sha256').update(b).digest();
  return crypto.timingSafeEqual(hashA, hashB);
}

export function credentialsMatch(username: string, password: string): boolean {
  const expected = getAdminCredentials();
  if (!expected) return false;
  // Compare both fields without early exit.
  const userOk = timingSafeStringEqual(username, expected.username);
  const passOk = timingSafeStringEqual(password, expected.password);
  return userOk && passOk;
}

export function createSessionToken(username: string): string | null {
  const secret = getSecret();
  if (!secret) return null;
  const expiresAt = Date.now() + 7 * 24 * 60 * 60 * 1000; // 7 days
  const payload = Buffer.from(JSON.stringify({ u: username, exp: expiresAt })).toString('base64url');
  const sig = crypto.createHmac('sha256', secret).update(payload).digest('base64url');
  return `${payload}.${sig}`;
}

export function verifySessionToken(token: string | undefined | null): { valid: boolean; username?: string } {
  const secret = getSecret();
  if (!secret) return { valid: false };
  if (!token || !token.includes('.')) return { valid: false };
  const [payload, sig] = token.split('.');
  if (!payload || !sig) return { valid: false };

  const expectedSig = crypto.createHmac('sha256', secret).update(payload).digest('base64url');
  const sigBuf = Buffer.from(sig);
  const expectedBuf = Buffer.from(expectedSig);
  if (sigBuf.length !== expectedBuf.length || !crypto.timingSafeEqual(sigBuf, expectedBuf)) {
    return { valid: false };
  }

  try {
    const decoded = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
    if (!decoded?.u || !decoded?.exp || Date.now() > decoded.exp) {
      return { valid: false };
    }
    return { valid: true, username: String(decoded.u) };
  } catch {
    return { valid: false };
  }
}
