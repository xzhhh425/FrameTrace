import Foundation

enum CommandLineTool {
    static let help = """
        帧探 FrameTrace \(Product.version) · 本地视频交付核验

        frametrace [选项] 基准片.mp4 对照片.mp4
        frametrace [选项] 成片.mp4 切片目录
        frametrace [选项] 含 merged 和 segments 的单一交付目录
        frametrace --demo [选项]

          --out 新目录          保存独立 HTML、逐帧 CSV、JSON、Markdown 和 SHA256SUMS
          --no-images          HTML 不嵌入画面，保留文件名与指标
          --json               标准输出只写 JSON
          --fail-on-findings   有待复核项时返回 2
          -h, --help           显示帮助

        默认只读取本地文件，不写磁盘。运行或参数错误返回 1。
        """

    static func run(_ args: [String]) async -> Int32 {
        do {
            if args.isEmpty || args.contains("--help") || args.contains("-h") {
                print(help)
                return 0
            }
            var names = [String]()
            var out: URL?
            var demo = false
            var json = false
            var fail = false
            var images = true
            var positional = false
            var it = args.makeIterator()
            func file(_ path: String) -> URL { URL(fileURLWithPath: NSString(string: path).expandingTildeInPath) }
            while let arg = it.next() {
                if positional {
                    names.append(arg)
                    continue
                }
                switch arg {
                case "--": positional = true
                case "--out":
                    guard let path = it.next(), !path.isEmpty, !path.hasPrefix("--") else {
                        throw ReviewError("--out 需要提供新目录。")
                    }
                    out = file(path)
                case "--json": json = true
                case "--demo": demo = true
                case "--no-images": images = false
                case "--fail-on-findings": fail = true
                default:
                    if arg.hasPrefix("-") { throw ReviewError("不支持的参数 \(arg)。请查看 --help。") }
                    names.append(arg)
                }
            }
            let pair: InputPair
            if demo && names.isEmpty {
                pair = try InputPair(Product.example.0, Product.example.1, example: true)
            } else if !demo && names.count == 2 {
                pair = try InputPair(file(names[0]), file(names[1]))
            } else if !demo && names.count == 1, let (a, b) = InputPair.discover(file(names[0])) {
                pair = try InputPair(a, b)
            } else {
                throw ReviewError("请给出基准片和对照片，或明确到同一次交付的目录。\n" + help)
            }
            let review = try await Review(Scan.run(pair))
            if let out { try review.write(to: out, images: images) }
            if json {
                FileHandle.standardOutput.write(try review.json(marks: []))
                print()
            } else {
                print(review.conclusion(marks: []))
                if let out { print("\n报告已保存到 \(out.path)") }
            }
            return fail && !review.findings.isEmpty ? 2 : 0
        } catch {
            FileHandle.standardError.write(Data("帧探 · \(error.localizedDescription)\n".utf8))
            return 1
        }
    }
}
