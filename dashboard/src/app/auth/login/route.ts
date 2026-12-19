import { NextResponse } from 'next/server';
import {
  createSessionToken,
  credentialsMatch,
  isAdminConfigured,
  SESSION_COOKIE_NAME,
} from '../../../lib/adminAuth';

export async function POST(req: Request) {
  try {
    const body = await req.json();
    const username = String(body?.username || '').trim();
    const password = String(body?.password || '');

    if (!isAdminConfigured()) {
      return NextResponse.json(
        { error: 'Admin login is not configured on the server' },
        { status: 503 }
      );
    }
    if (!credentialsMatch(username, password)) {
      return NextResponse.json(
        { error: 'Invalid admin username or password' },
        { status: 401 }
      );
    }

    const token = createSessionToken(username);
    if (!token) {
      return NextResponse.json(
        { error: 'Admin login is not configured on the server' },
        { status: 503 }
      );
    }
    const res = NextResponse.json({ ok: true, username });
    res.cookies.set(SESSION_COOKIE_NAME, token, {
      httpOnly: true,
      secure: process.env.NODE_ENV === 'production',
      sameSite: 'lax',
      path: '/',
      maxAge: 7 * 24 * 60 * 60,
    });
    return res;
  } catch {
    return NextResponse.json({ error: 'Invalid request' }, { status: 400 });
  }
}
