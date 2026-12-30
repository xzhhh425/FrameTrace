const { app, BrowserWindow, Menu, protocol, session, shell } = require('electron')
const { readFile, readdir } = require('node:fs/promises')
const { join, extname } = require('node:path')

const root = join(__dirname, 'ui')
const scheme = 'frametrace'
const home = scheme + '://app/'
const types = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css',
  '.js': 'text/javascript',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.mp4': 'video/mp4',
  '.webmanifest': 'application/manifest+json',
  '.txt': 'text/plain; charset=utf-8',
}
app.setName('FrameTrace')
app.setAppUserModelId('FrameTrace.Desktop')
app.enableSandbox()
protocol.registerSchemesAsPrivileged([
  { scheme, privileges: { secure: true, standard: true, supportFetchAPI: true } },
])

async function launch() {
  // Only serve known, packaged assets. A renderer never gets a local path,
  // Node.js primitives, a preload bridge or a network-backed origin.
  const assets = new Set((await readdir(root)).filter((name) => types[extname(name)]))
  protocol.handle(scheme, async (request) => {
    const url = new URL(request.url)
    const name = url.pathname.slice(1) || 'index.html'
    if (request.method !== 'GET' || url.host !== 'app' || !assets.has(name))
      return new Response(null, { status: 404 })
    return new Response(await readFile(join(root, name)), { headers: { 'Content-Type': types[extname(name)] } })
  })
  const site = session.defaultSession
  site.setPermissionRequestHandler((_webContents, _permission, callback) => callback(false))
  site.setPermissionCheckHandler(() => false)
  site.webRequest.onBeforeRequest(
    { urls: ['http://*/*', 'https://*/*', 'ws://*/*', 'wss://*/*'] },
    (_details, callback) => callback({ cancel: true }),
  )
  const win = new BrowserWindow({
    width: 1440,
    height: 920,
    minWidth: 740,
    minHeight: 570,
    title: '帧探 · FrameTrace',
    icon: join(root, 'icon-512.png'),
    show: false,
    backgroundColor: '#18191d',
    autoHideMenuBar: true,
    webPreferences: {
      sandbox: true,
      contextIsolation: true,
      nodeIntegration: false,
      webSecurity: true,
      webviewTag: false,
    },
  })
  Menu.setApplicationMenu(null)
  win.webContents.on('will-navigate', (e) => e.preventDefault())
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (url === home + 'licenses.txt') void shell.openPath(join(root, 'licenses.txt'))
    return { action: 'deny' }
  })
  win.once('ready-to-show', () => win.show())
  await win.loadURL(home)
}
app
  .whenReady()
  .then(launch)
  .catch((error) => {
    console.error(error)
    app.exit(1)
  })
app.on('window-all-closed', () => app.quit())
