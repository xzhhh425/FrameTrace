import { devices, expect, test } from '@playwright/test'
import { mkdtemp, readFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { strFromU8, unzipSync } from 'fflate'

// The Android user agent makes the decoder copy each frame through a canvas.
// Resizing a desktop browser alone never exercises this path.
for (const [kind, chrome, safari] of [
  ['phone', 'Pixel 7', 'iPhone 13'],
  ['tablet', 'Galaxy Tab S9 landscape', 'iPad Pro 11 landscape'],
]) {
  test(
    kind + ' profile, offline cold start, alignment, report and import',
    async ({ playwright, browserName, baseURL }) => {
      const android = browserName === 'chromium'
      const device = devices[android ? chrome : safari]
      const profile = await mkdtemp(join(tmpdir(), 'frametrace-mobile-'))
      try {
        for (const offline of [false, true]) {
          const context = await playwright[browserName].launchPersistentContext(profile, {
            ...device,
            channel: android ? 'chromium' : undefined,
            locale: 'zh-CN',
            offline,
          })
          try {
            const page = context.pages()[0] ?? (await context.newPage())
            const response = await page.goto(baseURL!)
            if (offline) expect(response?.fromServiceWorker()).toBe(true)
            await expect(page.locator('#install')).toHaveClass(/ready/)
            await expect(page.locator('#splash[hidden], #boot-action:visible')).toHaveCount(1)
            expect(
              await page.locator('#splash').isHidden(),
              await page.locator('#boot-info').innerText(),
            ).toBe(true)
            await expect(page.locator('#frame-b')).toHaveText('#137')
            await expect(page.locator('#issue-count')).toHaveText('3')
            if (!offline) {
              if (android) {
                const devtools = await context.newCDPSession(page)
                const { installabilityErrors } = await devtools.send('Page.getInstallabilityErrors')
                expect(installabilityErrors).toEqual([])
              }
              continue
            }
            await page.locator('#align').tap()
            await expect(page.locator('#frame-a')).toHaveText('#143')
            await expect(page.locator('#caption')).toContainText(/0\.7\d+ → 0\.99/)
            await page.locator('#export').tap()
            await page.locator('#make').tap()
            await expect(page.locator('#download')).toBeVisible()
            const downloaded = page.waitForEvent('download')
            await page.locator('#download').tap()
            const file = await downloaded
            const archive = unzipSync(await readFile(await file.path()))
            const report = JSON.parse(strFromU8(archive['manifest.json']))
            expect(report.pixelPairs).toBe(288)
            expect(report.findings.map((f: { kind: string }) => f.kind)).toEqual([
              'offset',
              'freeze',
              'audio',
            ])
            expect(report.findings[0].offsetFrames).toBe(6)
            if (android) expect(report.A.files[0].pixelFormat).toMatch(/^(RGB|BGR)[AX]$/)
            await page.locator('#report [data-close]').tap()
            await page.locator('#new').tap()
            const original = resolve('../Resources/Example/越岭 · 原片.mp4')
            for (const input of ['#input-a', '#input-b']) await page.locator(input).setInputFiles(original)
            await page.locator('#start').tap()
            await expect(page.locator('#issue-count')).toHaveText('0')
            await expect(page.locator('#score')).toHaveText('1.00000')
            await expect(page.locator('#panel')).toContainText('逐字节一致')
          } finally {
            await context.close()
          }
        }
      } finally {
        await rm(profile, { recursive: true })
      }
    },
  )
}
