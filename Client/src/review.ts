import { align, estimateLag } from './alignment'
import { audioCopied, frameAt, same, timeText } from './model'
import type { Files, Finding, Kind, Metric, Part, Result, Series } from './model'

type Add = (
  kind: Kind,
  start: number,
  end: number,
  title: string,
  detail: string,
  focus?: number,
  offset?: number,
  at?: number,
) => void
const ms = (s: number) => Math.round(Math.abs(s) * 1000) + ' ms'
const db = (wave: Float32Array) => wave.map((v) => 20 * Math.log10(Math.max(0.0001, v)))

function sound(a: Series, b: Series, add: Add) {
  const base = a.parts[0],
    reference = base.audio
  const copied = audioCopied(a, b)
  const envelope = !copied && reference?.wave.length ? db(reference.wave) : null
  for (const [name, series] of [
    ['A', a],
    ['B', b],
  ] as const) {
    for (const p of series.parts) {
      const audio = p.audio
      if (!audio) continue
      if (audio.endPts === null) {
        add(
          'limited',
          p.first,
          p.end,
          name + ' 音轨无法解码',
          '已核对音频包与轨道时间，未检查解码采样、静音或音量变化。',
        )
        continue
      }
      const delta = audio.endPts - audio.declaredEndPts
      if (Math.abs(delta) >= 0.045) {
        const t = Math.max(p.start, p.start + Math.min(audio.endPts, audio.declaredEndPts) - p.firstPTS)
        const index = Math.min(p.end - 1, frameAt(series, t))
        add(
          'audio',
          index,
          p.end,
          name + ' 解码音频比轨道' + (delta < 0 ? '早' : '晚') + ' ' + ms(delta) + ' 结束',
          '「' +
            p.name +
            '」声明止于 ' +
            timeText(audio.declaredEndPts) +
            '，实际采样止于 ' +
            timeText(audio.endPts) +
            '。',
          index,
          0,
          t,
        )
      }
      if (audio.gaps.length) {
        const gap = audio.gaps[0]
        const index = Math.min(p.end - 1, Math.max(p.first, frameAt(series, p.start + gap.time - p.firstPTS)))
        add(
          'audio',
          index,
          index + 1,
          name + ' 音频时间不连续',
          '「' + p.name + '」有 ' + audio.gaps.length + ' 处不连续，首处相差 ' + ms(gap.delta) + '。',
        )
      }
    }
  }
  for (const p of b.parts) {
    const audio = p.audio
    if (!!reference !== !!audio) {
      add(
        'audio',
        p.first,
        p.end,
        reference ? 'B 缺少音轨' : 'B 新增音轨',
        '「' + p.name + '」与 A 的音轨情况不同。',
      )
      continue
    }
    if (!audio || !reference) continue
    if (reference.sampleRate !== audio.sampleRate || reference.channels !== audio.channels) {
      add('audio', p.first, p.end, '音频规格变化', '「' + p.name + '」的声道数或采样率与 A 不同。')
    }
    const start = audio.startPts - p.firstPTS
    const end = audio.declaredEndPts - p.firstPTS
    const refStart = reference.startPts - base.firstPTS
    const startDiff = start - (p.first === 0 ? refStart : 0)
    if (Math.abs(startDiff) >= 0.045) {
      add(
        'audio',
        p.first,
        p.first + 1,
        '音轨起点偏移 ' + ms(startDiff),
        '「' + p.name + '」相对画面起点为 ' + (start * 1000).toFixed(1) + ' ms。请核对编码预留与剪辑。',
      )
    }
    const refTail = p.end === b.frames.length ? reference.declaredEndPts - base.firstPTS - a.seconds : 0
    const tail = end - p.duration - refTail
    if (Math.abs(tail) >= 0.045) {
      const t = p.start + Math.min(p.duration, Math.max(0, end))
      const index = Math.min(p.end - 1, Math.max(p.first, frameAt(b, t)))
      const label =
        Math.abs(refTail) < 0.0005
          ? '音轨' + (tail < 0 ? '提前' : '延后') + ' ' + ms(tail) + ' 结束'
          : '音画尾差变化 ' + ms(tail)
      const detail =
        Math.abs(refTail) < 0.0005
          ? '「' +
            p.name +
            '」音轨止于 ' +
            timeText(end) +
            '，画面止于 ' +
            timeText(p.duration) +
            '。均从该片首帧起算。'
          : '音轨结束时间减画面结束时间，A 为 ' +
            (refTail * 1000).toFixed(1) +
            ' ms，B 为 ' +
            ((end - p.duration) * 1000).toFixed(1) +
            ' ms。'
      add('audio', index, p.end, label, detail, index, 0, t)
    }
    if (envelope && audio.wave.length && !audio.gaps.length && !reference.gaps.length) {
      audioChanges(b, p, reference.wave, envelope, refStart, add)
    }
  }
  if (!b.parts.some((p) => p.audio)) return reference ? 'B 无音轨' : '均无音轨'
  if (!reference) return 'A 无音轨'
  if (!b.payload) return '部分切片无音轨'
  return copied ? '包数与载荷一致' : '包数或载荷不同'
}

function audioChanges(b: Series, p: Part, wave: Float32Array, x: Float32Array, refStart: number, add: Add) {
  const audio = p.audio!,
    y = audio.wave
  const start = p.start + audio.startPts - p.firstPTS
  const base = Math.round((start - refStart) * 100)
  const limit = Math.min(y.length, wave.length - base, Math.floor((p.start + p.duration - start) * 100))
  const focus = (i: number) => Math.max(p.first, Math.min(p.end - 1, frameAt(b, start + i / 100)))
  let i = Math.max(0, -base, Math.ceil((p.start - start) * 100))
  while (i < limit) {
    if (!(y[i] < 0.0003)) {
      i++
      continue
    }
    const lo = i
    let heard = 0
    while (i < limit && y[i] < 0.0003) {
      if (wave[i + base] > 0.002) heard++
      i++
    }
    if (i - lo >= 20 && heard * 2 > i - lo) {
      add(
        'silence',
        focus(lo),
        focus(i) + 1,
        '疑似新增静音 · ' + (i - lo) * 10 + ' ms',
        '「' + p.name + '」此处音频能量接近零，同段 A 有声音。',
        focus(lo),
        0,
        start + lo / 100,
      )
    }
  }
  const high = Math.min(y.length, x.length - base - 50)
  const target = db(y)
  const runs: { lo: number; hi: number; lag: number; best: number }[] = []
  for (let lo = Math.max(0, 50 - base); lo < high; lo += 600) {
    const hi = Math.min(high, lo + 600)
    const found = estimateLag(x, target, base, lo, hi)
    if (!found) continue
    const prior = runs.at(-1)
    if (prior?.hi === lo && prior.lag === found.lag) {
      prior.hi = hi
      prior.best = Math.min(prior.best, found.best)
    } else runs.push({ lo, hi, ...found })
  }
  for (const r of runs) {
    add(
      'audioShift',
      focus(r.lo),
      focus(r.hi) + 1,
      '音频内容疑似' + (r.lag > 0 ? '提前' : '滞后') + ' ' + Math.abs(r.lag) * 10 + ' ms',
      '音量变化在移动后相关系数为 ' + r.best.toFixed(3) + '。请分别试听两个版本。',
    )
  }
}

export function review(
  files: Files,
  a: Series,
  b: Series,
  metrics: (Metric | null)[],
  left: Uint8Array[],
  right: Uint8Array[],
  heat: Float32Array,
  heatWidth: number,
  film: Blob[],
): Result {
  const { offsets, shifts, holds } = align(a.frames, b.frames, left, right)
  const findings: Finding[] = []
  const add: Add = (kind, start, end, title, detail, focus = start, offset = 0, at) => {
    findings.push({
      kind,
      start,
      end,
      title,
      detail,
      focus,
      offset,
      at: at ?? (b.frames[focus] ?? a.frames[focus]).time,
    })
  }
  const common = Math.min(left.length, right.length)
  const threshold = Math.max(0.002, (0.3 * a.seconds) / left.length)
  let drift = 0,
    firstDrift = -1,
    largest = 0,
    sum = 0,
    compared = 0,
    identical = 0
  let worst: number | null = null,
    firstChanged: number | null = null
  for (let i = 0; i < common; i++) {
    const delta = b.frames[i].time - a.frames[i].time
    if (Math.abs(delta) > drift) {
      drift = Math.abs(delta)
      largest = delta
    }
    if (Math.abs(delta) > threshold && firstDrift < 0) firstDrift = i
    const m = metrics[i]
    if (!m) continue
    sum += m.ssim
    compared++
    if (same(m)) identical++
    else if (firstChanged === null) firstChanged = i
    if (worst === null || metrics[worst]!.ssim > m.ssim) worst = i
  }
  if (left.length !== right.length)
    add(
      'count',
      common,
      metrics.length,
      '帧数相差 ' + Math.abs(left.length - right.length) + ' 帧',
      'A 有 ' +
        left.length +
        ' 帧，B 有 ' +
        right.length +
        ' 帧。此处是同序比对的尽头，变化可能发生在更早的位置。',
    )
  const names = b.parts.map((p) => /^(\d+)\.[^.]+$/.exec(p.name)?.[1])
  const numeric = names.every((n) => n !== undefined)
  const base = a.parts[0]
  for (const [index, p] of b.parts.entries()) {
    if (numeric && index && BigInt(names[index]!) !== BigInt(names[index - 1]!) + 1n) {
      add(
        'parts',
        p.first,
        p.end,
        '切片编号不连续或重复',
        b.parts[index - 1].name + ' → ' + p.name + '。请确认是否有遗漏。',
      )
    }
    if (
      p.width !== base.width ||
      p.height !== base.height ||
      p.rotation !== base.rotation ||
      p.flip !== base.flip
    ) {
      add(
        'format',
        p.first,
        p.end,
        '画幅或方向不同',
        'A 为 ' +
          base.width +
          '×' +
          base.height +
          '，B 为 ' +
          p.width +
          '×' +
          p.height +
          '。仅在解码尺寸一致时比较像素。',
      )
    }
    if (p.color !== base.color)
      add('format', p.first, p.end, '色彩标记不同', 'A 为 ' + base.color + '，B 为 ' + p.color + '。')
  }
  if (compared < common && !findings.some((f) => f.kind === 'format')) {
    const i = metrics.indexOf(null)
    add('format', i, i + 1, '解码尺寸不同', '不同尺寸的画面未计算像素相似度。')
  }
  const ptsDiff = b.parts[0].firstPTS - base.firstPTS
  if (Math.abs(ptsDiff) > threshold)
    add(
      'timing',
      0,
      1,
      '首帧时间不同',
      'B 首帧相对 A 为 ' + (ptsDiff * 1000).toFixed(1) + ' ms。后续比较以各自首帧为零点。',
    )
  if (firstDrift >= 0)
    add(
      'timing',
      firstDrift,
      firstDrift + 1,
      '同序帧时间偏移',
      '第 ' + (firstDrift + 1) + ' 帧开始出现偏移，B 相对 A 的最大偏移为 ' + (largest * 1000).toFixed(1) + ' ms。',
    )
  else if (left.length === right.length && Math.abs(a.seconds - b.seconds) > threshold) {
    add(
      'timing',
      common - 1,
      common,
      '视频时长不同',
      'A 为 ' + timeText(a.seconds) + '，B 为 ' + timeText(b.seconds) + '。',
    )
  }
  for (const s of shifts) {
    const first = s.start + 1
    add(
      'offset',
      s.start,
      s.end,
      '疑似' + (s.delta > 0 ? '提前' : '滞后') + ' ' + Math.abs(s.delta) + ' 帧',
      'B 第 ' +
        first +
        ' 帧更接近 A 第 ' +
        (first + s.delta) +
        ' 帧。试对齐 ' +
        (s.end - s.start) +
        ' 帧后，缩略图平均差异下降 ' +
        (s.gain * 100).toFixed(1) +
        '%。',
      s.start,
      s.delta,
    )
  }
  const held = new Uint8Array(common)
  for (const [start, end] of holds) {
    held.fill(1, start, end)
    add(
      'freeze',
      start,
      end,
      '连续 ' + (end - start) + ' 帧近似静止',
      'B 第 ' + (start + 1) + '–' + end + ' 帧变化很小，同段 A 仍在运动。请检查补帧或停顿。',
    )
  }
  function unusual(i: number) {
    const m = metrics[i]
    return m && !offsets[i] && !held[i] && (m.ssim < 0.88 || m.mae > 10 || m.chroma > 7)
  }
  let i = 0
  while (i < common) {
    if (!unusual(i)) {
      i++
      continue
    }
    const start = i
    let focus = i
    while (i < common && unusual(i)) {
      if (metrics[i]!.ssim < metrics[focus]!.ssim) focus = i
      i++
    }
    add(
      'picture',
      start,
      i,
      i - start + ' 帧画面差异较大',
      '亮度 SSIM 最低为 ' +
        metrics[focus]!.ssim.toFixed(5) +
        '，位于第 ' +
        (focus + 1) +
        ' 帧。调色或水印也可能产生变化。',
      focus,
    )
  }
  const audioResult = sound(a, b, add)
  findings.sort((x, y) => x.focus - y.focus)
  const headline = shifts.length
    ? '画面疑似错开 ' + Math.abs(shifts[0].delta) + ' 帧'
    : left.length !== right.length
      ? 'B 比 A ' + (right.length > left.length ? '多' : '少') + ' ' + Math.abs(left.length - right.length) + ' 帧'
      : (findings[0]?.title ??
        (b.parts.length === 1 && base.sha256 === b.parts[0].sha256
          ? '两份文件逐字节一致'
          : identical === metrics.length
            ? '解码画面一致'
            : '未检出明显异常'))
  const summary =
    shifts.length && a.frames.length === b.frames.length && Math.abs(a.seconds - b.seconds) < 0.0005
      ? '两边都是 ' + left.length + ' 帧、' + a.seconds.toFixed(2) + ' 秒。仅核对时长和帧数会漏掉这段错位。'
      : '已比较 ' +
        compared +
        ' 对画面，' +
        identical +
        ' 对解码像素相同。' +
        (findings.length ? '请逐项复核。' : '未命中当前提示条件。')
  return {
    a,
    b,
    metrics,
    offsets,
    heat,
    heatWidth,
    film,
    findings,
    worst,
    mean: compared ? sum / compared : null,
    compared,
    identical,
    drift,
    firstChanged,
    audioResult,
    summary,
    headline,
    example: files.example,
    title: files.example ? '越岭' : files.a.name.replace(/\.[^.]+$/, ''),
    created: new Date().toISOString(),
  }
}
