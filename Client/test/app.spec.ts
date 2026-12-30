import { test, expect } from '@playwright/test'
import type { Page } from '@playwright/test'
import { createHash } from 'node:crypto'
import { readFile, writeFile } from 'node:fs/promises'
import { pathToFileURL } from 'node:url'
import { resolve } from 'node:path'
import { unzipSync, strFromU8 } from 'fflate'

const sample = (name: string) => resolve('../Resources/Example/越岭 · ' + name + '.mp4')
const errors = new Map<Page, string[]>()

async function open(page: Page) {
  await page.goto('./')
  await expect(page.locator('#frame-b')).toHaveText('#137')
  await expect(page.locator('#splash')).toBeHidden()
  await expect(page.locator('#issue-count')).toHaveText('3')
  await expect(page.locator('#score')).toHaveText('0.78732')
  await expect(page.locator('#mean')).toHaveText('0.94028')
  await expect(page.locator('#min')).toHaveText('0.78517')
  await expect(page.locator('#install')).toHaveClass(/ready/)
}
test.beforeEach(async ({ page, context, baseURL }) => {
  const events: string[] = []
  errors.set(page, events)
  page.on('pageerror', (event) => events.push(event.message))
  context.on('request', (request) => {
    if (!/^https?:/.test(request.url())) return
    if (request.method() !== 'GET' || !request.url().startsWith(baseURL!))
      events.push(request.method() + ' ' + request.url())
  })
})
test.afterEach(async ({ page }) => {
  expect(errors.get(page)).toEqual([])
  errors.delete(page)
})

test('offline restart, accurate seeking, view modes and controls', async ({ page, context }) => {
  await open(page)
  await context.setOffline(true)
  await open(page)
  const cases = page.locator('#panel .card')
  await expect(cases.nth(0)).toContainText('137–208')
  await expect(cases.nth(1)).toContainText('208–214')
  await expect(cases.nth(2)).toContainText('提前 320 ms')
  const pixel = () =>
    page.locator('#screen').evaluate((canvas: HTMLCanvasElement) => {
      const ctx = canvas.getContext('2d')!
      const data = ctx.getImageData(0, 0, canvas.width, canvas.height).data
      let sum = 0
      for (let i = 0; i < data.length; i += 32) sum += data[i] + data[i + 1] + data[i + 2]
      return sum
    })
  const wipe = await pixel()
  expect(wipe).toBeGreaterThan(10000)
  await page.locator('#wipe').fill('850')
  await expect(page.locator('#wipe')).toHaveValue('850')
  expect(await pixel()).not.toBe(wipe)
  const states = new Set([wipe])
  for (const mode of ['side', 'heat', 'diff']) {
    await page.locator('[data-mode=' + mode + ']').click()
    states.add(await pixel())
  }
  expect(states.size).toBe(4)
  const raw = await pixel()
  await page.locator('#align').click()
  await expect(page.locator('#frame-a')).toHaveText('#143')
  await expect(page.locator('#caption')).toContainText('0.78732 → 0.99362')
  expect(await pixel()).toBeLessThan(raw)
  await page.locator('#align').click()
  await expect(page.locator('#frame-a')).toHaveText('#137')
  await page.locator('[data-mode=wipe]').click()
  await cases.nth(1).click()
  await expect(page.locator('#frame-b')).toHaveText('#208')
  await page.locator('#next').click()
  await expect(page.locator('#frame-b')).toHaveText('#209')
  await page.locator('#back').click()
  await expect(page.locator('#frame-b')).toHaveText('#208')
  await cases.nth(2).click()
  await expect(page.locator('#frame-b')).toHaveText('#281')
  await page.locator('#goto').click()
  await page.locator('#position').fill('289')
  await page.locator('#seek').click()
  await expect(page.locator('#jump-error')).toBeVisible()
  await page.locator('#position').fill('00:05.667')
  await page.locator('#seek').click()
  await expect(page.locator('#frame-b')).toHaveText('#137')
  await page.locator('#play').click()
  await expect(page.locator('#frame-b')).not.toHaveText('#137')
  await page.locator('#play').click()
  await page.locator('#focus').click()
  await expect(page.locator('aside')).toBeHidden()
  await page.locator('#focus').click()
  await page.locator('#worst').click()
  await expect(page.locator('#score')).toHaveText('0.78517')
})

test('export includes evidence and checksums, notes safe in offline HTML', async ({ page, context }, testInfo) => {
  await open(page)
  await context.setOffline(true)
  const note = '人工复核 </script><script>document.title="unsafe"</script> $& & < >'
  await page.locator('#mark').click()
  await page.locator('#note').fill(note)
  await page.locator('#save-mark').click()
  await expect(page.locator('#panel .card')).toContainText(note)
  for (const images of [true, false]) {
    await page.locator('#export').click()
    await page.locator('#images').setChecked(images)
    await page.locator('#make').click()
    await expect(page.locator('#download')).toBeVisible()
    const download = page.waitForEvent('download')
    await page.locator('#download').click()
    const artifact = await download
    const bytes = await readFile(await artifact.path())
    const zip = unzipSync(bytes)
    expect(Object.keys(zip).sort()).toEqual(
      ['SHA256SUMS', 'frames.csv', 'manifest.json', '报告.html', '结论.md'].sort(),
    )
    for (const row of strFromU8(zip.SHA256SUMS).trim().split('\n')) {
      const [value, name] = row.split('  ')
      expect(createHash('sha256').update(zip[name]).digest('hex')).toBe(value)
    }
    const m = JSON.parse(strFromU8(zip['manifest.json']))
    expect(m.decodedPairs).toBe(288)
    expect(m.findings.map((f: any) => [f.kind, f.firstFrame, f.lastFrame, f.offsetFrames])).toEqual([
      ['offset', 137, 208, 6],
      ['freeze', 208, 214, 0],
      ['audio', 281, 288, 0],
    ])
    expect(m.A.files[0].sha256).toBe(
      createHash('sha256')
        .update(await readFile(sample('原片')))
        .digest('hex'),
    )
    expect(m.marks[0].note).toBe(note)
    const rows = strFromU8(zip['frames.csv']).trim().split('\n')
    expect(rows).toHaveLength(289)
    expect(rows[137].split(',')[12]).toBe('6')
    const text = strFromU8(zip['报告.html'])
    expect(text).not.toContain(note)
    expect(text).not.toContain('/Users/')
    expect(text.includes('"alignedA":"')).toBe(images)
    expect(text.includes('"heat":"')).toBe(images)
    const path = testInfo.outputPath('review-' + images + '.html')
    await writeFile(path, zip['报告.html'])
    const other = await context.newPage()
    await other.goto(pathToFileURL(path).href)
    await expect(other.locator('#findings')).toContainText(note)
    await expect(other).not.toHaveTitle('unsafe')
    if (images) {
      await other.locator('#align').click()
      await expect(other.locator('#instruction')).toContainText('0.99362')
      await expect
        .poll(() => other.locator('#a').evaluate((img: HTMLImageElement) => img.naturalWidth))
        .toBeGreaterThan(0)
    } else await expect(other.locator('#hint')).toHaveText('此报告未包含画面')
    await other.close()
    await page.locator('#report [data-close]').click()
  }
})

test('narrow phones, tablet, landscape and desktop have reachable controls', async ({ page }) => {
  await open(page)
  for (const [width, height] of [
    [320, 568],
    [360, 800],
    [390, 844],
    [430, 932],
    [568, 320],
    [844, 390],
    [768, 1024],
    [820, 1180],
    [1024, 768],
    [1280, 720],
    [1440, 900],
  ]) {
    await page.setViewportSize({ width, height })
    await page.evaluate(
      () => new Promise<void>((ok) => requestAnimationFrame(() => requestAnimationFrame(() => ok()))),
    )
    const overflow = await page.evaluate(() =>
      [
        ...document.querySelectorAll(
          'body,header,main,.editor,.toolbar,.transport,#tabs,#panel,aside,.timeline,.options,.cluster,.timing',
        ),
      ]
        .filter((el) => el.scrollWidth > el.clientWidth + 2)
        .map((n) => n.id || n.className || n.tagName),
    )
    expect(overflow, 'width ' + width).toEqual([])
    for (const id of ['play', 'align', 'new', 'export', 'screen']) {
      const rect = await page.locator('#' + id).boundingBox()
      expect(rect, id + ' ' + width).not.toBeNull()
      expect(rect!.x).toBeGreaterThanOrEqual(-1)
      expect(rect!.x + rect!.width).toBeLessThanOrEqual(width + 1)
    }
  }
})

test('offline local import, failed/cancelled scan retains previous result', async ({ page, context }) => {
  await open(page)
  await context.setOffline(true)
  await page.locator('#new').click()
  await page.locator('#input-a').setInputFiles(sample('原片'))
  await page
    .locator('#input-b')
    .setInputFiles({ name: 'bad.mp4', mimeType: 'video/mp4', buffer: Buffer.from('broken') })
  await page.locator('#start').click()
  await expect(page.locator('#message-body')).toContainText('bad.mp4')
  await page.locator('#message .primary').click()
  await expect(page.locator('#frame-b')).toHaveText('#137')
  for (const cancel of [true, false]) {
    await page.locator('#new').click()
    await page.locator('#input-a').setInputFiles(sample('原片'))
    await page.locator('#input-b').setInputFiles(sample('原片'))
    await page.locator('#start').click()
    if (cancel) {
      await page.locator('#cancel').click()
      await expect(page.locator('#issue-count')).toHaveText('3')
    } else {
      await expect(page.locator('#issue-count')).toHaveText('0')
      await expect(page.locator('#score')).toHaveText('1.00000')
      await expect(page.locator('#panel')).toContainText('逐字节一致')
      await expect(page.locator('#example')).toBeHidden()
    }
  }
})

test('divider and canvas can be dragged independently while zoomed', async ({ page }) => {
  await open(page)
  await page.setViewportSize({ width: 1200, height: 780 })
  await page.locator('#zoom').click()
  await expect(page.locator('#zoom')).toContainText('2×')
  const stage = await page.locator('#stage').boundingBox()
  const line = await page.locator('#split span').boundingBox()
  await page.mouse.move(line!.x + line!.width / 2, line!.y + line!.height / 2)
  await page.mouse.down()
  await page.mouse.move(stage!.x + stage!.width * 0.7, stage!.y + stage!.height * 0.5, { steps: 5 })
  await page.mouse.up()
  await expect.poll(async () => Number(await page.locator('#wipe').inputValue())).toBeGreaterThan(680)
  const position = await page.locator('#wipe').inputValue()
  await page.mouse.move(stage!.x + stage!.width * 0.3, stage!.y + stage!.height * 0.5)
  await page.mouse.down()
  await page.mouse.move(stage!.x + stage!.width * 0.4, stage!.y + stage!.height * 0.5, { steps: 5 })
  await page.mouse.up()
  expect(await page.locator('#wipe').inputValue()).toBe(position)
})
