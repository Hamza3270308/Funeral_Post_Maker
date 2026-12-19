import { cookies } from 'next/headers';
import { NextResponse } from 'next/server';
import { SESSION_COOKIE_NAME, verifySessionToken } from '../../../lib/adminAuth';

// Server-side proxy for dashboard -> backend API calls.
// The browser never sees ADMIN_API_KEY: this route verifies the admin
// session cookie first, then forwards the request with the key attached.
// Unauthenticated calls get 401; a missing key fails closed with 503.

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const BACKEND_URL =
  process.env.BACKEND_INTERNAL_URL ||
  process.env.NEXT_PUBLIC_API_URL ||
  'https://q14c5cff8kaukmncrx1w60rf.31.97.48.137.sslip.io';

async function proxy(req: Request, pathSegments: string[]): Promise<NextResponse> {
  const cookieStore = await cookies();
  const token = cookieStore.get(SESSION_COOKIE_NAME)?.value;
  const session = verifySessionToken(token);
  if (!session.valid) {
    return NextResponse.json({ message: 'Unauthorized' }, { status: 401 });
  }

  const adminApiKey = process.env.ADMIN_API_KEY;
  if (!adminApiKey) {
    return NextResponse.json(
      { message: 'Server auth is not configured for this route' },
      { status: 503 }
    );
  }

  const incoming = new URL(req.url);
  const target = `${BACKEND_URL}/api/${pathSegments.map(encodeURIComponent).join('/')}${incoming.search}`;

  const headers = new Headers();
  const contentType = req.headers.get('content-type');
  if (contentType) headers.set('content-type', contentType);
  const accept = req.headers.get('accept');
  if (accept) headers.set('accept', accept);
  headers.set('authorization', `Bearer ${adminApiKey}`);

  const method = req.method.toUpperCase();
  const hasBody = method !== 'GET' && method !== 'HEAD';
  const body = hasBody ? await req.arrayBuffer() : undefined;

  let upstream: Response;
  try {
    upstream = await fetch(target, {
      method,
      headers,
      body: hasBody && body && body.byteLength > 0 ? body : undefined,
      cache: 'no-store',
    });
  } catch {
    return NextResponse.json({ message: 'Backend unavailable' }, { status: 502 });
  }

  const responseBody = await upstream.arrayBuffer();
  const responseHeaders = new Headers();
  const upstreamContentType = upstream.headers.get('content-type');
  if (upstreamContentType) responseHeaders.set('content-type', upstreamContentType);

  return new NextResponse(responseBody.byteLength > 0 ? responseBody : null, {
    status: upstream.status,
    headers: responseHeaders,
  });
}

type RouteContext = { params: Promise<{ path: string[] }> };

export async function GET(req: Request, ctx: RouteContext) {
  return proxy(req, (await ctx.params).path);
}
export async function POST(req: Request, ctx: RouteContext) {
  return proxy(req, (await ctx.params).path);
}
export async function PUT(req: Request, ctx: RouteContext) {
  return proxy(req, (await ctx.params).path);
}
export async function DELETE(req: Request, ctx: RouteContext) {
  return proxy(req, (await ctx.params).path);
}
