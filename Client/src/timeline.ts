import { el, field } from './ui'
import type { Mark, Result, Series } from './model'
import { timeText } from './model'

// B drives the presentation clock. If B ends early, append the remaining
// frames of A using their own durations. Source PTS stay unchanged in reports.
export class Clock {
  times: Float64Array
  total: number
  constructor(r: Result) {
    const times = (this.times = new Float64Array(r.metrics.length))
    for (let i = 0; i < times.length; i++) {
      times[i] =
        i < r.b.frames.length
          ? r.b.frames[i].time
          : r.b.seconds + r.a.frames[i].time - r.a.frames[r.b.frames.length].time
    }
    this.total = times.at(-1)! + (r.b.frames.length >= r.a.frames.length ? r.b : r.a).frames.at(-1)!.duration
  }
  frame(t: number) {
    let lo = 0,
      hi = this.times.length
    while (lo < hi) {
      const mid = (lo + hi) >>> 1
      if (this.times[mid] <= t + 0.000001) lo = mid + 1
      else hi = mid
    }
    return Math.max(0, lo - 1)
  }
}

export class Timeline {
  private canvas = el<HTMLCanvasElement>('strip')
  private scrub = field('scrub')
  private result?: Result
  private film: ImageBitmap[] = []
  private marks: Mark[] = []
  clock!: Clock
  constructor(move: (i: number) => void) {
    this.scrub.oninput = () => {
      if (this.result) move(this.clock.frame(this.scrub.valueAsNumber / 1000000))
    }
    new ResizeObserver(() => this.draw()).observe(el('tracks'))
  }
  setResult(r: Result, marks: Mark[]) {
    this.result = r
    this.clock = new Clock(r)
    this.marks = marks
    this.scrub.max = String(Math.round(this.clock.total * 1000000))
    this.film.forEach((b) => b.close())
    this.film = []
    this.draw()
    Promise.all(r.film.map((f) => createImageBitmap(f))).then(
      (film) => {
        if (this.result !== r) {
          film.forEach((b) => b.close())
          return
        }
        this.film = film
        this.draw()
      },
      () => {
        /* Keep measurements and navigation available without filmstrip decoding. */
      },
    )
  }
  seek(i: number) {
    const t = this.clock.times[i]
    this.scrub.value = String(Math.round(t * 1000000))
    this.scrub.setAttribute('aria-valuetext', timeText(t) + ' · 第 ' + (i + 1) + ' 帧')
    el('needle').style.left = (100 * t) / this.clock.total + '%'
  }
  draw() {
    const r = this.result
    if (!r) return
    const { times, total } = this.clock
    const w = this.canvas.clientWidth,
      h = this.canvas.clientHeight
    if (!w || !h) return
    const dpr = Math.min(devicePixelRatio, 2)
    this.canvas.width = Math.round(w * dpr)
    this.canvas.height = Math.round(h * dpr)
    const c = this.canvas.getContext('2d')!
    c.scale(dpr, dpr)
    const y1 = Math.round(h * 0.19),
      y2 = Math.round(h * 0.52),
      y3 = Math.round(h * 0.75)
    const pos = (i: number) => ((times[i] ?? total) * w) / total
    c.fillStyle = '#a2a6b3'
    c.font = (h < 100 ? '9' : '11') + 'px ui-monospace,Consolas,monospace'
    c.textBaseline = 'middle'
    const ideal = total / (w / (w < 500 ? 67 : 61))
    const step =
      [0.1, 0.2, 0.5, 1, 2, 3, 5, 10, 15, 30, 60, 90, 120, 180, 300, 600, 1200, 1800, 3600].find(
        (t) => t >= ideal,
      ) ?? Math.ceil(ideal / 3600) * 3600
    if (h > 54)
      for (let tick = 0; tick <= total; tick += step) {
        const x = (tick * w) / total
        const label = timeText(tick).slice(0, step < 1 ? -2 : -4)
        const width = c.measureText(label).width
        const left = tick ? x - width / 2 : 0
        if (left + width < w || Math.abs(tick - total) < 0.000001)
          c.fillText(label, Math.min(left, w - width), h * 0.065)
        c.fillRect(x, y1 - 5, 1, 3)
        if (h > 94)
          for (let i = 1; i < 5; i++) c.fillRect(Math.round(x + (i * step * w) / total / 5), y1 - 3, 1, 1)
      }
    const filmH = y2 - y1 - 2
    c.save()
    c.beginPath()
    c.roundRect(0, y1, w, filmH, 4)
    c.clip()
    c.fillStyle = '#24262c'
    c.fillRect(0, y1, w, filmH)
    const count = Math.max(1, Math.round(w / (filmH * 1.55)))
    for (let i = 0; i < count && this.film.length; i++) {
      const img = this.film[Math.min(this.film.length - 1, Math.floor(((i + 0.5) / count) * this.film.length))]
      const x = Math.round((i * w) / count),
        width = Math.ceil(((i + 1) * w) / count) - x
      const scale = Math.max(width / img.width, filmH / img.height)
      c.drawImage(
        img,
        (img.width - width / scale) / 2,
        (img.height - filmH / scale) / 2,
        width / scale,
        filmH / scale,
        x,
        y1,
        width,
        filmH,
      )
      c.fillStyle = '#0006'
      c.fillRect(x, y1, 1, filmH)
    }
    c.restore()
    c.fillStyle = '#202126'
    c.fillRect(0, y2 + 3, w, y3 - y2 - 6)
    const bins = new Float32Array(w)
    for (let i = 0; i < r.metrics.length; i++) {
      const m = r.metrics[i]
      if (!m) continue
      const diff = Math.max(0, 1 - m.ssim)
      const x = Math.floor(pos(i))
      for (let j = x; j < Math.max(x + 1, Math.floor(pos(i + 1))); j++) bins[j] = Math.max(bins[j], diff)
    }
    const stride = Math.max(2, Math.round(w / r.metrics.length))
    for (let i = 0; i < w; i++) {
      if (i % stride === stride - 1) continue
      const bh = Math.min(1, Math.sqrt(bins[i] * 4.3))
      c.fillStyle = bins[i] > 0.12 ? '#ffab72' : '#747781'
      const size = Math.max(1, Math.round((y3 - y2 - 8) * bh))
      c.fillRect(i, y3 - 3 - size, 1, size)
    }
    for (const f of r.findings) {
      c.fillStyle =
        f.kind === 'freeze'
          ? '#76dfdc'
          : ['audio', 'silence', 'audioShift'].includes(f.kind)
            ? '#bba7ff'
            : '#ffab72'
      c.fillRect(pos(f.start), y2 - 3, Math.max(2, pos(f.end) - pos(f.start)), 2)
    }
    for (const p of r.b.parts.slice(1)) {
      c.fillStyle = '#eee'
      c.fillRect(pos(p.first) - 1, y1, 1.5, filmH)
    }
    const center = Math.floor((y3 + h) / 2) + 1
    c.fillStyle = '#494b56'
    c.fillRect(0, center, w, 1)
    const waveform = (s: Series) => {
      const values = new Float32Array(w)
      for (const p of s.parts) {
        const audio = p.audio
        if (!audio?.wave.length) continue
        const start = p.start + audio.startPts - p.firstPTS
        for (let j = 0; j < audio.wave.length; j++) {
          const x = Math.floor(((start + j / 100) * w) / total)
          if (x < 0 || x >= w) continue
          const end = Math.min(w, Math.max(x + 1, Math.floor(((start + (j + 1) / 100) * w) / total)))
          for (let k = x; k < end; k++) values[k] = Math.max(values[k], audio.wave[j])
        }
      }
      return values
    }
    const a = waveform(r.a),
      b = waveform(r.b)
    let peak = 0.001
    for (let x = 0; x < w; x++) peak = Math.max(peak, a[x], b[x])
    for (const values of [a, b]) {
      const above = values === a
      c.fillStyle = above ? '#b5d971' : '#a795dc'
      for (let x = 0; x < w; x += 2) {
        const level = Math.max(values[x], values[x + 1] ?? 0)
        const size = Math.sqrt(level / peak) * (h - center - 1)
        if (level > 0.0001) c.fillRect(x, above ? center - 1 : center + 1, 1.45, above ? -size : size)
      }
    }
    for (const m of this.marks) {
      const x = pos(m.frame)
      c.fillStyle = '#d2fc7d'
      c.beginPath()
      c.moveTo(x - 5, y1)
      c.lineTo(x + 5, y1)
      c.lineTo(x, y1 + 7)
      c.fill()
    }
  }
}
