import { scan } from './media'
import { archive } from './export'
import { Pictures } from './preview'
import type { Files, Progress, Request, ResponseMessage, Result } from './model'

let result: Result, files: Files, cursor: Pictures | undefined
function send(message: ResponseMessage, transfer: Transferable[] = []) {
  self.postMessage(message, { transfer })
}
const progress: Progress = (fraction, stage, detail) => send({ type: 'progress', fraction, stage, detail })
async function run(request: Request) {
  try {
    if (request.type === 'scan') {
      files = request.files
      result = await scan(files, progress)
      send({ type: 'done', result })
    } else if (request.type === 'get') {
      const { index, delta, size, id } = request
      cursor ??= new Pictures(result, files)
      const raw = await cursor.pair(index, delta, size)
      const a = raw.a?.transferToImageBitmap() ?? null
      const b = raw.b?.transferToImageBitmap() ?? null
      send(
        { type: 'picture', id, index, delta, score: raw.score, a, b },
        [a, b].filter((v): v is ImageBitmap => !!v),
      )
    } else {
      await cursor?.close()
      cursor = undefined
      const bytes = await archive(request.result, request.files, request.marks, request.images, progress)
      send({ type: 'archive', bytes }, [bytes.buffer])
    }
  } catch (error) {
    send({
      type: 'error',
      message: error instanceof Error ? error.message : String(error),
      action: request.type,
      id: request.type === 'get' ? request.id : undefined,
    })
  }
}
// The WASM pixel scratch space and the two decoder cursors are per worker.
let jobs = Promise.resolve()
self.onmessage = ({ data }: MessageEvent<Request>) => {
  jobs = jobs.then(() => run(data))
}
