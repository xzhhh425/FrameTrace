import { VideoSampleSink } from 'mediabunny'
import type { VideoSample } from 'mediabunny'
import { canvasOf, openMedia } from './media'
import type { Files, Result, Series } from './model'
import { Pixels } from './pixels'

// Retain only the displayed samples. Seek by the original presentation time,
// then verify the returned timestamp (including at a cut and on VFR input).
class Cursor {
  private media?: Awaited<ReturnType<typeof openMedia>>
  private stream?: ReturnType<VideoSampleSink['samples']>
  private current?: VideoSample
  private part = -1
  private index = -1

  constructor(
    private series: Series,
    private files: File[],
  ) {}

  async close() {
    this.current?.close()
    this.current = undefined
    await this.stream?.return()
    this.stream = undefined
    this.media?.input.dispose()
    this.media = undefined
    this.index = this.part = -1
  }

  async frame(i: number) {
    const target = this.series.frames[i]
    if (!target) return
    if (this.index === i && this.current) return this.current
    if (target.part !== this.part) {
      await this.close()
      this.media = await openMedia(this.files[target.part])
      this.part = target.part
    }
    this.current?.close()
    this.current = undefined
    const sink = new VideoSampleSink(this.media!.video)
    if (!this.stream || i < this.index || i - this.index > 12) {
      await this.stream?.return()
      this.stream = sink.samples(Math.max(0, target.pts - 0.000001))
    }
    while (true) {
      const next = await this.stream.next()
      if (next.done) break
      const distance = next.value.timestamp - target.pts
      if (Math.abs(distance) < 0.000001) {
        this.current = next.value
        break
      }
      next.value.close()
      if (distance > 0) break
    }
    if (!this.current) {
      await this.stream.return()
      this.stream = undefined
      const exact = await sink.getSample(target.pts + 0.0000005)
      if (!exact || Math.abs(exact.timestamp - target.pts) >= 0.000001) {
        exact?.close()
        throw new Error('无法精确读取第 ' + (i + 1) + ' 帧。请确认源文件没有改变或移除。')
      }
      this.current = exact
    }
    this.index = i
    return this.current
  }
}

export class Pictures {
  private a: Cursor
  private b: Cursor
  private pixels = new Pixels()

  constructor(
    private result: Result,
    files: Files,
  ) {
    this.a = new Cursor(result.a, [files.a])
    this.b = new Cursor(result.b, files.b)
  }

  async pair(i: number, delta: number, size: number) {
    const [a, b] = await Promise.all([this.a.frame(i + delta), this.b.frame(i)])
    let score = this.result.metrics[i]?.ssim ?? null
    if (delta && a && b) {
      this.pixels.begin(a)
      score = this.pixels.compare(await this.pixels.read(a), await this.pixels.read(b))?.ssim ?? null
    }
    return { a: a ? canvasOf(a, size) : null, b: b ? canvasOf(b, size) : null, score }
  }
  async close() {
    await Promise.all([this.a.close(), this.b.close()])
  }
}
