import { AudioSampleSink, BlobSource, EncodedPacketSink, Input, MP4, QTFF, VideoSampleSink } from 'mediabunny'
import type { InputAudioTrack, InputTrack, VideoSample } from 'mediabunny'
import { sha256 } from '@noble/hashes/sha2.js'
import { bytesToHex } from '@noble/hashes/utils.js'
import { readEdits } from './edits'
import type { Edit } from './edits'
import { Pixels } from './pixels'
import { review } from './review'
import type { AudioInfo, Files, Metric, Part, Progress, Series } from './model'

type Hash = ReturnType<typeof sha256.create>

async function digest(file: File, progress: (bytes: number) => void) {
  const hash = sha256.create()
  const block = 2 * 1024 * 1024
  for (let i = 0; i < file.size; i += block) {
    const data = await file.slice(i, i + block).arrayBuffer()
    hash.update(new Uint8Array(data))
    progress(data.byteLength)
  }
  return bytesToHex(hash.digest())
}

function preferred<T extends InputTrack>(tracks: T[], edits: Map<number, Edit>) {
  const track = tracks.find((t) => edits.get(t.id)?.enabled) ?? tracks[0]
  if (track && edits.get(track.id)?.complex)
    throw new Error('包含多段剪辑或变速编辑，无法保证逐帧定位。请先导出连续视频。')
  return track
}

export async function openMedia(file: File) {
  const input = new Input({
    source: new BlobSource(file, { maxCacheSize: 4 * 1024 * 1024 }),
    formats: [MP4, QTFF],
  })
  try {
    const edits = await readEdits(file)
    const videos = await input.getVideoTracks()
    const audios = await input.getAudioTracks()
    const video = preferred(videos, edits)
    const audio = preferred(audios, edits)
    if (!video) throw new Error('没有视频轨。')
    const codec = await video.getCodec()
    if (!(await video.canDecode())) {
      throw new Error(
        '当前设备无法解码 ' + (codec ?? '此视频格式') + '。请使用系统可解码的 H.264 MP4，或在另一台设备核验。',
      )
    }
    const span = edits.get(video.id)
    const first = Math.max(span?.start ?? 0, await video.getFirstTimestamp())
    const end = span?.end ?? (await video.computeDuration())
    if (!(end > first && Number.isFinite(end))) throw new Error('视频时间范围无效。')
    return {
      input,
      video,
      audio,
      videos: videos.length,
      audios: audios.length,
      codec: codec === 'avc' ? 'H.264' : codec === 'hevc' ? 'HEVC' : (codec ?? '未知').toUpperCase(),
      first,
      end,
      span,
      audioSpan: audio && edits.get(audio.id),
    }
  } catch (error) {
    input.dispose()
    throw error
  }
}

async function audioInfo(track: InputAudioTrack, edit: Edit | undefined, payload: Hash) {
  const own = sha256.create()
  const info: AudioInfo = {
    sampleRate: await track.getSampleRate(),
    channels: await track.getNumberOfChannels(),
    codec: ((await track.getCodec()) ?? '未知').toUpperCase(),
    packetCount: 0,
    packetPayloadSha256: '',
    startPts: Math.max(edit?.start ?? 0, await track.getFirstTimestamp()),
    declaredEndPts: edit?.end ?? (await track.computeDuration()),
    endPts: null,
    samplesPerChannel: null,
    wave: new Float32Array(0),
    gaps: [],
  }
  let lastPacketStart = 0
  for await (const packet of new EncodedPacketSink(track).packets()) {
    lastPacketStart = packet.timestamp
    own.update(packet.data)
    payload.update(packet.data)
    info.packetCount++
  }
  if (info.packetCount === 0) throw new Error('音轨为空，无法读取音频包。')
  info.packetPayloadSha256 = bytesToHex(own.digest())
  if (!(await track.canDecode())) return info
  const wave: number[] = []
  let power = 0,
    pending = 0,
    frames = 0,
    decoded = 0
  let scratch = new Float32Array(0)
  for await (const sample of new AudioSampleSink(track).samples()) {
    try {
      const rate = sample.sampleRate,
        ch = sample.numberOfChannels
      // Drop priming samples and trim padding using the presentation edit.
      const lo = Math.max(0, Math.round((info.startPts - sample.timestamp) * rate))
      // AAC can carry extra duration in individual packet timestamps. In a
      // one-sample-per-packet decode the tail edit belongs to the last packet,
      // even if the continuous PCM clock ends earlier than its presentation time.
      decoded++
      const endBasis =
        info.codec === 'AAC' && decoded === info.packetCount
          ? Math.max(lastPacketStart, sample.timestamp)
          : sample.timestamp
      const hi = Math.min(sample.numberOfFrames, Math.round((info.declaredEndPts - endBasis) * rate))
      if (hi <= lo) continue
      const t = sample.timestamp + lo / rate
      if (info.endPts !== null && Math.abs(t - info.endPts) > 0.002)
        info.gaps.push({ time: t, delta: t - info.endPts })
      if (frames === 0) info.startPts = t
      frames += hi - lo
      info.endPts = t + (hi - lo) / rate
      const size = sample.numberOfFrames * ch
      if (scratch.length < size) scratch = new Float32Array(size)
      sample.copyTo(scratch, { planeIndex: 0, format: 'f32' })
      const bin = Math.max(1, Math.round(rate / 100)) * ch
      for (let i = lo * ch; i < hi * ch; i++) {
        power += scratch[i] * scratch[i]
        if (++pending >= bin) {
          wave.push(Math.sqrt(power / pending))
          power = 0
          pending = 0
        }
      }
    } finally {
      sample.close()
    }
  }
  if (pending > 0) wave.push(Math.sqrt(power / pending))
  if (!frames) throw new Error('音轨解码后没有可用采样。')
  info.samplesPerChannel = frames
  info.wave = Float32Array.from(wave)
  return info
}

async function* decode(
  files: File[],
  hashes: string[],
  s: Series,
  onPart: (index: number, duration: number) => void,
) {
  const combined = sha256.create()
  for (const [i, file] of files.entries()) {
    try {
      const media = await openMedia(file)
      try {
        const v = media.video
        const color = await v.getColorSpace()
        const part: Part = {
          name: file.name,
          bytes: file.size,
          sha256: hashes[i],
          first: s.frames.length,
          end: s.frames.length,
          start: s.seconds,
          duration: media.end - media.first,
          firstPTS: media.first,
          codec: media.codec,
          width: await v.getDisplayWidth(),
          height: await v.getDisplayHeight(),
          rotation: await v.getRotation(),
          flip: await v.getFlip(),
          videoTrackCount: media.videos,
          audioTrackCount: media.audios,
          color:
            [color.primaries, color.transfer, color.matrix].map((k) => k ?? '—').join(' / ') +
            (color.fullRange ? ' · Full' : ' · Video'),
          pixelFormat: '',
        }
        s.parts.push(part)
        onPart(i, part.duration)
        for await (const sample of new VideoSampleSink(v).samples()) {
          try {
            const pts = sample.timestamp
            if (pts + 0.000001 < (media.span?.start ?? 0) || pts >= media.end - 0.000001) continue
            if (s.frames.length === part.first) {
              part.firstPTS = pts
              part.duration = media.end - pts
              part.pixelFormat = sample.format ?? '未知'
            }
            const time = part.start + pts - part.firstPTS
            const last = s.frames.at(-1)
            if (!Number.isFinite(pts) || (last && time <= last.time))
              throw new Error('视频帧时间没有递增，无法准确定位。')
            if (last && last.part === i) last.duration = time - last.time
            s.frames.push({ time, pts, part: i, duration: sample.duration, motion: 0 })
            yield sample
          } finally {
            sample.close()
          }
        }
        part.end = s.frames.length
        if (part.end === part.first) throw new Error('没有解出有效画面。')
        const last = s.frames[part.end - 1]
        last.duration = media.end - last.pts
        s.seconds += part.duration
        if (media.audio) {
          part.audio = await audioInfo(media.audio, media.audioSpan, combined)
          s.packets += part.audio.packetCount
        }
      } finally {
        media.input.dispose()
      }
    } catch (error) {
      throw new Error('「' + file.name + '」' + (error instanceof Error ? error.message : String(error)))
    }
  }
  if (s.parts.every((p) => p.audio)) s.payload = bytesToHex(combined.digest())
}

export function canvasOf(sample: VideoSample, max: number) {
  const scale = Math.min(1, max / Math.max(sample.displayWidth, sample.displayHeight))
  const canvas = new OffscreenCanvas(
    Math.max(1, Math.round(sample.displayWidth * scale)),
    Math.max(1, Math.round(sample.displayHeight * scale)),
  )
  sample.draw(canvas.getContext('2d')!, 0, 0, canvas.width, canvas.height)
  return canvas
}

export async function scan(files: Files, progress: Progress) {
  if (typeof VideoDecoder === 'undefined' || typeof OffscreenCanvas === 'undefined') {
    throw new Error(
      '当前浏览器缺少视频解码能力。请在新版 Safari、Chrome 或 Edge 中通过 HTTPS 打开，或下载桌面版。',
    )
  }
  const all = [files.a, ...files.b]
  const total = all.reduce((n, f) => n + f.size, 0)
  const hashes: string[] = []
  let read = 0,
    last = -Infinity
  function emit(f: number, stage: string, detail: string) {
    if (performance.now() - last < 100) return
    last = performance.now()
    progress(f, stage, detail)
  }
  for (const file of all) {
    if (!file.size) throw new Error('「' + file.name + '」为空。')
    hashes.push(
      await digest(file, (bytes) => {
        read += bytes
        emit((0.12 * read) / total, '计算 SHA-256', file.name)
      }),
    )
  }
  const a: Series = { parts: [], frames: [], seconds: 0, packets: 0 }
  const b: Series = { parts: [], frames: [], seconds: 0, packets: 0 }
  const metrics: (Metric | null)[] = [],
    left: Uint8Array[] = [],
    right: Uint8Array[] = []
  const pixels = new Pixels()
  const film: Blob[] = []
  let duration = 0,
    part = 0,
    heatWidth = 0
  const x = decode([files.a], hashes, a, (_, t) => {
    duration = t
  })
  const y = decode(files.b, hashes.slice(1), b, (i) => {
    part = i
  })
  try {
    while (true) {
      const [u, v] = await Promise.all([x.next(), y.next()])
      if (u.done && v.done) break
      pixels.begin(u.value || undefined)
      const one = !u.done ? await pixels.read(u.value) : undefined
      const two = !v.done ? await pixels.read(v.value) : undefined
      if (one) {
        if (!heatWidth) heatWidth = Math.ceil(one.width / 8)
        left.push(one.signature)
      }
      if (two) right.push(two.signature)
      metrics.push(pixels.compare(one, two, true))
      const current = Math.max(a.frames.at(-1)?.time ?? 0, b.frames.at(-1)?.time ?? 0)
      if (!u.done && film.length < 16 && a.frames.at(-1)!.time >= (duration * (film.length + 0.5)) / 16) {
        film.push(await canvasOf(u.value, 184).convertToBlob({ type: 'image/jpeg', quality: 0.78 }))
      }
      if (metrics.length % 8 === 1)
        emit(
          0.12 + 0.8 * Math.min(1, current / duration),
          '逐帧核验画面与音轨',
          metrics.length.toLocaleString('zh-CN') +
            ' 帧' +
            (files.b.length > 1 ? ' · 第 ' + (part + 1) + ' / ' + files.b.length + ' 片' : ''),
        )
    }
  } finally {
    await Promise.all([x.return(), y.return()])
  }
  progress(0.95, '定位错位、停顿与音频变化', a.frames.length + b.frames.length + ' 帧')
  return review(files, a, b, metrics, left, right, pixels.heat(), heatWidth, film)
}
