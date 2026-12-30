import {
  createElement,
  ArrowLeftRight,
  ArrowDownUp,
  ArrowUpRight,
  AudioLines,
  Bookmark,
  ChartNoAxesColumnIncreasing,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  ChevronsLeftRight,
  Clapperboard,
  Columns2,
  Contrast,
  Copy,
  Download,
  Files,
  FileVideo,
  Film,
  FolderOpen,
  Keyboard,
  Layers,
  ListVideo,
  Maximize,
  Minimize,
  Package as Box,
  PanelLeft,
  Pause,
  Play,
  Plus,
  Repeat2,
  ScanLine,
  Share,
  SkipBack,
  SkipForward,
  TriangleAlert,
  Volume2,
  VolumeX,
  X,
  ZoomIn,
  ZoomOut,
  ShieldCheck,
  ScanSearch,
  Scissors,
  Timer,
  CirclePause,
  CircleCheck,
} from 'lucide'

const icons = {
  ArrowLeftRight,
  ArrowDownUp,
  ArrowUpRight,
  AudioLines,
  Bookmark,
  ChartNoAxesColumnIncreasing,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  ChevronsLeftRight,
  Clapperboard,
  Columns2,
  Contrast,
  Copy,
  Download,
  Files,
  FileVideo,
  Film,
  FolderOpen,
  Keyboard,
  Layers,
  ListVideo,
  Maximize,
  Minimize,
  Package: Box,
  PanelLeft,
  Pause,
  Play,
  Plus,
  Repeat2,
  ScanLine,
  Share,
  SkipBack,
  SkipForward,
  TriangleAlert,
  Volume2,
  VolumeX,
  X,
  ZoomIn,
  ZoomOut,
  ShieldCheck,
  ScanSearch,
  Scissors,
  Timer,
  CirclePause,
  CircleCheck,
}
export type Icon = keyof typeof icons
export function icon(name: Icon) {
  return createElement(icons[name], { 'aria-hidden': 'true' })
}
export const el = <T extends HTMLElement = HTMLElement>(id: string) => document.getElementById(id) as T
export const btn = (id: string) => el<HTMLButtonElement>(id)
export const field = (id: string) => el<HTMLInputElement>(id)
export const modal = (id: string) => el<HTMLDialogElement>(id)
export const set = (id: string, value: string) => {
  el(id).textContent = value
}
export function node<K extends keyof HTMLElementTagNameMap>(tag: K, name = '', text?: string) {
  const result = document.createElement(tag)
  if (name) result.className = name
  if (text !== undefined) result.textContent = text
  return result
}
export function show(id: string) {
  const d = modal(id)
  if (!d.open) d.showModal()
}
export function replaceIcon(id: string, name: Icon) {
  el(id).querySelector('svg')?.replaceWith(icon(name))
}
export function pressed(button: Element, state: boolean) {
  button.setAttribute('aria-pressed', String(state))
}

let toastTimer = 0
export function toast(value: string) {
  clearTimeout(toastTimer)
  set('toast', value)
  el('toast').hidden = false
  toastTimer = window.setTimeout(() => {
    el('toast').hidden = true
  }, 2600)
}
export function message(title: string, body: string, copy?: string) {
  set('message-title', title)
  set('message-body', body)
  const area = el<HTMLTextAreaElement>('clipboard')
  area.hidden = !copy
  area.value = copy ?? ''
  show('message')
  if (copy) area.select()
}
export function initUI() {
  document.querySelectorAll<HTMLElement>('[data-icon]').forEach((i) => i.replaceWith(icon(i.dataset.icon as Icon)))
  document
    .querySelectorAll<HTMLElement>('[data-close]')
    .forEach((b) => (b.onclick = () => b.closest('dialog')?.close()))
  document.querySelectorAll<HTMLButtonElement>('button[title]').forEach((b) => {
    if (!b.textContent?.trim()) b.setAttribute('aria-label', b.title)
  })
  document.querySelectorAll('dialog:not(#progress)').forEach((d) =>
    d.addEventListener('click', (e) => {
      if (e.target !== d) return
      const { left, top, right, bottom } = d.getBoundingClientRect()
      const pointer = e as MouseEvent
      if (pointer.clientX < left || pointer.clientX > right || pointer.clientY < top || pointer.clientY > bottom)
        (d as HTMLDialogElement).close()
    }),
  )
}
