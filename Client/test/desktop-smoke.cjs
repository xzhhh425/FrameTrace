// Run inside an isolated test VM. Connect only to the fresh instance of the
// packaged application launched for this test on the guest's loopback.
const { chromium } = require('playwright-core')
const { strict: assert } = require('node:assert')
const { mkdtemp, readFile } = require('node:fs/promises')
const { tmpdir } = require('node:os')
const { join } = require('node:path')
const { setTimeout: wait } = require('node:timers/promises')

async function smoke() {
  const endpoint = 'http://127.0.0.1:9381'
  for (let attempt = 0; attempt < 60; attempt++) {
    try {
      if ((await fetch(endpoint + '/json/version')).ok) break
    } catch (error) {
      if (attempt === 59) throw error
    }
    await wait(250)
  }
  const browser = await chromium.connectOverCDP(endpoint)
  try {
    const context = browser.contexts()[0]
    const page = context.pages()[0] ?? (await context.waitForEvent('page', { timeout: 15000 }))
    page.on('pageerror', (e) => console.error('page error', e.message))
    await page.waitForURL('frametrace://app/', { timeout: 15000 })
    await page.waitForFunction(
      () => document.querySelector('#splash').hidden || !document.querySelector('#boot-action').hidden,
      undefined,
      { timeout: 40000 },
    )
    const result = await page.evaluate(() =>
      ['frame-a', 'frame-b', 'mean', 'score', 'issue-count', 'boot-info'].map(
        (id) => document.getElementById(id).textContent,
      ),
    )
    console.info('FrameTrace desktop', result)
    assert.deepEqual(result.slice(0, 5), ['#137', '#137', '0.94028', '0.78732', '3'])
    assert.equal(await page.evaluate(() => typeof window.require), 'undefined')
    await page.locator('#align').click()
    await page.waitForFunction(() => document.querySelector('#frame-a').textContent === '#143')
    assert.match(await page.locator('#caption').innerText(), /0\.99362/)
    await page.locator('#next').click()
    await page.waitForFunction(() => document.querySelector('#frame-b').textContent === '#138')
    await page.locator('#mark').click()
    await page.locator('#note').fill('Linux offline')
    await page.locator('#save-mark').click()
    assert.match(await page.locator('#panel').innerText(), /Linux offline/)
    await page.locator('#export').click()
    await page.locator('#make').click()
    await page.locator('#download').waitFor({ timeout: 30000 })
    const directory = await mkdtemp(join(tmpdir(), 'frametrace-download-'))
    const cdp = await context.newCDPSession(page)
    await cdp.send('Browser.setDownloadBehavior', {
      behavior: 'allow',
      downloadPath: directory,
      eventsEnabled: true,
    })
    const name = await page.locator('#download').getAttribute('download')
    assert.match(name, /^FrameTrace-[0-9T]+\.zip$/)
    await page.locator('#download').click()
    let file
    for (let attempt = 0; attempt < 60; attempt++) {
      try {
        file = await readFile(join(directory, name))
        break
      } catch (error) {
        if (error.code !== 'ENOENT') throw error
      }
      await wait(200)
    }
    assert.ok(file && file.length > 100000)
    assert.equal(file.readUInt32LE(0), 0x04034b50)
    assert.ok(file.includes(Buffer.from('manifest.json')))
    console.info('PASS desktop decode, controls, marks, downloaded archive', file.length)
  } finally {
    await browser.close()
  }
}
smoke().catch((e) => {
  console.error(e)
  process.exitCode = 1
})
