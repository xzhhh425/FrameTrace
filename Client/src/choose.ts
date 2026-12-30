import { btn, el, field, modal, node, set, show } from './ui'
import type { Files } from './model'
import { isMovie, sorted } from './model'

type Item = { path: string; file: File }
type Choice = { a: File; b: File[]; label: string }

export function folders(items: Item[]) {
  const byFolder = new Map<string, File[]>()
  for (const { path, file } of items) {
    if (!isMovie(file.name) || path.split('/').some((p) => p.startsWith('.'))) continue
    const parts = path.split('/')
    const parent = parts.slice(1, -1).join('/')
    if (!byFolder.has(parent)) byFolder.set(parent, [])
    byFolder.get(parent)!.push(file)
  }
  const choices: Choice[] = []
  for (const [parent, files] of byFolder) {
    const a = files.find((f) => f.name === 'merged.mp4')
    if (!a) continue
    const candidates = [parent ? parent + '/segments' : 'segments']
    if (parent === 'merged' || parent.startsWith('merged/')) candidates.push('segments' + parent.slice(6))
    for (const dir of candidates) {
      const b = byFolder.get(dir)
      if (b?.length) choices.push({ a, b: sorted(b), label: dir })
    }
  }
  return { choices, root: sorted(byFolder.get('') ?? []) }
}

// Dragged folders arrive in batches of entries, unlike a directory picker.
async function dropped(entry: FileSystemEntry, depth = 0): Promise<Item[]> {
  if (entry.name.startsWith('.')) return []
  if (entry.isFile) {
    if (!isMovie(entry.name)) return []
    const file = await new Promise<File>((ok, fail) => (entry as FileSystemFileEntry).file(ok, fail))
    return [{ file, path: entry.fullPath.slice(1) }]
  }
  if (depth > 2 || (depth === 1 && !['segments', 'merged'].includes(entry.name))) return []
  const reader = (entry as FileSystemDirectoryEntry).createReader()
  const items: Item[] = []
  while (true) {
    const batch = await new Promise<FileSystemEntry[]>((ok, fail) => reader.readEntries(ok, fail))
    if (!batch.length) return items
    for (const child of batch) items.push(...(await dropped(child, depth + 1)))
  }
}

export function chooser(start: (files: Files) => void, demo: () => void, pause: () => void) {
  let a: File | undefined,
    b: File[] = []
  function clear() {
    el('choices').replaceChildren()
    el('choices').hidden = el('file-error').hidden = true
  }
  function error(s: string) {
    set('file-error', s)
    el('file-error').hidden = false
  }
  function render() {
    clear()
    el('pick-a').querySelector('strong')!.textContent = a?.name ?? '选择基准片'
    el('pick-b').querySelector('strong')!.textContent =
      b.length > 1 ? b.length + ' 个切片' : (b[0]?.name ?? '选择对照片')
    el('pick-a').querySelector('small')!.textContent = a ? '点击更换基准片' : '一份原片或合并成片'
    el('pick-b').querySelector('small')!.textContent =
      b.length > 1 ? b[0].name + ' → ' + b.at(-1)!.name : b.length ? '点击更换对照片' : '一份交付片，或多选切片'
    btn('swap').disabled = !a || b.length !== 1
    el('ordered').hidden = b.length < 2
    el('ordered')
      .querySelector('ol')!
      .replaceChildren(...b.map((f) => node('li', '', f.name)))
    btn('start').disabled = !a || !b.length
  }
  function open(current?: Files) {
    pause()
    a = current?.a
    b = current?.b ?? []
    render()
    show('choose')
  }
  function select(files: File[], side: string) {
    if (!files.length) return
    clear()
    if (files.some((f) => !isMovie(f.name))) {
      error('请选择 MP4、M4V 或 MOV 视频。')
      return
    }
    if (side === 'a' && files.length !== 1) {
      error('基准片只能选择一个视频。')
      return
    }
    if (side === 'a') a = files[0]
    else if (side === 'both') {
      a = files[0]
      b = sorted(files.slice(1))
    } else b = sorted(files)
    render()
  }
  function directory(items: Item[]) {
    clear()
    const { choices, root } = folders(items)
    const apply = (c: Choice) => {
      a = c.a
      b = c.b
      render()
    }
    if (choices.length === 1) apply(choices[0])
    else if (choices.length > 1) {
      a = undefined
      b = []
      render()
      const target = el('choices')
      target.hidden = false
      target.append(node('p', '', '找到多组交付，请选择同一次生成的成片和切片。'))
      for (const c of choices) {
        const button = node('button', '', c.label + ' · ' + c.b.length + ' 片')
        button.onclick = () => apply(c)
        target.append(button)
      }
    } else if (root.length) select(root, 'b')
    else error('没有找到同一次生成的成片和切片。也可以直接选择放置视频的那一层目录。')
  }
  for (const side of ['a', 'b']) {
    const input = field('input-' + side)
    btn('pick-' + side).onclick = () => input.click()
    input.onchange = () => {
      select(Array.from(input.files ?? []), side)
      input.value = ''
    }
    el('drop-' + side).ondragover = () => el('drop-' + side).classList.add('hover')
    el('drop-' + side).ondragleave = () => el('drop-' + side).classList.remove('hover')
  }
  const dir = field('directory')
  btn('folder').hidden = !('webkitdirectory' in dir)
  btn('folder').onclick = () => dir.click()
  dir.onchange = () => {
    if (dir.files?.length)
      directory(Array.from(dir.files).map((file) => ({ file, path: file.webkitRelativePath })))
    dir.value = ''
  }
  window.ondragover = (e) => {
    if (e.dataTransfer?.types.includes('Files')) e.preventDefault()
  }
  window.ondrop = async (e) => {
    e.preventDefault()
    document.querySelectorAll('.pick.hover').forEach((p) => p.classList.remove('hover'))
    if (!e.dataTransfer || document.querySelector('dialog[open]:not(#choose)')) return
    if (!modal('choose').open) open()
    const entry = e.dataTransfer.items[0]?.webkitGetAsEntry?.()
    if (entry?.isDirectory) {
      try {
        directory(await dropped(entry))
      } catch (err) {
        error('无法读取目录。' + (err instanceof Error ? err.message : String(err)))
      }
    } else {
      const files = Array.from(e.dataTransfer.files)
      const side = (e.target as Element).closest('.pick')?.id
      select(files, side === 'drop-a' ? 'a' : side === 'drop-b' || a ? 'b' : files.length > 1 ? 'both' : 'a')
    }
  }
  btn('swap').onclick = () => {
    if (a && b.length === 1) {
      ;[a, b[0]] = [b[0], a]
      render()
    }
  }
  btn('start').onclick = () => {
    if (!a || !b.length) return
    modal('choose').close()
    start({ a, b, example: false })
  }
  btn('demo').onclick = () => {
    modal('choose').close()
    demo()
  }
  return open
}
