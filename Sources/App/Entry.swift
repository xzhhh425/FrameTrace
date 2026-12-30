import AppKit
import SwiftUI

@main struct Entry {
    @MainActor
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "--cli" {
            Task.detached { exit(await CommandLineTool.run(Array(args.dropFirst()))) }
            dispatchMain()
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        #if UITEST
            app.setActivationPolicy(.accessory)
        #else
            app.setActivationPolicy(.regular)
        #endif
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var monitor: Any?
    private var pending = [URL]()
    #if UITEST
        private let lab = Laboratory(remember: false)
    #else
        private let lab = Laboratory()
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let size = CGSize(
            width: max(1090, min(1390, screen.width - 40)), height: max(735, min(892, screen.height - 54)))
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "帧探"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unified
        let toolbar = NSToolbar(identifier: "FrameTrace.Toolbar")
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 1)
        window.minSize = NSSize(width: 1090, height: 735)
        window.delegate = self
        let host = NSHostingView(rootView: Workspace().environmentObject(lab))
        host.sizingOptions = []
        window.contentView = host
        window.setContentSize(size)
        window.center()
        setUpMenu()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            return self.route(event) ? nil : event
        }
        #if UITEST
            let runner = WindowTests(window: window, lab: lab)
            lab.onReady = { runner.begin() }
            window.orderBack(nil)
        #else
            window.setFrameAutosaveName("FrameTrace.Main.1")
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        #endif
        if !pending.isEmpty {
            lab.accept(pending)
            pending = []
        } else if lab.recent.isEmpty {
            lab.example()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if window == nil { pending += urls } else { lab.accept(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidResignActive(_ notification: Notification) { lab.peek = nil }

    func windowWillClose(_ notification: Notification) {
        lab.pause()
        lab.cancel()
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    private func setUpMenu() {
        let main = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let item = NSMenuItem()
            main.addItem(item)
            let list = NSMenu(title: name)
            item.submenu = list
            return list
        }
        func add(_ list: NSMenu, _ text: String, _ selector: Selector, _ key: String = "", mine: Bool = false) {
            let item = list.addItem(withTitle: text, action: selector, keyEquivalent: key)
            if mine { item.target = self }
        }
        let app = menu("帧探")
        add(app, "关于帧探", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        app.addItem(.separator())
        add(app, "隐藏帧探", #selector(NSApplication.hide(_:)), "h")
        add(app, "退出帧探", #selector(NSApplication.terminate(_:)), "q")
        let file = menu("文件")
        add(file, "新建比对…", #selector(openPair), "o", mine: true)
        add(file, "打开内置示例", #selector(showExample), mine: true)
        add(file, "重新核验", #selector(recheck), "r", mine: true)
        file.addItem(.separator())
        add(file, "导出报告…", #selector(exportReport), "e", mine: true)
        add(file, "关闭窗口", #selector(NSWindow.performClose(_:)), "w")
        let edit = menu("编辑")
        add(edit, "撤销", Selector(("undo:")), "z")
        add(edit, "重做", Selector(("redo:")), "Z")
        edit.addItem(.separator())
        add(edit, "剪切", #selector(NSText.cut(_:)), "x")
        add(edit, "复制", #selector(NSText.copy(_:)), "c")
        add(edit, "粘贴", #selector(NSText.paste(_:)), "v")
        add(edit, "全选", #selector(NSText.selectAll(_:)), "a")
        add(edit, "复制结论", #selector(copySummary), "C", mine: true)
        let view = menu("窗口")
        add(view, "最小化", #selector(NSWindow.performMiniaturize(_:)), "m")
        add(view, "缩放", #selector(NSWindow.performZoom(_:)))
        add(view, "进入或退出全屏", #selector(NSWindow.toggleFullScreen(_:)), "f")
        view.items.last?.keyEquivalentModifierMask = [.control, .command]
        NSApp.windowsMenu = view
        add(menu("帮助"), "操作与核验范围", #selector(help), "/", mine: true)
        NSApp.mainMenu = main
    }

    @objc func openPair() { if lab.progress == nil { lab.show(.inputs) } }
    @objc func showExample() { if lab.progress == nil { lab.example() } }
    @objc func exportReport() { if lab.progress == nil && lab.review != nil { lab.show(.export) } }
    @objc func help() { if lab.progress == nil { lab.show(.help) } }
    @objc func copySummary() { if lab.progress == nil { lab.copyConclusion() } }
    @objc func recheck() {
        if let pair = lab.review?.scan.pair, lab.progress == nil {
            lab.start(pair.a.url, pair.target, example: pair.isExample)
        }
    }

    func route(_ event: NSEvent) -> Bool {
        guard event.window == window, NSApp.modalWindow == nil else { return false }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.type == .keyUp {
            if ["a", "b"].contains(key) && lab.peek != nil {
                lab.peek = nil
                return true
            }
            return false
        }
        if event.keyCode == 53 {
            if lab.alert != nil {
                lab.alert = nil
            } else if lab.sheet != nil {
                lab.sheet = nil
            } else if lab.progress != nil {
                lab.cancel()
            } else if lab.cinema {
                lab.cinema = false
            } else if lab.playing {
                lab.pause()
            } else {
                return false
            }
            return true
        }
        guard lab.progress == nil && lab.alert == nil else { return false }
        let flags = event.modifierFlags
        if flags.contains(.command), key == "v", lab.sheet == nil || lab.sheet == .inputs {
            lab.pasteInputs()
            return true
        }
        guard !flags.contains(.control), !flags.contains(.command), !flags.contains(.option),
            lab.sheet == nil, let review = lab.review
        else { return false }
        let step = flags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 123: lab.seek(lab.index - step)
        case 124: lab.seek(lab.index + step)
        case 125: lab.nextFinding(1)
        case 126: lab.nextFinding(-1)
        case 115: lab.seek(0)
        case 119: lab.seek(review.scan.length - 1)
        default:
            if event.isARepeat { return true }
            switch key {
            case " ": lab.togglePlay()
            case "1": lab.setMode(.wipe)
            case "2": lab.setMode(.side)
            case "3": lab.setMode(.difference)
            case "4": lab.setMode(.heat)
            case "a", "b": lab.peek = key.uppercased()
            case "f": lab.cinema.toggle()
            case "g": lab.show(.jump)
            case "m": lab.show(.mark)
            case "r": lab.setLoop()
            case "p": lab.highlights()
            case "t": lab.setAlignment()
            case "w": if let n = review.worstIndex { lab.seek(n) }
            case "?", "/": lab.show(.help)
            default: return false
            }
        }
        return true
    }
}
