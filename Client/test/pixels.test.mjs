import { deepEqual } from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { test } from 'node:test'

const { instance } = await WebAssembly.instantiate(
  await readFile(new URL('../public/pixels.wasm', import.meta.url)),
)
const { memory, __heap_base, ft_rgb420 } = instance.exports
const red = [255, 0, 0],
  green = [0, 255, 0],
  blue = [0, 0, 255],
  white = [255, 255, 255]

function check(width, height, pixels, expected) {
  const source = __heap_base.value
  const dest = source + 4 * pixels.length
  const buffer = new Uint8Array(memory.buffer)
  for (const bgr of [false, true]) {
    for (const alpha of [0, 255]) {
      pixels.forEach(([r, g, b], i) => {
        buffer.set(bgr ? [b, g, r, alpha] : [r, g, b, alpha], source + 4 * i)
      })
      buffer.fill(0xab, dest, dest + expected.length + 1)
      ft_rgb420(width, height, source, Number(bgr), dest)
      deepEqual([...buffer.subarray(dest, dest + expected.length + 1)], [...expected, 0xab])
    }
  }
}

test('RGB and BGR conversion includes the partial blocks of a 3×3 picture', () => {
  check(
    3,
    3,
    [red, red, green, red, red, green, blue, blue, white],
    [63, 63, 173, 63, 63, 173, 32, 32, 235, 102, 42, 240, 128, 240, 26, 118, 128],
  )
})

test('BT.709 black level and chroma averaging use all visible samples', () => {
  check(1, 1, [[0, 0, 0]], [16, 128, 128])
  check(2, 2, [red, green, blue, white], [63, 173, 32, 235, 128, 128])
})
