import WebKit

@MainActor
final class ReportTest: NSObject, WKNavigationDelegate {
    let browser: WKWebView
    let window: NSWindow

    override init() {
        let frame = CGRect(x: 0, y: 0, width: 1320, height: 975)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        browser = WKWebView(frame: frame, configuration: config)
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        browser.navigationDelegate = self
        window.contentView = browser
        window.orderBack(nil)
    }

    func run() async throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let url = folder.appendingPathComponent("报告.html")
        let expectImage = !CommandLine.arguments.contains("--no-images")
        let deadline = Date().addingTimeInterval(18)
        browser.loadFileURL(url, allowingReadAccessTo: url)
        let ready = "document.querySelectorAll('#findings button').length === 3"
        while true {
            if try await browser.evaluateJavaScript(ready) as? Bool == true { break }
            if Date() >= deadline { throw ReviewError("报告没有完成渲染") }
            try await Task.sleep(for: .milliseconds(120))
        }
        if expectImage {
            _ = try await browser.callAsyncJavaScript(
                "await Promise.all(Array.from(document.images).map(im=>im.decode())); return true;", arguments: [:],
                in: nil, contentWorld: .page)
            try await Task.sleep(for: .milliseconds(400))
        }
        let loaded =
            try await browser.evaluateJavaScript(
                """
                document.getElementById('a').naturalWidth > 0 &&
                document.getElementById('b').naturalWidth > 0
                """) as? Bool
        guard loaded == expectImage else { throw ReviewError("离线图像渲染错误") }
        let canAlign = try await browser.evaluateJavaScript("!document.getElementById('align').hidden") as? Bool
        guard canAlign == expectImage else { throw ReviewError("试对齐按钮状态错误") }
        if expectImage {
            let test =
                try await browser.callAsyncJavaScript(
                    """
                    const align = document.getElementById('align');
                    const a = document.getElementById('a'), b = document.getElementById('b');
                    const originalA = a.src, originalB = b.src;
                    align.click();
                    await a.decode();
                    const valid = a.src !== originalA && b.src === originalB
                        && document.getElementById('position').textContent === 'A #143 / B #137'
                        && document.getElementById('instruction').textContent.includes('→ 0.99');
                    align.click();
                    await a.decode();
                    return valid && a.src === originalA && b.src === originalB;
                    """, arguments: [:], in: nil, contentWorld: .page) as? Bool
            guard test == true else { throw ReviewError("报告不能试对齐并恢复") }
            let heat =
                try await browser.evaluateJavaScript(
                    """
                    (()=>{document.querySelector('#tabs button:last-child').click();
                        const map=document.getElementById('map');
                        const visible=getComputedStyle(map).display!=='none' && map.naturalWidth>0;
                        document.querySelector('#findings button').click();return visible;
                    })()
                    """) as? Bool
            guard heat == true else { throw ReviewError("累积差异图无法切换") }
            try await Task.sleep(for: .milliseconds(200))
            let image = try await browser.takeSnapshot(configuration: nil)
            let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
            let data = rep.representation(using: .png, properties: [:])!
            try data.write(to: URL(fileURLWithPath: ".build/report-test.png"))
            let sample = rep.colorAt(x: rep.pixelsWide * 4 / 10, y: rep.pixelsHigh * 45 / 100)?.usingColorSpace(.sRGB)
            guard (sample?.redComponent ?? 0) > 0.32 else { throw ReviewError("画面对比区没有显示图片") }
        }
        let clicked =
            try await browser.evaluateJavaScript(
                """
                (function () {
                    const slider = document.getElementById('slider');
                    slider.value = 21;
                    slider.dispatchEvent(new Event('input'));
                    const line = document.getElementById('stage').style.getPropertyValue('--pos');
                    document.querySelectorAll('#findings button')[1].click();
                    return document.getElementById('position').textContent.includes('#208')
                        && line === '21%' && document.querySelectorAll('#files tr').length === 2
                        && document.getElementById('headline').textContent.includes('6 帧');
                })()
                """) as? Bool
        guard clicked == true else { throw ReviewError("报告交互失败") }
        print("PASS  offline report · images=\(expectImage) · slider, event focus and media table")
    }
}

@main enum ReportTests {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let tester = ReportTest()
        Task {
            do {
                try await tester.run()
                exit(0)
            } catch {
                print("FAIL  \(error.localizedDescription)")
                exit(1)
            }
        }
        app.run()
    }
}
