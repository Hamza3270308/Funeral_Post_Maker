import type { NextConfig } from "next";

const BACKEND_URL = process.env.BACKEND_INTERNAL_URL || process.env.NEXT_PUBLIC_API_URL || 'https://q14c5cff8kaukmncrx1w60rf.31.97.48.137.sslip.io';

const nextConfig: NextConfig = {
  async rewrites() {
    return [
      // NOTE: /api/* is intentionally NOT rewritten here. It is handled by
      // src/app/api/[...path]/route.ts, which verifies the admin session
      // and attaches ADMIN_API_KEY server-side before forwarding.
      {
        source: '/uploads/:path*',
        destination: `${BACKEND_URL}/uploads/:path*`
      },
      {
        source: '/flowers/:path*',
        destination: `${BACKEND_URL}/flowers/:path*`
      }
    ]
  },
  async headers() {
    return [
      {
        source: '/:path*',
        headers: [
          { key: 'Access-Control-Allow-Origin', value: '*' },
          { key: 'Access-Control-Allow-Methods', value: 'GET,OPTIONS,PATCH,DELETE,POST,PUT' },
        ],
      },
    ];
  },
};

export default nextConfig;
