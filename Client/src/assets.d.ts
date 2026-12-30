declare module '*.wasm' {
  const bytes: Uint8Array<ArrayBuffer>
  export default bytes
}
declare module '*.html' {
  const template: string
  export default template
}
declare const VERSION: string
