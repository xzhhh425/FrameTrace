// Frame indices and intervals are zero-based and half-open in the client.
// Report files use the original Mac convention: one-based, inclusive.
export type Kind =
  | 'offset'
  | 'freeze'
  | 'count'
  | 'timing'
  | 'parts'
  | 'picture'
  | 'format'
  | 'audio'
  | 'audioShift'
  | 'silence'
  | 'limited'

export interface Finding {
  kind: Kind
  start: number
  end: number
  focus: number
  at: number
  offset: number
  title: string
  detail: string
}

export type Mark = { frame: number; note: string }
export type Metric = { ssim: number; mae: number; chroma: number; mse: number }
export type Frame = { time: number; pts: number; duration: number; part: number; motion: number }
export type AudioInfo = {
  codec: string
  channels: number
  sampleRate: number
  packetCount: number
  packetPayloadSha256: string
  startPts: number
  declaredEndPts: number
  endPts: number | null
  samplesPerChannel: number | null
  wave: Float32Array
  gaps: { time: number; delta: number }[]
}
export interface Part {
  name: string
  bytes: number
  sha256: string
  first: number
  end: number
  start: number
  duration: number
  firstPTS: number
  width: number
  height: number
  rotation: number
  flip: boolean
  color: string
  codec: string
  pixelFormat: string
  videoTrackCount: number
  audioTrackCount: number
  audio?: AudioInfo
}
export interface Series {
  parts: Part[]
  frames: Frame[]
  seconds: number
  payload?: string
  packets: number
}
export interface Result {
  title: string
  example: boolean
  created: string
  a: Series
  b: Series
  metrics: (Metric | null)[]
  offsets: Int8Array
  heat: Float32Array
  heatWidth: number
  film: Blob[]
  findings: Finding[]
  worst: number | null
  mean: number | null
  compared: number
  identical: number
  drift: number
  firstChanged: number | null
  audioResult: string
  summary: string
  headline: string
}
export interface Files {
  a: File
  b: File[]
  example: boolean
}
export type Progress = (fraction: number, stage: string, detail: string) => void
export type Request =
  | { type: 'scan'; files: Files }
  | { type: 'get'; id: number; index: number; delta: number; size: number }
  | { type: 'export'; result: Result; files: Files; marks: Mark[]; images: boolean }
export type Picture = {
  type: 'picture'
  id: number
  index: number
  delta: number
  a: ImageBitmap | null
  b: ImageBitmap | null
  score: number | null
}
export type ResponseMessage =
  | { type: 'progress'; fraction: number; stage: string; detail: string }
  | { type: 'done'; result: Result }
  | { type: 'error'; message: string; action: Request['type']; id?: number }
  | Picture
  | { type: 'archive'; bytes: Uint8Array<ArrayBuffer> }

export function timeText(seconds: number) {
  const ms = Math.max(0, Math.round(seconds * 1000))
  const part = (n: number, digits = 2) => String(n).padStart(digits, '0')
  const h = Math.floor(ms / 3600000)
  return (
    (h ? part(h) + ':' : '') +
    part(Math.floor(ms / 60000) % 60) +
    ':' +
    part(Math.floor(ms / 1000) % 60) +
    '.' +
    part(ms % 1000, 3)
  )
}
export function at(r: Result, i: number) {
  return (r.b.frames[i] ?? r.a.frames[i]).time
}
export function frameAt(series: Series, t: number) {
  let low = 0,
    high = series.frames.length
  while (low < high) {
    const mid = (low + high) >>> 1
    if (series.frames[mid].time <= t + 0.000001) low = mid + 1
    else high = mid
  }
  return Math.max(0, low - 1)
}
export const same = (m: Metric) => m.mae === 0 && m.chroma === 0
export const inferred = (k: Kind) => ['offset', 'freeze', 'audioShift', 'picture', 'silence'].includes(k)
export const sideName = (s: Series) => (s.parts.length === 1 ? s.parts[0].name : s.parts.length + ' 个切片')
export const deltaText = (n: number) => (n > 0 ? '+' : '') + n
export const audioCopied = (a: Series, b: Series) =>
  !!a.payload && a.payload === b.payload && a.packets === b.packets
export function partLabel(r: Result, i: number) {
  const frame = r.b.frames[i]
  if (!frame || r.b.parts.length === 1) return ''
  const p = r.b.parts[frame.part]
  return p.name + ' · 片内第 ' + (i - p.first + 1) + ' 帧'
}
export function isMovie(name: string) {
  return /\.(mp4|m4v|mov)$/i.test(name)
}
export function sorted(files: File[]) {
  const compare = new Intl.Collator('en', { numeric: true, sensitivity: 'base' }).compare
  return [...files].sort((a, b) => compare(a.name, b.name) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0))
}
