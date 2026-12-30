import { heatmap } from './pixels'
import { deltaText, partLabel } from './model'
import type { Picture, Result } from './model'
import { btn, el, field, pressed, replaceIcon, set, toast } from './ui'

type Mode = 'wipe' | 'side' | 'diff' | 'heat'
const modes: Mode[] = ['wipe', 'side', 'diff', 'heat']
const clamp = (x: number, min: number, max: number) => Math.max(min, Math.min(max, x))
type Surface = ImageBitmap | OffscreenCanvas

export function closePicture(p?: Picture) {
  p?.a?.close()
  p?.b?.close()
}

export class Viewer {
  private viewer = el('viewer')
  private stage = el('stage')
  private canvas = el<HTMLCanvasElement>('screen')
  private ctx = this.canvas.getContext('2d', { alpha: false })!
  private wipe = field('wipe')
  private result?: Result
  private map: OffscreenCanvas | null = null
  private diff?: OffscreenCanvas
  private picture?: Picture
  private zoom = 1
  private dx = 0
  private dy = 0
  private drag?: { x: number; y: number; split: boolean }
  private solo?: 'a' | 'b'
  private mode: Mode = 'wipe'

  constructor(private refresh: () => void) {
    new ResizeObserver(() => this.draw()).observe(this.viewer)
    el('views')
      .querySelectorAll<HTMLButtonElement>('button')
      .forEach((b, i) => (b.onclick = () => this.select(i)))
    this.wipe.oninput = () => this.draw()
    btn('focus').onclick = () => {
      const active = document.body.classList.toggle('focus')
      replaceIcon('focus', active ? 'Minimize' : 'Maximize')
      pressed(btn('focus'), active)
      if (active) window.scrollTo(0, 0)
      this.refresh()
    }
    btn('zoom').onclick = () => this.scale(this.zoom === 1 ? 2 : this.zoom === 2 ? 4 : 1)
    this.stage.ondblclick = () => this.scale(this.zoom === 1 ? 2 : 1)
    this.stage.onpointerdown = (e) => {
      if (this.zoom === 1 || e.target === this.wipe) return
      this.drag = {
        x: e.clientX,
        y: e.clientY,
        split: !this.wipe.hidden && el('split').contains(e.target as Node),
      }
      this.stage.setPointerCapture(e.pointerId)
    }
    this.stage.onpointermove = (e) => {
      if (!this.drag || !this.stage.hasPointerCapture(e.pointerId)) return
      if (this.drag.split) {
        const box = this.stage.getBoundingClientRect()
        this.wipe.value = String(Math.round(1000 * clamp((e.clientX - box.left) / box.width, 0, 1)))
      } else {
        this.dx += (e.clientX - this.drag.x) / this.stage.clientWidth
        this.dy += (e.clientY - this.drag.y) / this.stage.clientHeight
      }
      this.drag.x = e.clientX
      this.drag.y = e.clientY
      this.draw()
    }
    this.stage.onlostpointercapture = () => {
      this.drag = undefined
    }
  }
  setResult(r: Result) {
    closePicture(this.picture)
    this.picture = undefined
    this.diff = undefined
    this.result = r
    const p = r.a.parts[0]
    this.map = heatmap(r.heat, r.heatWidth, p.rotation, p.flip)
    this.wipe.value = '500'
    this.solo = undefined
    this.mode = 'wipe'
    this.scale(1, false)
    this.select(0)
  }
  size() {
    const width = Math.max(this.viewer.clientWidth, this.viewer.clientHeight)
    return Math.max(
      720,
      Math.min(this.zoom > 1 ? 3840 : 1920, Math.ceil((width * devicePixelRatio * this.zoom) / 160) * 160),
    )
  }
  show(p: Picture) {
    closePicture(this.picture)
    this.picture = p
    this.diff = undefined
    this.draw()
  }
  private scale(n: number, refresh = true) {
    this.zoom = n
    this.dx = this.dy = 0
    el('zoom').querySelector('span')!.textContent = n === 1 ? '适应' : n + '×'
    replaceIcon('zoom', n === 4 ? 'ZoomOut' : 'ZoomIn')
    this.stage.style.cursor = n > 1 ? 'grab' : ''
    this.draw()
    if (refresh) this.refresh()
  }
  select(index: number) {
    if (!modes[index]) return
    if (index === 3 && !this.map) {
      toast('没有同尺寸画面可用于累积统计')
      return
    }
    this.mode = modes[index]
    el('views')
      .querySelectorAll('button')
      .forEach((b, i) => pressed(b, i === index))
    this.draw()
  }
  only(side?: 'a' | 'b') {
    if (this.solo !== side) {
      this.solo = side
      this.draw()
    }
  }
  private difference(a: ImageBitmap, b: ImageBitmap) {
    if (this.diff) return this.diff
    const { width: w, height: h } = a
    const surface = new OffscreenCanvas(w, h)
    const ctx = surface.getContext('2d', { willReadFrequently: true })!
    ctx.drawImage(a, 0, 0)
    ctx.globalCompositeOperation = 'difference'
    ctx.drawImage(b, 0, 0)
    const pixels = ctx.getImageData(0, 0, w, h)
    for (let i = 0; i < pixels.data.length; i += 4) {
      pixels.data[i] *= 6
      pixels.data[i + 1] *= 6
      pixels.data[i + 2] *= 6
    }
    ctx.putImageData(pixels, 0, 0)
    this.diff = surface
    return surface
  }

  draw() {
    const r = this.result,
      p = this.picture
    if (!r || !p || !this.viewer.clientHeight || !this.viewer.clientWidth) return
    const { a, b, index: i, delta } = p
    const heat = this.mode === 'heat' && !this.solo
    const side = this.mode === 'side' && !this.solo
    const wipe = this.mode === 'wipe' && !this.solo && !!(a && b)
    const base = (heat ? this.map : this.solo === 'b' ? b : a) ?? b ?? a
    const ratio = side ? 2 * (base ? base.width / base.height : 16 / 9) : base ? base.width / base.height : 16 / 9
    const width = Math.min(this.viewer.clientWidth, this.viewer.clientHeight * ratio)
    this.stage.style.width = width + 'px'
    this.stage.style.height = width / ratio + 'px'
    const w = Math.max(1, Math.round(width * Math.min(devicePixelRatio, 2))),
      h = Math.max(1, Math.round(w / ratio))
    if (this.canvas.width !== w) this.canvas.width = w
    if (this.canvas.height !== h) this.canvas.height = h
    const c = this.ctx
    c.fillStyle = '#06070a'
    c.fillRect(0, 0, w, h)
    const max = (this.zoom - 1) / 2
    this.dx = clamp(this.dx, -max, max)
    this.dy = clamp(this.dy, -max, max)
    const draw = (pic: Surface | null, x = 0, width = w) => {
      if (!pic) return
      const f = Math.min(width / pic.width, h / pic.height) * this.zoom
      const dw = pic.width * f,
        dh = pic.height * f
      c.save()
      c.beginPath()
      c.rect(x, 0, width, h)
      c.clip()
      c.imageSmoothingEnabled = heat || this.zoom === 1
      c.drawImage(pic, x + (width - dw) / 2 + this.dx * width, (h - dh) / 2 + this.dy * h, dw, dh)
      c.restore()
    }
    const cut = Number(this.wipe.value) / 1000
    let caption = partLabel(r, i),
      blank = ''
    if (this.solo) {
      const chosen = p[this.solo]
      if (chosen) draw(chosen)
      else blank = '当前帧缺少 ' + this.solo.toUpperCase() + ' 画面'
    } else if (heat) {
      draw(this.map)
      caption = '全片累积差异 · 越亮代表平均差异越大'
    } else if (side) {
      draw(a, 0, w / 2)
      draw(b, w / 2, w / 2)
      c.fillRect(Math.floor(w / 2) - 1, 0, 2, h)
    } else if (this.mode === 'diff') {
      if (!a || !b) blank = '当前帧缺少一侧画面'
      else if (a.width !== b.width || a.height !== b.height || !r.metrics[i])
        blank = '不同画幅无法直接取差值，请选并排'
      else {
        draw(this.difference(a, b))
        caption = '预览 RGB 绝对差 ×6'
      }
    } else if (a && b) {
      draw(a)
      c.save()
      c.beginPath()
      c.rect(Math.round(w * cut), 0, w, h)
      c.clip()
      draw(b)
      c.restore()
    } else draw(a ?? b)
    if (delta && !heat && !this.solo && p.score !== null && r.metrics[i]) {
      caption =
        'A ' + deltaText(delta) + ' 帧 · SSIM ' + r.metrics[i]!.ssim.toFixed(5) + ' → ' + p.score.toFixed(5)
    }
    this.stage.style.setProperty('--split', cut * 100 + '%')
    el('split').hidden = this.wipe.hidden = !wipe
    // When zoomed, drag outside the divider to pan both pictures together.
    this.wipe.style.pointerEvents = this.zoom > 1 ? 'none' : 'auto'
    el('split').style.pointerEvents = this.zoom > 1 ? 'auto' : 'none'
    this.stage.querySelector<HTMLElement>('.ta')!.hidden = heat || this.solo === 'b'
    this.stage.querySelector<HTMLElement>('.tb')!.hidden = heat || this.solo === 'a'
    set('frame-a', a ? '#' + (i + delta + 1) : '缺帧')
    set('frame-b', b ? '#' + (i + 1) : '缺帧')
    set('caption', caption)
    el('caption').hidden = !caption || !!blank
    set('no-image', blank)
    el('no-image').hidden = !blank
  }
}
