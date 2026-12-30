import { btn, el, set, show, replaceIcon } from './ui'
import { limits, method } from './summary'

type Installer = Event & { prompt: () => Promise<void>; userChoice: Promise<{ outcome: string }> }
export function install(pause: () => void) {
  const desktop = location.protocol === 'frametrace:'
  let deferred: Installer | undefined
  const standalone = () =>
    matchMedia('(display-mode: standalone)').matches ||
    !!(navigator as Navigator & { standalone?: boolean }).standalone
  set('method', method + ' ' + limits)
  set('version', VERSION)
  const help = () => {
    pause()
    show('guide')
  }
  btn('about').onclick = btn('help').onclick = btn('install').onclick = help
  el('steps').hidden = desktop
  el('install').hidden = desktop
  if (desktop) return
  function ready() {
    el('install').classList.add('ready')
    replaceIcon('install', 'ShieldCheck')
    set('offline', standalone() ? '离线就绪' : '离线就绪 · 安装')
    el('install').dataset.short = standalone() ? '离线' : '安装'
    set('status', '离线就绪。应用与内置示例已保存在这台设备，断网后仍可打开。')
    el('install').title = '离线就绪 · 查看安装方式'
    el('manual').hidden = standalone()
  }
  function unavailable() {
    set('status', '离线资源未保存。请用支持离线缓存的浏览器联网重新打开，并检查设备剩余空间。')
    set('offline', '离线未就绪')
  }
  window.addEventListener('beforeinstallprompt', (e) => {
    e.preventDefault()
    deferred = e as Installer
    el('prompt').hidden = false
  })
  window.addEventListener('appinstalled', () => {
    el('prompt').hidden = true
    set('offline', '离线就绪')
    el('install').dataset.short = '离线'
  })
  btn('prompt').onclick = async () => {
    if (!deferred) return
    const task = deferred
    deferred = undefined
    el('prompt').hidden = true
    await task.prompt()
    if ((await task.userChoice).outcome === 'accepted') el('manual').hidden = true
  }
  if ('serviceWorker' in navigator && isSecureContext) {
    set('status', '正在缓存应用与内置示例，首次打开请保持网络连接。')
    navigator.serviceWorker
      .register('./sw.js', { scope: './', updateViaCache: 'none' })
      .then((reg) => {
        if (reg.installing) {
          const installing = reg.installing
          installing.addEventListener('statechange', () => {
            if (installing.state === 'redundant' && !reg.active) unavailable()
          })
        }
        return navigator.serviceWorker.ready
      })
      .then(ready, unavailable)
  } else unavailable()
}
