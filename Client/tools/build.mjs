import { build } from 'esbuild'
import { createHash } from 'node:crypto'
import { cp, mkdir, readFile, readdir, rm, writeFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'

process.chdir(fileURLToPath(new URL('..', import.meta.url)))
const dest = '../dist/web'
const { version, dependencies } = JSON.parse(await readFile('package.json', 'utf8'))
await rm(dest, { recursive: true, force: true })
await mkdir(dest, { recursive: true })
for (const file of await readdir('public')) {
  if (!file.startsWith('.') && !file.endsWith('.wasm')) await cp('public/' + file, dest + '/' + file)
}
await Promise.all(
  ['原片', '交付版'].map((name, i) =>
    cp('../Resources/Example/越岭 · ' + name + '.mp4', dest + '/demo-' + (i ? 'b' : 'a') + '.mp4'),
  ),
)
await build({
  entryPoints: ['src/app.ts', 'src/worker.ts'],
  bundle: true,
  format: 'iife',
  platform: 'browser',
  target: ['es2022', 'safari17'],
  minify: true,
  outdir: dest,
  loader: { '.wasm': 'binary', '.html': 'text' },
  define: { VERSION: JSON.stringify(version) },
  legalComments: 'inline',
})
let notices = 'FrameTrace ' + version + ' · Third-party software\n'
for (const [name, v] of Object.entries(dependencies)) {
  notices +=
    '\n\n' +
    name +
    ' ' +
    v +
    '\nSource: https://registry.npmjs.org/' +
    name +
    '/-/' +
    name.split('/').pop() +
    '-' +
    v +
    '.tgz\n\n'
  notices += await readFile('node_modules/' + name + '/LICENSE', 'utf8')
}
await writeFile(dest + '/licenses.txt', notices)
const files = (await readdir(dest)).sort()
const revision = createHash('sha256')
for (const name of files) revision.update(name).update(await readFile(dest + '/' + name))
const sw = await readFile('src/sw.js', 'utf8')
const rev = revision.update(sw).digest('hex').slice(0, 16)
await writeFile(dest + '/sw.js', sw.replace('__ASSETS__', JSON.stringify(files)).replace('__REV__', rev))
await writeFile(dest + '/.nojekyll', '')
console.info('FrameTrace ' + version + ' · ' + files.length + ' offline assets · ' + rev)
