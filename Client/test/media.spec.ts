import { expect, test } from '@playwright/test'
import { existsSync, readdirSync } from 'node:fs'
import { resolve } from 'node:path'
import type { Page } from '@playwright/test'
import type { ResponseMessage } from '../src/model'

const path = (file: string) => resolve('../.build/fixtures', file)
const segments = (name: string) =>
  readdirSync(path(name))
    .filter((v) => v.endsWith('.mp4'))
    .sort(new Intl.Collator('en', { numeric: true }).compare)
    .map((v) => path(name + '/' + v))
test.skip(!existsSync(path('base.mp4')), 'Generate controlled inputs with Tests/fixtures.sh first')

test.beforeEach(async ({ page, context }) => {
  await page.goto('./')
  await expect(page.locator('#frame-b')).toHaveText('#137')
  await expect(page.locator('#install')).toHaveClass(/ready/)
  await context.setOffline(true)
})

async function check(page: Page, left: string, right: string) {
  const files = right.endsWith('.mp4') ? [path(right)] : segments(right)
  await page.locator('#test-files').setInputFiles([path(left), ...files])
  return await page.locator('#test-files').evaluate((element: HTMLInputElement) => {
    const [a, ...b] = Array.from(element.files!)
    const worker = new Worker('./worker.js')
    return new Promise<{
      identical: number
      issues: string[]
      titles: string[]
      audio: string
      offset: number
      frames: number
      drift: number
    }>((ok, fail) => {
      worker.onerror = (e) => {
        worker.terminate()
        fail(new Error(e.message))
      }
      worker.onmessage = ({ data }: MessageEvent<ResponseMessage>) => {
        if (data.type === 'progress') return
        worker.terminate()
        if (data.type === 'error') {
          fail(new Error(data.message))
          return
        }
        if (data.type !== 'done') {
          fail(new Error('Unexpected reply'))
          return
        }
        const r = data.result
        ok({
          identical: r.identical,
          issues: r.findings.map((f) => f.kind + '@' + (f.focus + 1)),
          titles: r.findings.map((f) => f.title),
          audio: r.audioResult,
          offset: r.findings.find((f) => f.kind === 'offset')?.offset ?? 0,
          frames: r.metrics.length,
          drift: r.drift,
        })
      }
      worker.postMessage({ type: 'scan', files: { a, b, example: false } })
    })
  })
}
test('timing, AAC edits, offset direction and presentation timestamps', async ({ page }) => {
  await page.evaluate(() => {
    const picker = document.createElement('input')
    picker.id = 'test-files'
    picker.type = 'file'
    picker.multiple = true
    picker.hidden = true
    document.body.append(picker)
  })
  const base = (name: string) => check(page, 'base.mp4', name + '.mp4')
  expect(await base('remux')).toMatchObject({ identical: 150, issues: [], audio: '包数与载荷一致' })
  expect((await base('normal')).issues).toEqual([])
  expect((await base('wm')).offset).toBe(0)
  expect(await base('lost')).toMatchObject({ offset: 1, issues: ['offset@32', 'count@150'] })
  expect((await check(page, 'lost.mp4', 'base.mp4')).offset).toBe(-1)
  expect((await base('flash')).issues).toEqual(['picture@41'])
  expect((await base('vfr')).drift).toBeGreaterThan(0.03)
  expect((await base('rotation')).issues).toEqual(['format@1'])
  expect((await base('small')).issues).toEqual(['format@1'])
  expect((await base('tail')).titles).toContain('音轨提前 375 ms 结束')
  expect((await base('early')).titles).toContain('音频内容疑似提前 240 ms')
  expect((await base('delay')).titles).toContain('音频内容疑似滞后 180 ms')
  expect((await base('silent')).titles).toContain('B 缺少音轨')
  expect((await base('muted')).issues).toEqual(['silence@39'])
  expect(await check(page, 'silent.mp4', 'edge')).toMatchObject({ identical: 150, issues: ['timing@1'] })
  expect((await check(page, 'base.mp4', 'muted-cut')).issues).toContain('silence@61')
  const pts = await check(page, 'packet-pts.mp4', 'stretched')
  expect(pts.audio).toBe('包数与载荷一致')
  expect(pts.titles).toEqual(['首帧时间不同', 'A 解码音频比轨道早 85 ms 结束'])
  await expect(base('broken')).rejects.toThrow('文件可能被截断')
  await expect(base('zero')).rejects.toThrow('为空')
})

test('multiple clips sorted numerically, seek across a cut and do not duplicate the missing tail', async ({
  page,
}) => {
  for (const dir of ['direct/segments', 'short']) {
    await page.locator('#new').click()
    await page.locator('#input-a').setInputFiles(path('direct/merged.mp4'))
    await page.locator('#input-b').setInputFiles(segments(dir).reverse())
    if (dir === 'short') await expect(page.locator('#ordered li').first()).toHaveText('2.mp4')
    await page.locator('#start').click()
    await expect(page.locator('#progress')).toBeHidden()
    await expect(page.locator('#cut-count')).toHaveText(dir === 'short' ? '2' : '5')
    if (dir === 'short') {
      await expect(page.locator('#panel')).toContainText('切片编号不连续')
      await page.locator('#goto').click()
      await page.locator('#position').fill('120')
      await page.locator('#seek').click()
      await expect(page.locator('#frame-a')).toHaveText('#120')
      await expect(page.locator('#frame-b')).toHaveText('缺帧')
      await expect(page.locator('#score')).toHaveText('—')
    } else {
      await expect(page.locator('#issue-count')).toHaveText('0')
      await page.locator('#panel .card').nth(1).click()
      await expect(page.locator('#caption')).toContainText('0002.mp4 · 片内第 1 帧')
      await page.locator('#back').click()
      await expect(page.locator('#caption')).toContainText('0001.mp4 · 片内第 30 帧')
      await page.locator('#next').click()
      await expect(page.locator('#frame-b')).toHaveText('#31')
      await expect(page.locator('#score')).toHaveText('1.00000')
    }
  }
})
test('automatic matching of the same delivery attempt', async ({ page }) => {
  await page.locator('#new').click()
  await page.locator('#directory').setInputFiles(path('worker'))
  await expect(page.locator('#pick-a strong')).toHaveText('merged.mp4')
  await expect(page.locator('#ordered li')).toHaveCount(5)
  await page.locator('#start').click()
  await expect(page.locator('#cut-count')).toHaveText('5')
  await expect(page.locator('#issue-count')).toHaveText('0')
})
