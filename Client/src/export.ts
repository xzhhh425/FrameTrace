import template from '../../Resources/Report.html'
import { zipSync, strToU8 } from 'fflate'
import { sha256 } from '@noble/hashes/sha2.js'
import { bytesToHex } from '@noble/hashes/utils.js'
import { limits, method, summary, title } from './summary'
import type { Files, Mark, Progress, Result, Series } from './model'
import { at, inferred, same, sideName, timeText } from './model'
import { Pictures } from './preview'
import { heatmap } from './pixels'

function side(s: Series) {
  return {
    name: sideName(s),
    frameCount: s.frames.length,
    seconds: s.seconds,
    audioPacketCount: s.payload ? s.packets : undefined,
    audioPacketPayloadSha256: s.payload,
    files: s.parts.map((p) => {
      const { wave, ...audio } = p.audio ?? { wave: null }
      return {
        name: p.name,
        bytes: p.bytes,
        sha256: p.sha256,
        codec: p.codec,
        width: p.width,
        height: p.height,
        color: p.color,
        pixelFormat: p.pixelFormat,
        videoTrackCount: p.videoTrackCount,
        audioTrackCount: p.audioTrackCount,
        videoStartPts: p.firstPTS,
        firstFrame: p.first + 1,
        lastFrame: p.end,
        timelineStart: p.start,
        duration: p.duration,
        averageFps: (p.end - p.first) / p.duration,
        rotation: p.rotation,
        flip: p.flip,
        audio: p.audio ? audio : undefined,
      }
    }),
  }
}

function manifest(r: Result, marks: Mark[]) {
  return {
    schema: 1,
    version: VERSION,
    app: '帧探',
    example: r.example,
    created: r.created,
    system: 'WebCodecs · WebAssembly',
    title: title(r),
    headline: r.headline,
    summary: r.summary,
    method,
    limits,
    A: side(r.a),
    B: side(r.b),
    decodedPairs: Math.min(r.a.frames.length, r.b.frames.length),
    pixelPairs: r.compared,
    identicalPairs: r.identical,
    maxPtsDeltaSeconds: r.drift,
    audioResult: r.audioResult,
    ssimYMean: r.mean ?? undefined,
    ssimYMin: r.worst === null ? undefined : r.metrics[r.worst]!.ssim,
    ssimYMinFrame: r.worst === null ? undefined : r.worst + 1,
    firstPixelDifference: r.firstChanged === null ? undefined : r.firstChanged + 1,
    findings: r.findings.map((f) => ({
      kind: f.kind,
      inferred: inferred(f.kind),
      title: f.title,
      detail: f.detail,
      firstFrame: f.start + 1,
      lastFrame: f.end,
      focusFrame: f.focus + 1,
      time: f.at,
      offsetFrames: f.offset,
    })),
    marks: marks.map((m) => ({ frame: m.frame + 1, time: at(r, m.frame), note: m.note })),
  }
}

function csv(r: Result) {
  const rows = [
    'frame,a_time_s,b_time_s,a_pts_s,b_local_pts_s,b_part,b_local_frame,ssim_y,psnr_y_db,mae_y,mae_uv,equal_yuv,b_matches_a_offset,motion_a,motion_b',
  ]
  for (let i = 0; i < r.metrics.length; i++) {
    const a = r.a.frames[i],
      b = r.b.frames[i],
      m = r.metrics[i]
    const psnr = m ? (m.mse === 0 ? 'inf' : 10 * Math.log10((255 * 255) / m.mse)) : ''
    rows.push(
      [
        i + 1,
        a?.time,
        b?.time,
        a?.pts,
        b?.pts,
        b ? b.part + 1 : '',
        b ? i - r.b.parts[b.part].first + 1 : '',
        m?.ssim,
        psnr,
        m?.mae,
        m?.chroma,
        m ? Number(same(m)) : '',
        r.offsets[i],
        a?.motion,
        b?.motion,
      ].join(','),
    )
  }
  return strToU8(rows.join('\n') + '\n')
}

async function jpeg(canvas: OffscreenCanvas) {
  const blob = await canvas.convertToBlob({ type: 'image/jpeg', quality: 0.9 })
  const bytes = new Uint8Array(await blob.arrayBuffer())
  let data = ''
  for (let i = 0; i < bytes.length; i += 16384) data += String.fromCharCode(...bytes.subarray(i, i + 16384))
  return btoa(data)
}

export async function archive(r: Result, files: Files, marks: Mark[], images: boolean, progress: Progress) {
  progress(0.05, '导出核验报告', '整理逐帧数据')
  const data = manifest(r, marks)
  const entries: Record<string, Uint8Array> = {
    'frames.csv': csv(r),
    'manifest.json': strToU8(JSON.stringify(data, null, 2)),
    '结论.md': strToU8(summary(r, marks, true)),
  }
  const previews: Record<string, Record<string, string>> = {}
  let heat: string | undefined
  if (images) {
    const p = r.a.parts[0]
    const map = heatmap(r.heat, r.heatWidth, p.rotation, p.flip)
    if (map) heat = await jpeg(map)
    const indices = new Set([r.findings[0]?.focus ?? r.worst ?? 0])
    for (const m of marks) indices.add(m.frame)
    for (const f of r.findings) indices.add(f.focus)
    indices.add(r.worst ?? 0)
    indices.add(0)
    const chosen = [...indices].slice(0, 24).sort((a, b) => a - b)
    const pictures = new Pictures(r, files)
    try {
      for (const [j, i] of chosen.entries()) {
        progress(0.18 + (0.66 * j) / chosen.length, '保存可拖动的画面对照', j + 1 + ' / ' + chosen.length)
        const item: Record<string, string> = { time: timeText(at(r, i)) }
        const raw = await pictures.pair(i, 0, 1120)
        if (raw.a) item.A = await jpeg(raw.a)
        if (raw.b) item.B = await jpeg(raw.b)
        if (r.offsets[i]) {
          const aligned = await pictures.pair(i, r.offsets[i], 1120)
          if (aligned.a) {
            item.alignedA = await jpeg(aligned.a)
            item.offset = String(r.offsets[i])
            if (raw.score !== null && aligned.score !== null)
              item.alignment = '亮度 SSIM   ' + raw.score.toFixed(5) + ' → ' + aligned.score.toFixed(5)
          }
        }
        previews[i + 1] = item
      }
    } finally {
      await pictures.close()
    }
  }
  // A note or filename must never terminate the JSON element. A function
  // replacement also prevents JS replacement patterns inside user text.
  const json = JSON.stringify({ ...data, previews, images, heat }).replaceAll('<', '\\u003c')
  entries['报告.html'] = strToU8(template.replace('__REPORT_DATA__', () => json))
  progress(0.9, '核对导出文件', '生成 SHA256SUMS')
  entries.SHA256SUMS = strToU8(
    Object.entries(entries)
      .map(([name, bytes]) => bytesToHex(sha256(bytes)) + '  ' + name + '\n')
      .join(''),
  )
  return zipSync(entries, { level: 4 })
}
