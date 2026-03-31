/// <reference types="vitest" />
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig(({ command }) => ({
  plugins: [react()],

  // In production builds, assets are served from /app/ (Phoenix static path).
  // In dev, Vite serves from root so proxy paths work cleanly.
  base: command === 'build' ? '/app/' : '/',

  build: {
    outDir: '../priv/static/app',
    emptyOutDir: true,
    minify: false,
  },

  test: {
    include: ['src/**/*.test.ts'],
  },

  server: {
    port: 5173,
    proxy: {
      '/api': {
        target: 'http://localhost:4000',
        changeOrigin: true,
      },
      '/worksheets': {
        target: 'http://localhost:4000',
        changeOrigin: true,
      },
      '/socket': {
        target: 'ws://localhost:4000',
        ws: true,
      },
    },
  },
}))
