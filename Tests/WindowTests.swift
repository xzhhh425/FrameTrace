import Combine
import SwiftUI

@MainActor
final class WindowTests {
    let window: NSWindow
    let lab: Laboratory
    private var visits: [Int] = []
    private var subscription: AnyCancellable?

    init(window: NSWindow, lab: Laboratory) {
        self.window = window
        self.lab = lab
    }

    func check(_ condition: @autoclosure () -> Bool, _ name: String) throws {
        guard condition() else { throw ReviewError(name) }
    }

    func until(_ name: String, seconds: Double = 5, _ condition: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if let error = lab.alert { throw ReviewError("\(name) · \(error)") }
            guard Date() < end else { throw ReviewError("Timeout: \(name)") }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    func key(_ value: String, code: UInt16 = 0, flags: NSEvent.ModifierFlags = [], type: NSEvent.EventType = .keyDown)
        throws
    {
        guard let delegate = NSApp.delegate as? AppDelegate,
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil,
                characters: value, charactersIgnoringModifiers: value,
                isARepeat: false, keyCode: code)
        else { throw ReviewError("event") }
        try check(delegate.route(event), "key \(value) was not handled")
    }

    func click(x: CGFloat, fromTop: CGFloat) async throws {
        let point = NSPoint(x: x, y: window.contentView!.bounds.height - fromTop)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let e = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)!
            window.sendEvent(e)
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    func history(_ folder: URL) async throws {
        let store = Laboratory()
        store.clearHistory()
        let scratch = folder.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".mp4")
        defer {
            try? FileManager.default.removeItem(at: scratch)
            store.clearHistory()
        }
        let source = folder.appendingPathComponent("merged.mp4")
        try FileManager.default.copyItem(at: source, to: scratch)
        store.start(source, scratch)
        try await until("record history") { store.progress == nil && store.review != nil }
        store.mark("marked in first session")
        let reopened = Laboratory()
        try check(reopened.recent.count == 1, "recent files restored")
        reopened.start(source, scratch)
        try await until("restore marks") { reopened.progress == nil && reopened.review != nil }
        try check(reopened.marks.first?.note == "marked in first session", "marks restored")
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        reopened.copyConclusion(to: clipboard)
        try check(clipboard.string(forType: .string)?.contains("marked in first session") == true, "copy notes")
        clipboard.clearContents()
        clipboard.setString("leave untouched", forType: .string)
        try FileManager.default.removeItem(at: scratch)
        try FileManager.default.copyItem(at: folder.appendingPathComponent("segments/0001.mp4"), to: scratch)
        reopened.copyConclusion(to: clipboard)
        try check(
            reopened.alert != nil && clipboard.string(forType: .string) == "leave untouched", "refuse stale conclusion")
        reopened.start(source, scratch)
        try await until("file changed") { reopened.progress == nil && reopened.review?.scan.b.count == 30 }
        try check(reopened.marks.isEmpty, "do not transfer marks to changed file")
        print("PASS  recent history is bound to actual content")
    }

    func snapshot(_ name: String, chrome: Bool = false) async throws {
        try await Task.sleep(for: .milliseconds(250))
        let view = chrome ? window.contentView!.superview! : window.contentView!
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = bitmap.representation(using: .png, properties: [:])!
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
            ".build/\(name).png")
        try png.write(to: url)
    }

    func begin() {
        lab.onReady = nil
        Task { [self] in
            do {
                try check(lab.review?.findings.count == 3 && lab.index == 136 && lab.strip.count == 16, "initial demo")
                try await snapshot("workspace")
                try await snapshot("window", chrome: true)
                try await click(x: window.contentView!.bounds.width - 63, fromTop: 26)
                try check(lab.sheet == .inputs, "top toolbar accepts a real AppKit click")
                lab.sheet = nil
                try key("t")
                try await until("realign") { (lab.frames?.alignedScore ?? 0) > 0.98 }
                try await snapshot("aligned")
                try key("t")
                try await until("restore") { lab.frames?.leftIndex == 136 }
                try key("", code: 124)
                try check(lab.index == 137, "right arrow")
                try key("", code: 123, flags: [.shift])
                try await until("shift-left") { lab.frames?.rightIndex == 127 }
                try key("", code: 125)
                try check(lab.index == 136, "next event")
                try key("w")
                try check(lab.index == lab.review?.worstIndex, "minimum SSIM")
                try key("m")
                try check(lab.sheet == .mark, "marker dialog")
                lab.mark("回看差异")
                try check(lab.marks.count == 1 && lab.panel == .notes, "marker stored")
                try key("m")
                lab.mark(nil)
                try check(lab.marks.isEmpty, "marker cleared")
                lab.panel = .findings
                try key("a")
                try check(lab.peek == "A", "temporarily solo A")
                try key("a", type: .keyUp)
                try check(lab.peek == nil, "leave solo")
                try key("f")
                try check(lab.cinema, "focus preview")
                try key("", code: 53)
                try check(!lab.cinema, "restore inspector")
                try key("g")
                try check(lab.sheet == .jump, "seek input")
                try key("", code: 53)
                lab.show(.inputs)
                try await snapshot("inputs")
                lab.sheet = nil
                print("PASS  keyboard, navigation, notes, alignment")
                try key("3")
                try await until("difference") { lab.frames?.difference != nil }
                lab.panel = .media
                try await snapshot("diff")
                try key("4")
                try await until("heat map") { lab.frames?.difference?.width == 160 }
                lab.panel = .notes
                try await snapshot("heat")
                window.setContentSize(CGSize(width: 1090, height: 735))
                try key("2")
                lab.panel = .findings
                try await snapshot("small")
                try key("?")
                try await snapshot("help")
                try key("", code: 53)
                try key("1")
                print("PASS  all four views, smallest window and help")
                lab.seek(0)
                try key(" ")
                try await until("playback") { lab.index >= 4 }
                try key(" ")
                try check(!lab.playing, "pause")
                lab.jump(lab.review!.findings[1])
                try key("r")
                try await until("repeat") { lab.looping && lab.index > 208 }
                lab.setLoop()
                try check(!lab.looping, "stop repeating")
                lab.pause()
                lab.setSpeed(2)
                subscription = lab.$index.sink { [weak self] n in self?.visits.append(n) }
                try key("p")
                try await until("tour", seconds: 12) { !lab.playing && lab.reelLabel == nil }
                try check([136, 207, 280].allSatisfy(visits.contains), "all focus frames presented in tour")
                subscription = nil
                print("PASS  pause, repeat and automatically review all three events")
                let file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
                    ".build/fixtures/direct")
                if FileManager.default.fileExists(atPath: file.path) {
                    lab.example()
                    lab.accept([file])
                    try check(lab.progress == nil && lab.sheet == .inputs, "Finder open supersedes example")
                    try check(
                        lab.inputA?.lastPathComponent == "merged.mp4" && lab.inputB?.lastPathComponent == "segments",
                        "drop folder")
                    lab.start(lab.inputA!, lab.inputB!)
                    try await until("folder loaded") { lab.progress == nil && lab.review?.scan.b.parts.count == 5 }
                    lab.panel = .cuts
                    try await snapshot("cuts")
                    lab.setSpeed(2)
                    visits = []
                    subscription = lab.$index.sink { [weak self] n in self?.visits.append(n) }
                    try key("p")
                    try await until("boundary reel", seconds: 12) { !lab.playing }
                    try check([30, 60, 90, 120].allSatisfy(visits.contains), "all boundaries played")
                    lab.accept([file.appendingPathComponent("merged.mp4")])
                    try check(lab.inputB?.lastPathComponent == "segments", "sibling segment folder")
                    let other = file.deletingLastPathComponent().appendingPathComponent(
                        "worker/merged/change01/merged.mp4")
                    lab.setInput(other, forB: false)
                    try check(lab.inputB?.lastPathComponent == "change01", "refresh automatic pairing")
                    lab.setInput(file.appendingPathComponent("segments/0002.mp4"), forB: false)
                    try check(lab.inputB == nil, "forget automatic pairing if unavailable")
                    lab.setInput(file.appendingPathComponent("merged.mp4"), forB: true)
                    lab.setInput(other, forB: false)
                    try check(lab.inputB?.lastPathComponent == "merged.mp4", "preserve explicit B")
                    lab.sheet = nil
                    lab.example()
                    lab.cancel()
                    try await until("cancellation") { lab.progress == nil }
                    try check(lab.review?.scan.b.parts.count == 5 && lab.alert == nil, "cancel retains previous review")
                    print("PASS  folder resolution, cut reel, cancelled recheck")
                    try await history(file)
                }
                print("PASS  native windows")
                exit(0)
            } catch {
                print("FAIL  native windows", error.localizedDescription)
                exit(1)
            }
        }
    }
}
