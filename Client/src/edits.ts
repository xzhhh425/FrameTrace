// Read only the movie clock and track edit boundaries. Blob.slice skips mdat
// even for multi-gigabyte inputs. Media packets stay with the demuxer.
interface Box {
  type: string
  from: number
  end: number
}
export type Edit = { enabled: boolean; start: number; end?: number; complex: boolean }

async function read(file: Blob, offset: number, size: number) {
  return new DataView(await file.slice(offset, offset + size).arrayBuffer())
}

async function boxes(file: Blob, start: number, end: number) {
  const list: Box[] = []
  let p = start
  while (p + 8 <= end) {
    const head = await read(file, p, 16)
    let length = head.getUint32(0),
      header = 8
    const type = String.fromCharCode(...new Uint8Array(head.buffer, 4, 4))
    if (length === 0) length = end - p
    else if (length === 1) {
      length = Number(head.getBigUint64(8))
      header = 16
    }
    if (length < header || length > end - p) throw new Error('MP4 结构不完整，文件可能被截断。')
    list.push({ type, from: p + header, end: p + length })
    p += length
  }
  return list
}

async function numberField(file: File, box: Box) {
  const d = await read(file, box.from, Math.min(24, box.end - box.from))
  return { value: d.getUint32(d.getUint8(0) === 1 ? 20 : 12), enabled: !!(d.getUint8(3) & 1) }
}

export async function readEdits(file: File) {
  const tracks = new Map<number, Edit>()
  const movie = (await boxes(file, 0, file.size)).find((b) => b.type === 'moov')
  if (!movie) throw new Error('未找到视频索引。请检查文件是否已经写完。')
  const metadata = await boxes(file, movie.from, movie.end)
  const header = metadata.find((b) => b.type === 'mvhd')
  if (!header) throw new Error('文件缺少影片时间信息。')
  const clock = (await numberField(file, header)).value
  if (!clock) throw new Error('无效的影片时间单位。')
  for (const track of metadata.filter((b) => b.type === 'trak')) {
    const children = await boxes(file, track.from, track.end)
    const tkhd = children.find((b) => b.type === 'tkhd')
    if (!tkhd) continue
    const { value: id, enabled } = await numberField(file, tkhd)
    const edit: Edit = { enabled, start: 0, complex: false }
    tracks.set(id, edit)
    const edts = children.find((b) => b.type === 'edts')
    if (!edts) continue
    const elst = (await boxes(file, edts.from, edts.end)).find((b) => b.type === 'elst')
    if (!elst) continue
    const d = await read(file, elst.from, Math.min(48, elst.end - elst.from))
    const wide = d.getUint8(0) === 1,
      count = d.getUint32(4)
    // Accept a leading empty edit followed by a single normal playback span.
    // Multiple cuts within a track require a true composition timeline.
    if (count > 2) {
      edit.complex = true
      continue
    }
    for (let i = 0; i < count; ++i) {
      const p = 8 + i * (wide ? 20 : 12)
      const duration = (wide ? Number(d.getBigUint64(p)) : d.getUint32(p)) / clock
      const empty = wide ? d.getBigInt64(p + 8) === -1n : d.getInt32(p + 4) === -1
      if (edit.end !== undefined || d.getInt32(p + (wide ? 16 : 8)) !== 65536) edit.complex = true
      if (empty) edit.start += duration
      else if (duration > 0) edit.end = edit.start + duration
    }
  }
  return tracks
}
