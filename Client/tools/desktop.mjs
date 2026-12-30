// Build all desktop installers using Node, unzip and a local Linux toolchain.
// Packaging containers have no network and see only the staged public files.
import { createHash } from 'node:crypto'
import { execFileSync } from 'node:child_process'
import { existsSync, createReadStream } from 'node:fs'
import { chmod, cp, mkdir, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { join, resolve } from 'node:path'
import { zipSync } from 'fflate'
import { NtExecutable, NtExecutableResource, Data, Resource } from 'resedit'

process.chdir(fileURLToPath(new URL('..', import.meta.url)))
const version = JSON.parse(await readFile('package.json', 'utf8')).version
const runtime = '45.8.3'
const packages = resolve('../dist/packages')
const cache = resolve('../.build/electron')
const toolkit = process.env.FRAMETRACE_TOOLKIT || 'frametrace-local-toolkit:1'
const hashes = await readFile('desktop/runtime.sha256', 'utf8')
const command = (cmd, args) => execFileSync(cmd, args, { stdio: 'inherit' })
const build = (folder, ...args) =>
  command('docker', ['run', '--rm', '--network', 'none', '-v', folder + ':/work', '-w', '/work', toolkit, ...args])

async function download(target) {
  const filename = 'electron-v' + runtime + '-' + target + '.zip'
  const path = join(cache, filename)
  const expected = hashes
    .split('\n')
    .find((line) => line.endsWith('*' + filename))
    ?.slice(0, 64)
  if (!expected) throw new Error('No pinned checksum: ' + filename)
  if (!existsSync(path)) {
    const url = 'https://github.com/electron/electron/releases/download/v' + runtime + '/' + filename
    command('curl', ['--fail', '--location', '--retry', '3', url, '-o', path + '.part'])
    await rename(path + '.part', path)
  }
  const hash = createHash('sha256')
  for await (const chunk of createReadStream(path)) hash.update(chunk)
  if (hash.digest('hex') !== expected) throw new Error('Runtime checksum mismatch: ' + filename)
  return path
}

async function windows(folder, arch) {
  const packageDir = join(folder, 'package')
  const original = join(packageDir, 'electron.exe')
  const exe = NtExecutable.from(await readFile(original), { ignoreCert: true })
  const res = NtExecutableResource.from(exe)
  const ico = await readFile('desktop/FrameTrace.ico')
  const icons = Data.IconFile.from(ico).icons.map((i) => i.data)
  const group = Resource.IconGroupEntry.fromEntries(res.entries)[0]
  Resource.IconGroupEntry.replaceIconsForResource(res.entries, group.id, group.lang, icons)
  const vi = Resource.VersionInfo.fromEntries(res.entries)[0]
  const [major, minor, patch] = version.split('.').map(Number)
  vi.setFileVersion(major, minor, patch, 0, 1033)
  vi.setProductVersion(major, minor, patch, 0, 1033)
  for (const language of vi.getAvailableLanguages())
    vi.setStringValues(language, {
      FileDescription: '帧探 FrameTrace',
      ProductName: 'FrameTrace',
      InternalName: 'FrameTrace',
      CompanyName: 'FrameTrace contributors',
      OriginalFilename: 'FrameTrace.exe',
      LegalCopyright: 'FrameTrace contributors',
    })
  vi.outputToResourceEntries(res.entries)
  res.outputResource(exe)
  await writeFile(join(packageDir, 'FrameTrace.exe'), Buffer.from(exe.generate()))
  await rm(original)
  await writeFile(join(folder, 'FrameTrace.ico'), ico)
  const nsi = (await readFile('desktop/windows.nsi', 'utf8'))
    .replaceAll('@VERSION@', version)
    .replaceAll('@ARCH@', arch)
    .replace('@CPU@', arch === 'arm64' ? 'IsNativeARM64' : 'RunningX64')
  await writeFile(join(folder, 'windows.nsi'), nsi)
  // Delete only files included in this installer, never arbitrary user files.
  const manifest = []
  async function list(dir) {
    for (const entry of await readdir(join(packageDir, dir), { withFileTypes: true })) {
      const path = join(dir, entry.name)
      if (entry.isDirectory()) await list(path)
      manifest.push((entry.isDirectory() ? 'RMDir' : 'Delete') + ' "$INSTDIR\\' + path.replaceAll('/', '\\') + '"')
    }
  }
  await list('')
  await writeFile(join(folder, 'remove-files.nsh'), manifest.join('\n') + '\n')
  build(folder, 'makensis', '-V2', 'windows.nsi')
  return 'FrameTrace-' + version + '-Windows-' + arch + '.exe'
}

async function linux(folder, arch) {
  const pkg = join(folder, 'package')
  const opt = join(pkg, 'opt/frametrace')
  const deb = arch === 'x64' ? 'amd64' : arch
  const file = 'FrameTrace-' + version + '-Linux-' + arch + '.deb'
  await rename(join(opt, 'electron'), join(opt, 'frametrace'))
  await chmod(join(opt, 'frametrace'), 0o755)
  await chmod(join(opt, 'chrome-sandbox'), 0o4755)
  const icons = 'usr/share/icons/hicolor/512x512/apps'
  for (const name of ['DEBIAN', 'usr/share/applications', icons]) await mkdir(join(pkg, name), { recursive: true })
  await cp('public/icon-512.png', join(pkg, icons, 'frametrace.png'))
  await writeFile(
    join(pkg, 'usr/share/applications/frametrace.desktop'),
    [
      '[Desktop Entry]',
      'Type=Application',
      'Name=FrameTrace',
      'Name[zh_CN]=帧探 FrameTrace',
      'Comment=Compare videos frame by frame offline',
      'Exec=/opt/frametrace/frametrace',
      'Icon=frametrace',
      'Terminal=false',
      'Categories=AudioVideo;Video;',
      'StartupWMClass=FrameTrace',
      '',
    ].join('\n'),
  )
  await writeFile(
    join(pkg, 'DEBIAN/control'),
    [
      'Package: frametrace',
      'Version: ' + version,
      'Architecture: ' + deb,
      'Section: video',
      'Priority: optional',
      'Maintainer: FrameTrace <74334875+xzhhh425@users.noreply.github.com>',
      'Homepage: https://github.com/xzhhh425/FrameTrace',
      'Depends: libc6 (>= 2.35), libgtk-3-0 | libgtk-3-0t64, libnss3, libasound2 | libasound2t64, libgbm1, libxss1, libxtst6, libatk-bridge2.0-0 | libatk-bridge2.0-0t64, libxkbcommon0',
      'Recommends: fonts-noto-cjk',
      'Description: Local frame-by-frame video delivery verification',
      '',
    ].join('\n'),
  )
  build(folder, 'dpkg-deb', '--root-owner-group', '--threads-max=2', '-Zxz', '-z5', '--build', 'package', file)
  return file
}

async function pack(target) {
  if (!/^(linux|win32)-(x64|arm64)$/.test(target)) throw new Error('Unknown target: ' + target)
  console.log('Packaging ' + target)
  const [os, arch] = target.split('-')
  const archive = await download(target)
  const folder = resolve('../.build/pack-' + target)
  await rm(folder, { recursive: true, force: true })
  const dest = join(folder, 'package', os === 'linux' ? 'opt/frametrace' : '')
  await mkdir(dest, { recursive: true })
  command('unzip', ['-q', archive, '-d', dest])
  const appDir = join(dest, 'resources/app')
  await rm(join(dest, 'resources/default_app.asar'))
  await mkdir(appDir, { recursive: true })
  await cp('../dist/web', join(appDir, 'ui'), { recursive: true })
  await cp('desktop/main.cjs', join(appDir, 'main.cjs'))
  await writeFile(
    join(appDir, 'package.json'),
    JSON.stringify({ name: 'frametrace', productName: 'FrameTrace', version, main: 'main.cjs' }),
  )
  const file = os === 'win32' ? await windows(folder, arch) : await linux(folder, arch)
  await rename(join(folder, file), join(packages, file))
  console.log('Built ' + file)
}

await mkdir(packages, { recursive: true })
await mkdir(cache, { recursive: true })
if (!existsSync('../dist/web/app.js')) throw new Error('Run npm run build first.')
const targets = process.argv.slice(2)
for (const target of targets.length ? targets : ['web', 'linux-arm64', 'linux-x64', 'win32-x64', 'win32-arm64']) {
  if (target === 'web') {
    const files = {}
    for (const name of await readdir('../dist/web')) files[name] = await readFile(join('../dist/web', name))
    await writeFile(join(packages, 'FrameTrace-' + version + '-Web.zip'), zipSync(files, { level: 5 }))
  } else await pack(target)
}
