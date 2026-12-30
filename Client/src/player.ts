import type { Files, Result, Request, Picture, Mark } from './model'
import { deltaText, timeText } from './model'
import { Inspector } from './inspector'
import { Timeline } from './timeline'
import { Viewer, closePicture } from './viewer'
import { btn, el, field, modal, pressed, replaceIcon, set, show, toast } from './ui'

type Interval = { from: number; to: number }
class Audition {
  side: 'a' | 'b' | 'off' = 'off'
  private file?: File
  private audio = new Audio()
  private url = ''
  private rate = 1

  stop() {
    this.audio.pause()
  }
  reset() {
    this.stop()
    if (this.url) URL.revokeObjectURL(this.url)
    this.url = ''
    this.file = undefined
    this.audio.removeAttribute('src')
    this.audio.load()
    this.select('off')
  }
  select(side: typeof this.side) {
    this.side = side
    replaceIcon('audio', side === 'off' ? 'VolumeX' : 'Volume2')
    btn('audio').classList.toggle('on', side !== 'off')
    el('audio').querySelector('span')!.textContent = side === 'off' ? '' : side.toUpperCase()
    if (side === 'off') this.stop()
  }
  sync(files: Files, r: Result, i: number, delta: number, speed: number, seek: boolean) {
    if (this.side === 'off') return
    const a = this.side === 'a'
    const s = a ? r.a : r.b
    const frame = s.frames[i + (a ? delta : 0)]
    if (!frame || !s.parts[frame.part].audio) {
      this.stop()
      return
    }
    const file = a ? files.a : files.b[frame.part]
    if (file !== this.file) {
      if (this.url) URL.revokeObjectURL(this.url)
      this.file = file
      this.url = URL.createObjectURL(file)
      this.audio.src = this.url
      seek = true
    }
    if (this.rate !== speed || seek) this.audio.playbackRate = this.rate = speed
    if (seek || Math.abs(this.audio.currentTime - frame.pts) > 0.16) this.audio.currentTime = frame.pts
    if (this.audio.paused && !this.audio.ended) {
      this.audio.play().catch((error) => {
        if (error.name === 'AbortError' || file !== this.file || this.side === 'off') return
        this.select('off')
        toast('设备无法试听此音轨，已恢复静音')
      })
    }
  }
}

export class Player {
  result?: Result
  files?: Files
  marks: Mark[] = []
  private viewer = new Viewer(() => this.refresh())
  private timeline = new Timeline((i) => this.seek(i))
  private inspector = new Inspector(
    (i) => this.seek(i),
    (i) => this.edit(i),
    () => this.pause(),
  )
  private audio = new Audition()
  private frame = 0
  private aligned = false
  private speed = 1
  private worker?: Worker
  private generation = 0
  private pending = false
  private queued = false
  private playing = false
  private tickId = 0
  private startAt = 0
  private window?: Interval
  private tour: Interval[] = []
  private loop?: Interval
  private editing = 0
  constructor() {
    btn('align').onclick = () => {
      if (!this.offset()) return
      this.pause()
      this.aligned = !this.aligned
      this.update(this.frame, true)
    }
    btn('goto').onclick = () => this.jump()
    btn('seek').onclick = () => this.submitPosition()
    field('position').onkeydown = (e) => {
      if (e.key === 'Enter') this.submitPosition()
    }
    btn('play').onclick = () => this.toggle()
    btn('back').onclick = () => this.seek(this.frame - 1)
    btn('next').onclick = () => this.seek(this.frame + 1)
    btn('prev').onclick = () => this.inspector.navigate(-1)
    btn('forward').onclick = () => this.inspector.navigate(1)
    btn('loop').onclick = () => this.repeat()
    btn('tour').onclick = () => this.tourAll()
    btn('mark').onclick = () => this.edit(this.frame)
    btn('save-mark').onclick = () => this.saveMark(false)
    btn('delete-mark').onclick = () => this.saveMark(true)
    btn('speed').onclick = () => {
      const rates = [0.25, 0.5, 1, 1.5, 2]
      this.speed = rates[(rates.indexOf(this.speed) + 1) % rates.length]
      set('speed', this.speed + '×')
      if (this.playing) this.begin(this.timeline.clock.times[this.frame])
    }
    btn('audio').onclick = () => {
      if (!this.result) return
      const side = this.audio.side
      const hasA = !!this.result.a.parts[0].audio
      const hasB = this.result.b.parts.some((p) => p.audio)
      if (!hasA && !hasB) {
        toast('两边都没有音轨')
        return
      }
      this.audio.select(side === 'off' && hasA ? 'a' : side !== 'b' && hasB ? 'b' : 'off')
      toast(this.audio.side === 'off' ? '已静音' : '试听 ' + this.audio.side.toUpperCase() + ' · 播放时生效')
      if (this.playing) this.syncAudio(true)
    }
    btn('worst').onclick = () => {
      if (this.result?.worst != null) this.seek(this.result.worst)
    }
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) this.pause()
    })
    window.addEventListener('blur', () => this.viewer.only())
    window.addEventListener('keyup', (e) => {
      if (['a', 'b'].includes(e.key.toLowerCase())) this.viewer.only()
    })
    window.addEventListener('keydown', (e) => this.key(e))
  }
  load(files: Files, r: Result, worker: Worker) {
    this.pause()
    this.audio.reset()
    this.worker?.terminate()
    this.worker = worker
    this.generation++
    this.pending = this.queued = this.aligned = false
    this.loop = undefined
    pressed(btn('loop'), false)
    this.files = files
    this.result = r
    this.marks = []
    this.frame = 0
    set('project-name', r.title)
    el('example').hidden = !r.example
    document.title = '帧探 · ' + r.title
    this.timeline.setResult(r, this.marks)
    this.viewer.setResult(r)
    this.inspector.setResult(r, this.marks)
    set('total', timeText(this.timeline.clock.total))
    for (const id of ['copy', 'export']) btn(id).disabled = false
    this.seek(r.findings[0]?.focus ?? 0, true)
    window.scrollTo(0, 0)
  }
  private offset() {
    return this.result?.offsets[this.frame] ?? 0
  }
  private delta() {
    return this.aligned ? this.offset() : 0
  }
  private refresh() {
    if (!this.worker) return
    if (this.pending) {
      this.queued = true
      return
    }
    this.pending = true
    const request: Request = {
      type: 'get',
      index: this.frame,
      delta: this.delta(),
      id: ++this.generation,
      size: this.viewer.size(),
    }
    this.worker.postMessage(request)
  }
  receive(p: Picture) {
    if (p.id !== this.generation) {
      closePicture(p)
      return
    }
    this.pending = false
    if ((p.index === this.frame && p.delta === this.delta()) || this.playing) {
      this.viewer.show(p)
      el('splash').hidden = true
    } else closePicture(p)
    if (this.queued) {
      this.queued = false
      this.refresh()
    }
  }
  failed(id: number | undefined, error: string) {
    if (id !== this.generation) return
    this.pause()
    this.pending = false
    el('splash').hidden = false
    set('boot-stage', '此帧预览失败')
    set('boot-info', error)
    el('boot-progress').hidden = true
    el('boot-action').hidden = false
    if (this.queued) {
      this.queued = false
      this.refresh()
    }
  }
  private update(i: number, force = false) {
    if (!this.result || (!force && i === this.frame)) return
    this.frame = i
    if (!this.offset()) this.aligned = false
    set('now', timeText(this.timeline.clock.times[i]))
    this.inspector.seek(i)
    this.timeline.seek(i)
    btn('align').hidden = !this.offset()
    pressed(btn('align'), this.aligned)
    el('align').querySelector('span')!.textContent = this.aligned
      ? '恢复同序'
      : '试对齐 ' + deltaText(this.offset()) + ' 帧'
    if (this.playing) this.syncAudio(false)
    this.refresh()
  }
  private seek(i: number, force = false) {
    if (!this.result) return
    this.pause()
    i = Math.min(Math.max(0, i), this.result.metrics.length - 1)
    const t = this.timeline.clock.times[i]
    if (this.loop && (t < this.loop.from || t >= this.loop.to)) this.clearLoop()
    this.update(i, force)
  }
  private syncAudio(seek: boolean) {
    this.audio.sync(this.files!, this.result!, this.frame, this.delta(), this.speed, seek)
  }
  pause() {
    this.playing = false
    this.audio.stop()
    cancelAnimationFrame(this.tickId)
    replaceIcon('play', 'Play')
    pressed(btn('tour'), false)
    this.window = undefined
    this.tour = []
  }
  private tick = (now: number) => {
    if (!this.playing) return
    const clock = this.timeline.clock
    const time = Math.max(0, ((now - this.startAt) * this.speed) / 1000)
    const end = this.window?.to ?? this.loop?.to ?? clock.total
    if (time >= end) {
      if (this.window && this.tour.length) {
        this.window = this.tour.shift()
        this.begin(this.window!.from)
      } else if (this.loop) this.begin(this.loop.from)
      else {
        const finished = !!this.window
        this.pause()
        this.update(clock.frame(end - 0.00001))
        if (finished) toast('连看完成')
      }
      return
    }
    this.update(clock.frame(time))
    this.tickId = requestAnimationFrame(this.tick)
  }
  private begin(t: number) {
    cancelAnimationFrame(this.tickId)
    this.startAt = performance.now() - (t * 1000) / this.speed
    this.update(this.timeline.clock.frame(t))
    this.playing = true
    replaceIcon('play', 'Pause')
    this.syncAudio(true)
    this.tickId = requestAnimationFrame(this.tick)
  }
  private toggle() {
    if (!this.result) return
    if (this.playing) {
      this.pause()
      return
    }
    const clock = this.timeline.clock
    this.begin(this.frame === clock.times.length - 1 ? (this.loop?.from ?? 0) : clock.times[this.frame])
  }
  private clearLoop() {
    this.loop = undefined
    pressed(btn('loop'), false)
  }
  private repeat() {
    if (!this.result) return
    const wasPlaying = this.playing
    this.pause()
    if (this.loop) {
      this.clearLoop()
      toast('已取消循环')
    } else {
      const { times, total } = this.timeline.clock
      const item = this.inspector.ranges().find((r) => r.start <= this.frame && this.frame < r.end)
      const t = times[this.frame]
      const from = item && item.end - item.start > 1 ? times[item.start] : Math.max(t - 0.7, 0)
      const to = item && item.end - item.start > 1 ? (times[item.end] ?? total) : Math.min(t + 0.95, total)
      this.loop = { from, to }
      pressed(btn('loop'), true)
      toast('循环 ' + timeText(from) + ' – ' + timeText(to))
    }
    if (wasPlaying) this.begin(this.loop?.from ?? this.timeline.clock.times[this.frame])
  }
  private tourAll() {
    if (!this.result) return
    const active = this.window
    this.pause()
    if (active) return
    this.clearLoop()
    const clock = this.timeline.clock
    this.tour = this.inspector
      .ranges()
      .map((r) => ({
        from: Math.max(0, clock.times[r.focus] - 0.7),
        to: Math.min(clock.total, clock.times[r.focus] + 0.95),
      }))
    this.window = this.tour.shift()
    if (!this.window) {
      toast('当前列表没有可连看的位置')
      return
    }
    pressed(btn('tour'), true)
    this.begin(this.window.from)
  }
  private edit(i: number) {
    if (!this.result) return
    this.seek(i)
    this.editing = i
    const mark = this.marks.find((m) => m.frame === i)
    set('mark-title', (mark ? '编辑标记' : '添加标记') + ' · 第 ' + (i + 1) + ' 帧')
    btn('delete-mark').hidden = !mark
    field('note').value = mark?.note ?? ''
    show('editor')
    field('note').focus()
  }
  private saveMark(remove: boolean) {
    const i = this.editing
    const index = this.marks.findIndex((m) => m.frame === i)
    if (index >= 0) this.marks.splice(index, 1)
    if (!remove) this.marks.push({ frame: i, note: field('note').value.trim() })
    this.marks.sort((a, b) => a.frame - b.frame)
    modal('editor').close()
    this.inspector.render('marks')
    this.timeline.draw()
    toast(remove ? '已删除标记' : '已保存到本次比对')
  }
  private jump() {
    if (!this.result) return
    this.pause()
    el('jump-error').hidden = true
    set(
      'range',
      '输入 1–' +
        this.result.metrics.length +
        ' 的帧号，或小于 ' +
        timeText(this.timeline.clock.total) +
        ' 的时间。',
    )
    field('position').value = String(this.frame + 1)
    show('jump')
    field('position').select()
  }
  private submitPosition() {
    const value = field('position').value.trim().replace(/^#/, '')
    const clock = this.timeline.clock
    let i = -1
    if (/^\d+$/.test(value)) i = Number(value) - 1
    if (/^(?:\d+:)?\d+:[0-5]?\d(?:\.\d{1,6})?$/.test(value)) {
      const parts = value.split(':').map(Number)
      const total = parts.reduce((a, b) => a * 60 + b, 0)
      if (total < clock.total && (parts.length === 2 || parts[1] < 60)) i = clock.frame(total)
    }
    if (i < 0 || i >= clock.times.length) {
      set('jump-error', '超出范围或格式有误，请输入帧号或 分:秒.毫秒。')
      el('jump-error').hidden = false
      return
    }
    modal('jump').close()
    this.seek(i)
  }
  private key(e: KeyboardEvent) {
    if (document.querySelector('dialog[open]') || e.altKey) return
    const key = e.key.toLowerCase()
    if (e.metaKey || e.ctrlKey) {
      if (key === 'e') {
        e.preventDefault()
        btn('export').click()
      }
      if (key === 'c' && e.shiftKey) {
        e.preventDefault()
        btn('copy').click()
      }
      return
    }
    if (key === '?') {
      btn('help').click()
      return
    }
    if (!this.result) return
    if (e.repeat && !key.startsWith('arrow')) return
    if (key === ' ' && e.target instanceof HTMLButtonElement && e.target.matches(':focus-visible')) return
    const shortcuts: Record<string, string> = {
      m: 'mark',
      p: 'tour',
      w: 'worst',
      r: 'loop',
      t: 'align',
      g: 'goto',
      f: 'focus',
      arrowup: 'prev',
      arrowdown: 'forward',
      ' ': 'play',
    }
    if (key === 'arrowleft' || key === 'arrowright') {
      if (e.target === field('wipe') && field('wipe').matches(':focus-visible')) return
      this.seek(this.frame + (key === 'arrowleft' ? -1 : 1) * (e.shiftKey ? 10 : 1))
    } else if (key === 'escape') {
      this.pause()
      if (document.body.classList.contains('focus')) btn('focus').click()
    } else if (key === 'a' || key === 'b') this.viewer.only(key)
    else if (key in shortcuts) btn(shortcuts[key]).click()
    else if (/^[1-4]$/.test(key)) this.viewer.select(Number(key) - 1)
    else return
    e.preventDefault()
  }
}
