import { at, inferred, sideName, timeText } from './model'
import type { Mark, Part, Result, Series } from './model'
import { btn, el, node, icon, pressed, set, toast } from './ui'
import type { Icon } from './ui'

type Tab = 'issues' | 'cuts' | 'marks' | 'media'
export type Range = { start: number; end: number; focus: number }
const score = (n: number | null | undefined) => n?.toFixed(5) ?? '—'
export const exact = (frame: number) => ({ start: frame, end: frame + 1, focus: frame })
function source(side: string, series: Series) {
  const parent = el('source-' + side)
  const p = series.parts[0]
  const name = sideName(series)
  parent.querySelector('strong')!.textContent = name
  parent.querySelector('small')!.textContent =
    p.width + '×' + p.height + '　·　' + series.frames.length + ' 帧　·　' + series.seconds.toFixed(2) + ' s'
  parent.title = name + ' · 点击更换素材'
}
function info(rows: [string, string][]) {
  const list = node('dl', 'value')
  for (const [label, value] of rows) list.append(node('dt', '', label), node('dd', '', value))
  return list
}
function mediaInfo(s: Series, side: string) {
  const section = node('section')
  const name = node('h3')
  name.append(node('b', side.toLowerCase(), side), node('strong', 'part-name', sideName(s)))
  section.append(name)
  for (const p of s.parts) {
    const part = node('details')
    part.open = s.parts.length === 1
    const a = p.audio
    const body = info([
      ['格式', p.codec + ' · ' + p.pixelFormat],
      ['显示尺寸', p.width + ' × ' + p.height + ' · ' + p.rotation + '°' + (p.flip ? ' · 翻转' : '')],
      ['帧号', p.first + 1 + ' – ' + p.end],
      ['平均帧率', ((p.end - p.first) / p.duration).toFixed(3) + ' fps'],
      ['画面起止', timeText(p.firstPTS) + ' – ' + timeText(p.firstPTS + p.duration)],
      ['色彩', p.color],
      ['文件大小', p.bytes.toLocaleString('zh-CN') + ' B'],
      ['视频 / 音轨数', p.videoTrackCount + ' / ' + p.audioTrackCount],
      ['音轨', a ? a.codec + ' · ' + a.sampleRate + ' Hz · ' + a.channels + ' 声道' : '无'],
    ])
    part.append(node('summary', '', s.parts.length === 1 ? '视频与音轨' : p.name), body)
    if (a)
      part.append(
        info([
          ['音频包', a.packetCount.toLocaleString('zh-CN')],
          ['每声道采样', a.samplesPerChannel?.toLocaleString('zh-CN') ?? '未解码'],
          ['音频起止', timeText(a.startPts) + ' – ' + timeText(a.declaredEndPts)],
        ]),
      )
    part.append(node('small', '', '文件 SHA-256'), node('code', 'hash', p.sha256))
    if (a) part.append(node('small', '', '音频包载荷 SHA-256'), node('code', 'hash', a.packetPayloadSha256))
    section.append(part)
  }
  return section
}
const cut = (p: Part) => ({ start: p.first, end: p.end, focus: p.first })
function card(title: string, desc: string, time: number, symbol: Icon, tone: string) {
  const button = node('button', 'card')
  button.dataset.tone = tone
  const head = node('div', 'row')
  const label = node('strong', '', title)
  label.prepend(icon(symbol), ' ')
  head.append(label, node('code', '', timeText(time)))
  button.append(head, node('p', '', desc))
  return button
}

export class Inspector {
  tab: Tab = 'issues'
  private panel = el('panel')
  private r!: Result
  private marks: Mark[] = []
  private frame = 0
  private buttons: { range: Range; button: HTMLButtonElement }[] = []
  constructor(
    private go: (i: number) => void,
    private edit: (i: number) => void,
    private stop: () => void,
  ) {
    el('tabs')
      .querySelectorAll<HTMLButtonElement>('button')
      .forEach(
        (b) =>
          (b.onclick = () => {
            this.stop()
            this.render(b.dataset.tab as Tab)
          }),
      )
  }
  setResult(r: Result, marks: Mark[]) {
    this.r = r
    this.marks = marks
    source('a', r.a)
    source('b', r.b)
    set('issue-count', String(r.findings.length))
    set('cut-count', String(r.b.parts.length))
    el('tabs').querySelector<HTMLButtonElement>('[data-tab=cuts]')!.hidden = r.b.parts.length < 2
    set('mean', score(r.mean))
    set('min', score(r.worst === null ? null : r.metrics[r.worst]?.ssim))
    btn('worst').disabled = r.worst === null
    this.render(!r.findings.length && r.b.parts.length > 1 ? 'cuts' : 'issues')
  }
  ranges(): Range[] {
    if (!this.r) return []
    switch (this.tab) {
      case 'cuts':
        return this.r.b.parts.slice(1).map(cut)
      case 'marks':
        return this.marks.map((m) => exact(m.frame))
      default:
        return this.r.findings
    }
  }
  seek(i: number) {
    this.frame = i
    set('score', score(this.r.metrics[i]?.ssim))
    btn('mark').classList.toggle(
      'active',
      this.marks.some((m) => m.frame === i),
    )
    for (const { range, button } of this.buttons) {
      const active = i >= range.start && i < range.end
      button.classList.toggle('active', active)
      button.setAttribute('aria-current', String(active))
    }
  }
  navigate(direction: number) {
    const items = this.ranges()
    if (!items.length) {
      toast('当前列表没有可跳转的位置')
      return
    }
    const target =
      direction > 0
        ? (items.find((x) => x.focus > this.frame) ?? items[0])
        : ([...items].reverse().find((x) => x.focus < this.frame) ?? items.at(-1)!)
    this.go(target.focus)
    const entry = this.buttons.find((x) => x.range.focus === target.focus)
    if (entry && this.panel.scrollHeight > this.panel.clientHeight)
      entry.button.scrollIntoView({ block: 'nearest' })
  }
  private add(button: HTMLButtonElement, range: Range) {
    button.onclick = () => this.go(range.focus)
    this.buttons.push({ button, range })
    this.panel.append(button)
  }
  private overview() {
    const r = this.r
    const header = node('div', 'overview')
    const row = node('div', 'row')
    const state = node('strong', r.findings.length ? '' : 'ok')
    state.append(
      icon(r.findings.length ? 'TriangleAlert' : 'CircleCheck'),
      r.findings.length ? r.findings.length + ' 处待复核' : '核验完成',
    )
    row.append(state, node('span', '', '本机核验'))
    header.append(row, node('h2', '', r.headline), node('p', '', r.summary))
    this.panel.append(header)
    for (const f of r.findings) {
      const audio = ['audio', 'silence', 'audioShift'].includes(f.kind)
      const symbol: Icon = audio
        ? 'AudioLines'
        : f.kind === 'offset'
          ? 'ArrowLeftRight'
          : f.kind === 'freeze'
            ? 'CirclePause'
            : f.kind === 'timing'
              ? 'Timer'
              : 'ScanSearch'
      const button = card(f.title, f.detail, f.at, symbol, audio ? 'audio' : f.kind)
      const line = node('div', 'meta')
      const position = '第 ' + (f.start + 1) + (f.end > f.start + 1 ? '–' + f.end : '') + ' 帧'
      line.append(node('span', '', position), node('span', '', inferred(f.kind) ? '推断' : '实测'))
      button.append(line)
      this.add(button, f)
    }
    if (!r.findings.length) {
      this.panel.append(
        info([
          ['逐帧比较', r.compared + ' 对'],
          ['像素一致', r.identical + ' 对'],
          ['音频', r.audioResult],
          ['最大时间偏差', (r.drift * 1000).toFixed(2) + ' ms'],
        ]),
      )
    }
  }
  render(tab: Tab = this.tab) {
    if (!this.r) return
    const r = this.r
    this.tab = tab
    const panel = this.panel
    panel.replaceChildren()
    this.buttons = []
    panel.scrollTop = 0
    el('tabs')
      .querySelectorAll<HTMLButtonElement>('button')
      .forEach((b) => pressed(b, b.dataset.tab === tab))
    set('mark-count', String(this.marks.length))
    el('mark-count').hidden = !this.marks.length
    if (tab === 'issues') this.overview()
    else if (tab === 'media') {
      panel.append(
        info([
          ['比较 / 相同', r.compared + ' / ' + r.identical + ' 对'],
          ['时间最大偏差', (r.drift * 1000).toFixed(2) + ' ms'],
          ['音频包', r.audioResult],
          ['首个像素差异', r.firstChanged !== null ? '第 ' + (r.firstChanged + 1) + ' 帧' : '—'],
        ]),
        mediaInfo(r.a, 'A'),
        mediaInfo(r.b, 'B'),
      )
    } else if (tab === 'cuts') {
      const n = r.b.parts.length
      panel.append(
        node('h3', '', n + ' 个切片 · ' + (n - 1) + ' 处接缝'),
        node('p', 'description', '按文件名自然排序。点选切片跳到首帧，连看时只播放每个接缝前后。'),
      )
      for (const [i, p] of r.b.parts.entries()) {
        const button = card(
          p.name,
          '第 ' + (p.first + 1) + '–' + p.end + ' 帧 · ' + p.duration.toFixed(3) + ' s · ' + p.codec,
          p.start,
          i ? 'Scissors' : 'Film',
          'freeze',
        )
        this.add(button, cut(p))
      }
    } else {
      const add = node('button', 'flat', '标记当前帧')
      add.prepend(icon('Bookmark'))
      add.onclick = () => this.edit(this.frame)
      const head = node('div', 'row')
      head.append(node('strong', '', this.marks.length + ' 个标记'), add)
      panel.append(head, node('p', 'description', '点选跳转。再次点击时间旁的书签即可编辑或删除。'))
      for (const m of this.marks)
        this.add(
          card('第 ' + (m.frame + 1) + ' 帧', m.note || '留待复核', at(r, m.frame), 'Bookmark', 'mark'),
          exact(m.frame),
        )
    }
    const count = this.ranges().length
    el('tour-row').hidden = !count || tab === 'media'
    el('tour').querySelector('span')!.textContent =
      '连看这 ' + count + ' 处' + (tab === 'cuts' ? '接缝' : tab === 'marks' ? '标记' : '')
    this.seek(Math.min(this.frame, r.metrics.length - 1))
  }
}
