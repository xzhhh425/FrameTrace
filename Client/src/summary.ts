import type { Mark, Result, Series } from './model'
import { at, sideName, timeText } from './model'

export const method =
  '按显示顺序从第 1 帧比较，PTS 以各自首帧为零点。切片按文件名自然排序并按实际视频时长衔接。取首条启用的视频轨和音轨，没有启用轨时取首轨。按解码方向比较同尺寸的 4:2:0 像素，10 位值降为 8 位。设备输出 RGB 时，按 BT.709 视频范围转为 8 位 4:2:0，忽略透明度，数值可能与直接解码略有差异。亮度 SSIM 按 8×8 块加权，PSNR 以 255 为峰值。用 24×16 亮度缩略图搜索前后 12 帧的偏移。音频包摘要按载荷顺序拼接计算，时间另查。按 10 ms 能量包络在前后 500 ms 内估计音频错位。'
export const limits =
  '仅检查所选本地文件。像素相同不表示封装、原始位深、色彩与音频都相同。错位提示不能单独证明丢帧，近静止、调色、持续静音和周期性声音需人工复核。'
const line = (s: string) => s.replace(/[\p{Cc}\p{Cf}]/gu, ' ').replace(/[\\<>`\[\]]/g, '\\$&')
export const title = (r: Result) => r.title + (r.example ? ' · 内置示例' : '')

export function summary(r: Result, marks: Mark[], full = false) {
  const side = (s: Series) => line(sideName(s)) + ' · ' + s.frames.length + ' 帧 · ' + timeText(s.seconds)
  const rows = [
    '# ' + line(title(r)) + '｜' + line(r.headline),
    '',
    'A  ' + side(r.a),
    'B  ' + side(r.b),
    '',
    '比较 ' +
      r.compared +
      ' 对画面，' +
      r.identical +
      ' 对解码像素相同。' +
      (r.mean !== null && r.worst !== null
        ? '亮度 SSIM 均值 ' +
          r.mean.toFixed(6) +
          '，最低 ' +
          r.metrics[r.worst]!.ssim.toFixed(6) +
          '（第 ' +
          (r.worst + 1) +
          ' 帧）。'
        : '未计算像素相似度。'),
    '音频 · ' + r.audioResult + '。同序画面时间最大偏差 ' + (r.drift * 1000).toFixed(2) + ' ms。',
  ]
  if (r.findings.length) {
    rows.push('', '## 需要复核的 ' + r.findings.length + ' 处')
    for (const f of r.findings.slice(0, full ? undefined : 8))
      rows.push(
        '- ' + timeText(f.at) + ' · 第 ' + (f.focus + 1) + ' 帧 · ' + line(f.title) + '。' + line(f.detail),
      )
    if (!full && r.findings.length > 8) rows.push('另有 ' + (r.findings.length - 8) + ' 处，详见完整报告。')
  }
  if (marks.length) {
    rows.push('', '## 人工标记')
    for (const m of marks)
      rows.push('- ' + timeText(at(r, m.frame)) + ' · 第 ' + (m.frame + 1) + ' 帧 · ' + line(m.note))
  }
  rows.push('', 'A 文件 SHA-256  ' + r.a.parts[0].sha256)
  if (r.b.parts.length === 1) rows.push('B 文件 SHA-256  ' + r.b.parts[0].sha256)
  if (full) rows.push('', '## 检查方式', method, '', '完整清单与摘要见 manifest.json，逐帧明细见 frames.csv。')
  return [...rows, '', limits].join('\n')
}
