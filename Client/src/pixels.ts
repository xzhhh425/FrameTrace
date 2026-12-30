import type { VideoSample } from 'mediabunny'
import bytes from '../public/pixels.wasm'
import type { Metric } from './model'

interface Kernel {
  memory: WebAssembly.Memory
  __heap_base: WebAssembly.Global
  ft_measure(w: number, h: number, a: number, b: number, u: number, v: number, heat: number, scores: number): void
  ft_planar(uv: number, dest: number, pixels: number): void
  ft_rgb420(w: number, h: number, src: number, bgr: number, dest: number): void
  ft_reduce10(src: number, dest: number, length: number): void
  ft_thumbnail(w: number, h: number, src: number, out: number): void
}
const wasm = new WebAssembly.Instance(new WebAssembly.Module(bytes)).exports as unknown as Kernel
const top = Number(wasm.__heap_base.value)
const preview = top + 64
const map = top + 512
const align = (n: number) => Math.ceil(n / 16) * 16
type Planes = { y: number; uv: number; width: number; height: number; signature: Uint8Array }

// Only the two current pictures and the heat map occupy WASM memory.
// A growing memory invalidates previous typed arrays, so retain offsets only.
export class Pixels {
  private width = 0
  private height = 0
  private blocks = 0
  private count = 0
  private changing = false
  private cursor = 0
  private reserve(end: number) {
    const missing = end - wasm.memory.buffer.byteLength
    if (missing > 0) wasm.memory.grow(Math.ceil(missing / 65536))
  }
  begin(a?: VideoSample) {
    if (a && !this.width) {
      this.width = a.visibleRect.width
      this.height = a.visibleRect.height
      this.blocks = Math.ceil(this.width / 8) * Math.ceil(this.height / 8)
      this.reserve(map + 4 * this.blocks)
      new Float32Array(wasm.memory.buffer, map, this.blocks).fill(0)
    }
    this.cursor = align(map + this.blocks * 4)
  }
  async read(sample: VideoSample): Promise<Planes> {
    const { width, height } = sample.visibleRect
    const y = this.cursor
    const pixels = width * height
    const plane = Math.ceil(width / 2) * Math.ceil(height / 2)
    const format = sample.format
    let uv = y + pixels
    if (format === 'RGBX' || format === 'BGRX' || format === 'RGBA' || format === 'BGRA') {
      // The next picture can reuse the packed buffer as soon as conversion finishes.
      this.cursor = align(uv + plane * 2)
      this.reserve(this.cursor + pixels * 4)
      const [layout] = await sample.copyTo(new Uint8Array(wasm.memory.buffer, this.cursor, pixels * 4))
      if (layout.offset !== 0 || layout.stride !== width * 4)
        throw new Error('当前设备无法输出连续的 RGB 像素。')
      wasm.ft_rgb420(width, height, this.cursor, format.startsWith('B') ? 1 : 0, y)
    } else if (format === 'NV12' || format === 'I420' || format === 'I420P10') {
      uv = await this.read420(sample, format, pixels, plane)
    } else {
      throw new Error(
        '当前解码器输出 ' + (format ?? '不可读取的像素格式') + '，请使用 4:2:0 的 H.264 或 HEVC 视频。',
      )
    }
    wasm.ft_thumbnail(width, height, y, preview)
    const signature = new Uint8Array(wasm.memory.buffer, preview, 384).slice()
    return { y, uv, width, height, signature }
  }
  private async read420(
    sample: VideoSample,
    format: 'NV12' | 'I420' | 'I420P10',
    pixels: number,
    plane: number,
  ) {
    const y = this.cursor
    const { width } = sample.visibleRect
    const size = sample.allocationSize()
    const depth = format === 'I420P10' ? 2 : 1
    if (size !== (pixels + plane * 2) * depth) throw new Error('解码器返回的画面布局与可见尺寸不一致。')
    const tmp = y + size
    this.cursor = align(tmp + (format === 'NV12' ? 2 * plane : 0))
    this.reserve(this.cursor)
    const layout = await sample.copyTo(new Uint8Array(wasm.memory.buffer, y, size))
    if (layout[0]?.offset !== 0 || layout[0].stride !== width * depth || layout[1]?.offset !== pixels * depth) {
      throw new Error('当前设备无法输出连续的 4:2:0 像素。')
    }
    if (depth === 2) wasm.ft_reduce10(y, y, pixels + plane * 2)
    if (format === 'NV12') wasm.ft_planar(y + pixels, tmp, plane)
    return format === 'NV12' ? tmp : y + pixels
  }
  compare(a?: Planes, b?: Planes, accumulate = false): Metric | null {
    if (!a || !b || a.width !== b.width || a.height !== b.height) return null
    if (accumulate && (a.width !== this.width || a.height !== this.height)) this.changing = true
    const heat = accumulate && !this.changing ? map : 0
    wasm.ft_measure(a.width, a.height, a.y, b.y, a.uv, b.uv, heat, top)
    if (heat) this.count++
    const [ssim, mae, chroma, mse] = new Float64Array(wasm.memory.buffer, top, 4)
    return { ssim, mae, chroma, mse }
  }
  heat() {
    if (this.changing || !this.count) return new Float32Array(0)
    return new Float32Array(wasm.memory.buffer, map, this.blocks).map((x) => x / this.count)
  }
}

export function heatmap(values: Float32Array, width: number, rotation: number, flip: boolean) {
  if (!values.length) return null
  const height = values.length / width
  const image = new ImageData(width, height)
  const palette = [
    [8, 12, 22],
    [32, 40, 85],
    [109, 55, 145],
    [230, 77, 78],
    [255, 179, 58],
    [255, 249, 179],
  ]
  const limit = Math.max(1.5, values.slice().sort()[Math.floor((values.length - 1) * 0.995)])
  values.forEach((v, i) => {
    const pos = Math.min(5, (5 * v) / limit)
    const k = Math.min(4, Math.floor(pos)),
      t = pos - k
    for (let c = 0; c < 3; c++) image.data[4 * i + c] = palette[k][c] * (1 - t) + palette[k + 1][c] * t
    image.data[4 * i + 3] = 255
  })
  const raw = new OffscreenCanvas(width, height)
  raw.getContext('2d')!.putImageData(image, 0, 0)
  if (!rotation && !flip) return raw
  const swap = rotation % 180 !== 0
  const result = new OffscreenCanvas(swap ? height : width, swap ? width : height)
  const ctx = result.getContext('2d')!
  ctx.translate(result.width / 2, result.height / 2)
  ctx.scale(flip ? -1 : 1, 1)
  ctx.rotate((rotation * Math.PI) / 180)
  ctx.drawImage(raw, -width / 2, -height / 2)
  return result
}
