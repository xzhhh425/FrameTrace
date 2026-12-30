import type { Frame } from './model'

const radius = 12,
  states = radius * 2 + 1
function distance(a: Uint8Array, b: Uint8Array) {
  let sum = 0
  for (let j = 0; j < 384; j++) sum += Math.abs(a[j] - b[j])
  return sum / 384
}
function motion(frames: Frame[], signatures: Uint8Array[]) {
  for (let i = 1; i < frames.length; i++) frames[i].motion = distance(signatures[i - 1], signatures[i])
}

export function align(a: Frame[], b: Frame[], x: Uint8Array[], y: Uint8Array[]) {
  motion(a, x)
  motion(b, y)
  const n = Math.min(x.length, y.length)
  const holds: [number, number][] = []
  let i = 1
  while (i < n) {
    if (b[i].motion >= 0.14) {
      i++
      continue
    }
    const start = i
    let sum = 0,
      changed = 0
    while (i < n && b[i].motion < 0.14) {
      sum += a[i].motion
      if (a[i].motion > 0.24) changed++
      i++
    }
    if (i - start >= 3 && sum >= 0.3 * (i - start) && changed * 2 >= i - start) holds.push([start - 1, i])
  }

  // Same path cost and independent support checks as the native version.
  // Low-information scenes should prefer zero over an arbitrary shift.
  const parent = new Uint8Array(n * states)
  let previous = new Float64Array(states).fill(1.8)
  previous[radius] = 0
  let next = new Float64Array(states),
    best = radius
  for (i = 0; i < n; i++) {
    const raw = distance(x[i], y[i])
    const change = previous[best] + 1.8
    let newBest = radius,
      min = Infinity
    for (let s = 0; s < states; s++) {
      const delta = s - radius,
        j = i + delta
      let cost = 0
      if (delta !== 0) {
        if (j < 0 || j >= x.length) cost = 1000
        else if (raw < 0.14) cost = 0.35
        else {
          const gain = (raw - distance(x[j], y[i])) / (raw + 0.15)
          cost = 0.23 + 0.002 * Math.abs(delta) - Math.max(-1, gain)
        }
      }
      parent[i * states + s] = previous[s] <= change ? s : best
      next[s] = Math.min(previous[s], change) + cost
      if (next[s] < min) {
        newBest = s
        min = next[s]
      }
    }
    best = newBest
    const swap = previous
    previous = next
    next = swap
  }
  const offsets = new Int8Array(Math.max(x.length, y.length))
  for (i = n - 1; i >= 0; i--) {
    offsets[i] = best - radius
    best = parent[i * states + best]
  }
  for (const [start, end] of holds) offsets.fill(0, start + 1, end - 1)
  const shifts: { start: number; end: number; delta: number; gain: number }[] = []
  i = 0
  while (i < n) {
    const delta = offsets[i],
      start = i++
    while (i < n && offsets[i] === delta) i++
    if (!delta) continue
    let raw = 0,
      aligned = 0,
      votes = 0
    for (let k = start; k < i; k++) {
      const same = distance(x[k], y[k])
      const moved = distance(x[k + delta], y[k])
      if (moved < same * 0.62 && same - moved > 0.1) votes++
      raw += same
      aligned += moved
    }
    if (votes >= 4 && votes >= (i - start) * 0.6 && raw > 0 && aligned < 0.58 * raw) {
      shifts.push({ start, end: i, delta, gain: 1 - aligned / raw })
    } else offsets.fill(0, start, i)
  }
  return { offsets, shifts, holds }
}

// Compare non-periodic changes in log loudness. A correlation peak alone is
// insufficient: require evidence against zero lag and competing distant peaks.
export function estimateLag(x: Float32Array, y: Float32Array, base: number, lo: number, hi: number) {
  const n = hi - lo
  if (n < 120) return null
  let sy = 0,
    yy = 0
  for (let i = lo; i < hi; i++) {
    sy += y[i]
    yy += y[i] * y[i]
  }
  const variance = yy - (sy * sy) / n
  if (variance <= 2 * n) return null
  const correlations: number[] = []
  let best = 0,
    lag = 0
  for (let delta = -50; delta <= 50; delta++) {
    let sx = 0,
      xx = 0,
      xy = 0
    for (let i = lo; i < hi; i++) {
      const v = x[i + base + delta]
      sx += v
      xx += v * v
      xy += v * y[i]
    }
    const v = xx - (sx * sx) / n
    const score = v > 2 * n ? (xy - (sx * sy) / n) / Math.sqrt(v * variance) : 0
    correlations.push(score)
    if (score > best) {
      best = score
      lag = delta
    }
  }
  if (Math.abs(lag) < 5 || best < 0.82 || best - correlations[50] < 0.16) return null
  if (correlations.some((v, i) => Math.abs(i - 50 - lag) >= 7 && best - v < 0.045)) return null
  return { lag, best }
}
