import type { NextConfig } from 'next'

const nextConfig: NextConfig = {
  // packages/db is TypeScript source with .ts import specifiers.
  transpilePackages: ['@ai-memory/db'],
  turbopack: {
    rules: {
      '*.css': {
        loaders: ['@tailwindcss/turbopack'],
        as: '*.css',
      },
    },
  },
}

export default nextConfig
