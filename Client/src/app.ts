import type { Request, ResponseMessage } from './model'
import { btn, el, field, initUI, message, modal, set, show, toast } from './ui'
import { chooser } from './choose'
import { summary } from './summary'
import { Player } from './player'
import { install } from './install'

initUI()
const player = new Player()
const pause = () => player.pause()
install(pause)
let job: Worker | undefined
let loading: AbortController | undefined
let saved: File | undefined
let url = ''
const choose = chooser(
  (files) => launch({ type: 'scan', files }),
  () => demo(false),
  pause,
)
btn('new').onclick = btn('project').onclick = btn('boot-action').onclick = () => choose()
btn('source-a').onclick = btn('source-b').onclick = () => choose(player.files)
btn('cancel').onclick = () => cancel()
modal('progress').oncancel = (e) => {
  e.preventDefault()
  if (!btn('cancel').hidden) cancel()
}

function cancel() {
  loading?.abort()
  loading = undefined
  job?.terminate()
  job = undefined
  modal('progress').close()
  if (!player.result) {
    set('boot-stage', '选择两份视频开始核验')
    set('boot-info', '支持本机视频与切片目录')
    el('boot-progress').hidden = true
    btn('boot-action').hidden = false
  }
}
function progress(fraction: number, stage: string, detail: string) {
  for (const id of ['percent', 'boot-progress']) el<HTMLProgressElement>(id).value = fraction
  set('phase', stage)
  set('detail', detail)
  set('pct', Math.round(fraction * 100) + '%')
  if (!player.result) {
    set('boot-stage', stage)
    set('boot-info', detail)
    el('boot-progress').hidden = false
    btn('boot-action').hidden = true
  }
}
function failure(text: string, initial = false) {
  cancel()
  if (initial && !player.result) {
    set('boot-stage', '无法打开内置示例')
    set('boot-info', text)
  } else message('未能完成操作', text)
}
async function demo(initial: boolean) {
  cancel()
  const controller = new AbortController()
  loading = controller
  progress(0.01, '正在打开内置示例', '越岭 · 读取视频')
  if (!initial) show('progress')
  try {
    const [a, b] = await Promise.all(
      ['a', 'b'].map(async (id) => {
        const response = await fetch('./demo-' + id + '.mp4', { signal: controller.signal })
        if (!response.ok) throw new Error('无法读取示例文件，请联网重新打开。')
        return new File([await response.blob()], '越岭 · ' + (id === 'a' ? '原片' : '交付版') + '.mp4', {
          type: 'video/mp4',
        })
      }),
    )
    if (controller !== loading) return
    loading = undefined
    launch({ type: 'scan', files: { a, b: [b], example: true } }, initial)
  } catch (err) {
    if (!controller.signal.aborted) failure(String(err), initial)
  }
}

function launch(request: Exclude<Request, { type: 'get' }>, initial = false) {
  pause()
  if (job || loading) cancel()
  progress(0, request.type === 'scan' ? '准备核验' : '准备导出', '正在读取本机文件')
  if (!initial) show('progress')
  const worker = new Worker('./worker.js')
  job = worker
  worker.onerror = (e) => {
    if (job === worker) failure(e.message || '无法启动解码器，请使用新版浏览器。', initial)
    else message('预览中断', e.message || '请重新选择素材。')
  }
  worker.onmessage = ({ data }: MessageEvent<ResponseMessage>) => {
    if (data.type === 'picture') {
      player.receive(data)
      return
    }
    if (data.type === 'error' && data.action === 'get') {
      player.failed(data.id, data.message)
      return
    }
    if (job !== worker) return
    if (data.type === 'progress') {
      progress(data.fraction, data.stage, data.detail)
      return
    }
    if (data.type === 'error') {
      failure(data.message, initial)
      return
    }
    job = undefined
    modal('progress').close()
    if (data.type === 'done' && request.type === 'scan') {
      el('splash').hidden = false
      el('splash').classList.toggle('local', !request.files.example)
      el('boot-progress').hidden = true
      btn('boot-action').hidden = true
      set('boot-stage', '准备画面预览')
      set('boot-info', '')
      player.load(request.files, data.result, worker)
    } else if (data.type === 'archive') {
      worker.terminate()
      readyToSave(data.bytes)
    }
  }
  worker.postMessage(request)
}

function release() {
  if (url) URL.revokeObjectURL(url)
  url = ''
  saved = undefined
}
function readyToSave(bytes: Uint8Array<ArrayBuffer>) {
  release()
  const stamp = new Date().toISOString().replace(/[-:]/g, '').slice(0, 15)
  saved = new File([bytes], 'FrameTrace-' + stamp + '.zip', { type: 'application/zip' })
  url = URL.createObjectURL(saved)
  const link = el<HTMLAnchorElement>('download')
  link.href = url
  link.download = saved.name
  btn('share').hidden = !navigator.canShare?.({ files: [saved] })
  el('make-actions').hidden = true
  el('save-actions').hidden = false
  field('images').disabled = true
  show('report')
}
btn('export').onclick = () => {
  if (!player.result) return
  pause()
  el('make-actions').hidden = false
  el('save-actions').hidden = true
  field('images').disabled = false
  show('report')
}
modal('report').onclose = () => {
  if (!modal('report').open) release()
}
btn('make').onclick = () => {
  if (!player.files || !player.result) return
  modal('report').close()
  launch({
    type: 'export',
    files: player.files,
    result: player.result,
    marks: player.marks,
    images: field('images').checked,
  })
}
btn('share').onclick = async () => {
  if (!saved) return
  try {
    await navigator.share({ files: [saved], title: '帧探 · 核验报告' })
  } catch (e) {
    if (!(e instanceof DOMException && e.name === 'AbortError'))
      message('无法分享', String(e) + '，请改用保存 ZIP。')
  }
}
btn('copy').onclick = btn('copy-report').onclick = async () => {
  if (!player.result) return
  const text = summary(player.result, player.marks)
  modal('report').close()
  try {
    await navigator.clipboard.writeText(text)
    toast('已复制核验结论')
  } catch {
    message('复制核验结论', '当前环境无法写入剪贴板，请复制下方已选中的文本。', text)
  }
}
demo(true)
