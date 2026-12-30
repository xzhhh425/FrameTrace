import { defineConfig } from '@playwright/test'

const remote = process.env.FRAME_TRACE_URL
const port = Number(process.env.PORT || 49327)
export default defineConfig({
  testDir: 'test',
  testMatch: '**/*.spec.ts',
  timeout: 120000,
  expect: { timeout: 30000 },
  workers: 1,
  use: {
    baseURL: remote || 'http://127.0.0.1:' + port + '/FrameTrace/',
    locale: 'zh-CN',
    acceptDownloads: true,
    screenshot: 'only-on-failure',
  },
  projects: [
    { name: 'Chromium', use: { browserName: 'chromium', viewport: { width: 1440, height: 900 } } },
    {
      name: 'WebKit',
      use: {
        browserName: 'webkit',
        viewport: { width: 390, height: 844 },
        isMobile: true,
        hasTouch: true,
        deviceScaleFactor: 2,
      },
    },
  ],
  webServer: remote
    ? undefined
    : { command: 'node tools/serve.mjs', env: { PORT: String(port) }, port, timeout: 20000 },
})
