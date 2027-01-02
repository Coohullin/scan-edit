// scan.edit — a small Mac app that hosts the editor (index.html) in its own window.
// The page does all the image processing; this app gives it native Open/Save dialogs,
// reads the photos you pick, and writes the edited JPEGs with the original's metadata kept.

import Cocoa
import WebKit
import ImageIO
import UniformTypeIdentifiers
import Security

let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "tif", "tiff", "webp"]

// Builds made before the app was called scan.edit keep their old Keychain entry and Claude link folder.
// (Set by build.sh from app/local.config, which isn't shared.)
let legacyBuild = Bundle.main.object(forInfoDictionaryKey: "ScanEditLegacyPaths") as? Bool == true
// Running the signed-in `claude` command in the background uses the person's Claude subscription, which Anthropic's
// terms don't allow shared apps to do. So only private builds (AUTO_CLAUDE_CODE=1 in app/local.config) do it;
// shared builds leave the request in the folder for the person to ask Claude Code about themselves.
let autoClaudeCode = Bundle.main.object(forInfoDictionaryKey: "ScanEditAutoClaudeCode") as? Bool == true

// Serves the editor page from the app bundle (fsf://app/...) and photos the user chose (fsf://app/__file?p=...).
final class SchemeHandler: NSObject, WKURLSchemeHandler {
    var allowed = Set<String>()   // only files picked in this session can be read

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        var fileURL: URL?
        var mime = "application/octet-stream"
        if url.host == "app", url.path == "/__file",
           let p = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "p" })?.value,
           allowed.contains(p) {
            fileURL = URL(fileURLWithPath: p)
            mime = (UTType(filenameExtension: fileURL!.pathExtension)?.preferredMIMEType) ?? "image/jpeg"
        } else if url.host == "app" {
            let name = url.path.isEmpty || url.path == "/" ? "index.html" : String(url.path.dropFirst())
            fileURL = Bundle.main.resourceURL?.appendingPathComponent(name)
            if name.hasSuffix(".html") { mime = "text/html" }
        }
        guard let f = fileURL, let data = try? Data(contentsOf: f) else {
            task.didReceive(HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!)
            task.didFinish()
            return
        }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                        headerFields: ["Content-Type": mime, "Content-Length": "\(data.count)"])!)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

// The page draws its own toolbar inside the window's (transparent) title bar. Clicks on empty parts of that
// bar move the window, like a native toolbar; the page reports where its buttons are so those still click.
final class AppWebView: WKWebView {
    var barHeight: CGFloat = 52
    var noDrag: [CGRect] = []          // page coordinates (top-left origin)
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let y = isFlipped ? p.y : bounds.height - p.y
        if let w = window, !w.styleMask.contains(.fullScreen), y < barHeight, !noDrag.contains(where: { $0.contains(CGPoint(x: p.x, y: y)) }) {
            if e.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": w.miniaturize(nil)
                case "None": break
                default: w.zoom(nil)
                }
            } else { w.performDrag(with: e) }
            return
        }
        super.mouseDown(with: e)
    }
}

// Native pop-up menus for the page (toolbar menus, the filter, right-click on a thumbnail).
final class MenuPick: NSObject {
    var chosen: String?
    @objc func pick(_ m: NSMenuItem) { chosen = m.representedObject as? String }
    func build(_ items: [[String: Any]]) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        for it in items {
            if it["sep"] as? Bool == true { menu.addItem(.separator()); continue }
            if let h = it["header"] as? String { let hi = NSMenuItem(title: h, action: nil, keyEquivalent: ""); hi.isEnabled = false; menu.addItem(hi); continue }
            let mi = NSMenuItem(title: it["title"] as? String ?? "", action: #selector(pick(_:)), keyEquivalent: "")
            mi.target = self; mi.representedObject = it["id"] as? String
            mi.isEnabled = it["enabled"] as? Bool ?? true
            mi.state = (it["checked"] as? Bool ?? false) ? .on : .off
            if let k = it["key"] as? String { mi.keyEquivalent = k; mi.keyEquivalentModifierMask = [] }   // shown only
            if let sub = it["items"] as? [[String: Any]] { mi.action = nil; mi.submenu = build(sub) }
            menu.addItem(mi)
        }
        return menu
    }
}

final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    var uiTextFocus = false, uiModal = false   // while typing or in a dialog, one-key menu shortcuts stand aside
    let scheme: SchemeHandler
    weak var window: NSWindow?
    var onLog: ((String) -> Void)?
    init(scheme: SchemeHandler) { self.scheme = scheme }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return replyHandler(nil, "bad message") }
        switch cmd {
        case "open": openPanel(folder: body["folder"] as? Bool ?? false, reply: replyHandler)
        case "chooseFolder":
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
            panel.message = body["title"] as? String ?? ""; panel.prompt = "Save Here"
            run(panel) { ok in replyHandler(ok ? ["path": panel.url!.path] : [:], nil) }
        case "save": save(body, reply: replyHandler)
        case "log": onLog?(body["text"] as? String ?? ""); replyHandler(nil, nil)
        case "dragRegions":
            if let web = message.webView as? AppWebView {
                web.barHeight = CGFloat(body["h"] as? Double ?? 52)
                web.noDrag = (body["rects"] as? [[Double]] ?? []).map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }
            }
            replyHandler(nil, nil)
        case "ui":
            uiTextFocus = body["text"] as? Bool ?? false; uiModal = body["modal"] as? Bool ?? false; replyHandler(nil, nil)
        case "setTitle": window?.title = body["title"] as? String ?? "scan.edit"; replyHandler(nil, nil)
        case "reveal":
            let urls = (body["paths"] as? [String] ?? []).filter { scheme.allowed.contains($0) }.map { URL(fileURLWithPath: $0) }
            if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
            replyHandler(nil, nil)
        case "popupMenu":
            guard let web = message.webView, let items = body["items"] as? [[String: Any]] else { return replyHandler(nil, "bad menu") }
            let picker = MenuPick(), menu = picker.build(items)
            let x = body["x"] as? Double ?? 0, y = body["y"] as? Double ?? 0
            let pt = NSPoint(x: x, y: web.isFlipped ? y : web.bounds.height - y)
            DispatchQueue.main.async {
                menu.popUp(positioning: nil, at: pt, in: web)
                replyHandler(["id": picker.chosen ?? ""], nil)
            }
        case "ccRequest": ClaudeCode.request(body) { replyHandler($0, nil) }
        case "ccPoll": replyHandler(ClaudeCode.poll(id: body["id"] as? String ?? ""), nil)
        case "ccCancel": ClaudeCode.cancel(); replyHandler(nil, nil)
        case "aiKeyStatus": replyHandler(["hasKey": Claude.key() != nil], nil)
        case "aiSetKey":
            let k = (body["key"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            replyHandler(Claude.setKey(k.isEmpty ? nil : k) ? ["ok": true] : ["error": "Couldn't save the key in your Keychain"], nil)
        case "aiRequest":
            guard let req = body["body"] as? String else { return replyHandler(["error": "empty request"], nil) }
            Claude.send(req, beta: body["beta"] as? String) { replyHandler($0, nil) }
        case "snapshot":   // used by automated tests only
            guard let path = body["path"] as? String, let web = message.webView else { return replyHandler(nil, "no path") }
            web.takeSnapshot(with: nil) { img, _ in
                if let img = img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: path)) }
                replyHandler(nil, nil)
            }
        default: replyHandler(nil, "unknown command")
        }
    }

    private func run(_ panel: NSSavePanel, done: @escaping (Bool) -> Void) {
        if let w = window { panel.beginSheetModal(for: w) { done($0 == .OK) } } else { done(panel.runModal() == .OK) }
    }

    private func entries(_ urls: [URL]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for u in urls {
            let path = u.path
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.intValue ?? 0
            scheme.allowed.insert(path)
            out.append(["name": u.lastPathComponent, "size": size, "path": path])
        }
        return out
    }

    private func openPanel(folder: Bool, reply: @escaping (Any?, String?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = folder; panel.canChooseFiles = !folder
        panel.allowsMultipleSelection = !folder
        if !folder { panel.allowedContentTypes = [.jpeg, .png, .tiff, .webP] }
        panel.message = folder ? "Choose a folder of scans (a whole roll)" : "Choose photos to edit"
        run(panel) { [self] ok in
            guard ok else { return reply(["files": []], nil) }
            var urls = panel.urls
            if folder, let dir = panel.url {
                let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                urls = items.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
            }
            urls.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            reply(["files": entries(urls)], nil)
        }
    }

    private func save(_ body: [String: Any], reply: @escaping (Any?, String?) -> Void) {
        guard let b64 = body["data"] as? String, let data = Data(base64Encoded: b64), let name = body["name"] as? String else {
            return reply(["error": "no image data"], nil)
        }
        let source = body["source"] as? String
        let write: (URL) -> Void = { dest in
            do { try Bridge.writeJPEG(data, to: dest, metadataFrom: source); reply(["path": dest.path], nil) }
            catch { reply(["error": error.localizedDescription], nil) }
        }
        if let dir = body["dir"] as? String {
            do { try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true) }
            catch { return reply(["error": "Couldn't create folder \(dir): \(error.localizedDescription)"], nil) }
            write(Bridge.uniqueURL(URL(fileURLWithPath: dir).appendingPathComponent(name), avoiding: source))
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name; panel.allowedContentTypes = [.jpeg]
            if let s = source { panel.directoryURL = URL(fileURLWithPath: s).deletingLastPathComponent() }
            run(panel) { ok in ok ? write(panel.url!) : reply(["cancelled": true], nil) }
        }
    }

    // Never overwrite the original scan.
    static func uniqueURL(_ url: URL, avoiding source: String?) -> URL {
        guard let s = source, url.standardizedFileURL.path == URL(fileURLWithPath: s).standardizedFileURL.path else { return url }
        return url.deletingPathExtension().appendingPathExtension("edit.jpg")
    }

    // Writes the edited JPEG bytes unchanged (no second compression) and copies the original's
    // metadata (date taken, scanner, colour profile notes) across where possible.
    static func writeJPEG(_ data: Data, to dest: URL, metadataFrom source: String?) throws {
        guard let s = source,
              let srcImg = CGImageSourceCreateWithURL(URL(fileURLWithPath: s) as CFURL, nil),
              let meta = CGImageSourceCopyMetadataAtIndex(srcImg, 0, nil),
              let edited = CGImageSourceCreateWithData(data as CFData, nil) else {
            return try data.write(to: dest, options: .atomic)
        }
        let mutable = CGImageMetadataCreateMutableCopy(meta)!
        // Pixel size and orientation describe the new file, not the old one.
        for path in ["tiff:Orientation", "exif:PixelXDimension", "exif:PixelYDimension"] {
            CGImageMetadataRemoveTagWithPath(mutable, nil, path as CFString)
        }
        CGImageMetadataSetValueWithPath(mutable, nil, "xmp:CreatorTool" as CFString, "scan.edit" as CFString)
        let out = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return try data.write(to: dest, options: .atomic)
        }
        let opts: [CFString: Any] = [kCGImageDestinationMetadata: mutable, kCGImageDestinationMergeMetadata: true]
        var err: Unmanaged<CFError>?
        if CGImageDestinationCopyImageSource(dst, edited, opts as CFDictionary, &err) {
            try (out as Data).write(to: dest, options: .atomic)
        } else {
            try data.write(to: dest, options: .atomic) // fall back to the plain edited file
        }
    }
}

// The Claude link. The API key lives in the macOS Keychain and is only ever used here, never handed to the page.
// The page builds the request (a small preview + current settings); this sends it to Anthropic and returns the reply.
enum Claude {
    static let service = legacyBuild ? "Film Scan Fixer – Anthropic API key" : "scan.edit – Anthropic API key"
    static var testKey: String?                                            // automated tests only: never touches the Keychain
    static let mockReply = ProcessInfo.processInfo.environment["FSF_TEST_FILES"] != nil ? ProcessInfo.processInfo.environment["FSF_AI_MOCK"] : nil

    private static func query() -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "anthropic"]
    }
    static func key() -> String? {
        if mockReply != nil { return testKey }
        var q = query(); q[kSecReturnData] = true; q[kSecMatchLimit] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func setKey(_ k: String?) -> Bool {
        if mockReply != nil { testKey = k; return true }
        SecItemDelete(query() as CFDictionary)
        guard let k = k else { return true }
        var q = query(); q[kSecValueData] = Data(k.utf8); q[kSecAttrLabel] = service
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
    static func send(_ json: String, beta: String?, done: @escaping ([String: Any]) -> Void) {
        guard let key = key() else { return done(["error": "nokey"]) }
        if let mock = mockReply {                                          // tests: pretend Anthropic answered
            let text = (try? String(contentsOfFile: mock, encoding: .utf8)) ?? ""
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { done(["status": 200, "body": text]) }
        }
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 180)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if let b = beta, !b.isEmpty { r.setValue(b, forHTTPHeaderField: "anthropic-beta") }
        r.httpBody = Data(json.utf8)
        URLSession.shared.dataTask(with: r) { data, resp, err in
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            DispatchQueue.main.async {
                if let e = err { done(["error": e.localizedDescription]) } else { done(["status": status, "body": text]) }
            }
        }.resume()
    }
}

// The Claude Code link: no API key. Each request is written to ~/Documents/scan.edit/claude-link
// (preview.jpg + request.md). If the `claude` command is signed in, it is asked straight away (headless, read-only);
// otherwise Claude Code in the Claude app can answer by writing response.json there, which the page picks up.
enum ClaudeCode {
    static let folder = legacyBuild ? "Documents/Film Scan Fixer/claude-link" : "Documents/scan.edit/claude-link"
    static let phrase = legacyBuild ? "Film Scan Fixer request" : "Answer the scan.edit request in ~/" + folder
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(folder)
    static var proc: Process?

    static func cli() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", home + "/.claude/local/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    static func run(_ args: [String], timeout: TimeInterval, done: @escaping (Int32, String) -> Void) -> Process? {
        guard let exe = cli() else { done(-1, ""); return nil }
        let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args; p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (env["PATH"] ?? "/usr/bin:/bin") + ":" + (exe as NSString).deletingLastPathComponent
        p.environment = env
        let out = Pipe(); p.standardOutput = out; p.standardError = out; p.standardInput = FileHandle.nullDevice
        var data = Data(); let lock = NSLock()
        out.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; lock.lock(); data.append(d); lock.unlock() }
        p.terminationHandler = { p in
            out.fileHandleForReading.readabilityHandler = nil
            lock.lock(); data.append(out.fileHandleForReading.readDataToEndOfFile()); let text = String(data: data, encoding: .utf8) ?? ""; lock.unlock()
            DispatchQueue.main.async { done(p.terminationStatus, text) }
        }
        do { try p.run() } catch { done(-1, error.localizedDescription); return nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        return p
    }

    static func request(_ body: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        guard let id = body["id"] as? String, let b64 = body["image"] as? String, let img = Data(base64Encoded: b64),
              let md = body["request"] as? String, let schema = body["schema"] as? String, let prompt = body["prompt"] as? String else {
            return reply(["error": "bad request"])
        }
        cancel()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("response.json"))
            try img.write(to: dir.appendingPathComponent("preview.jpg"), options: .atomic)
            try md.write(to: dir.appendingPathComponent("request.md"), atomically: true, encoding: .utf8)
        } catch { return reply(["error": error.localizedDescription]) }
        let folder = dir.path
        if !autoClaudeCode || Claude.mockReply != nil || body["chatOnly"] as? Bool == true { return reply(["mode": "chat", "folder": folder]) }
        // Is the claude command signed in? (free, no model call)
        _ = run(["auth", "status"], timeout: 15) { _, text in
            guard text.contains("\"loggedIn\": true") else { return reply(["mode": "chat", "folder": folder, "cli": cli() != nil]) }
            reply(["mode": "cli", "folder": folder])
            proc = run(["-p", prompt, "--output-format", "json", "--json-schema", schema, "--tools", "Read", "--allowedTools", "Read",
                        "--permission-mode", "dontAsk", "--no-session-persistence", "--effort", "medium"], timeout: 240) { status, text in
                proc = nil
                // Hand the answer over the same way the chat link does.
                var answer: Any?
                if let d = text.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    if let so = j["structured_output"] as? [String: Any] { answer = so }
                    else if let r = j["result"] as? String, let i = r.firstIndex(of: "{"), let k = r.lastIndex(of: "}"),
                            let o = try? JSONSerialization.jsonObject(with: Data(r[i...k].utf8)) { answer = o }
                }
                var o = (answer as? [String: Any]) ?? ["error": "Claude Code didn't return a suggestion (exit \(status)): " + String(text.suffix(300))]
                o["id"] = id
                if let d = try? JSONSerialization.data(withJSONObject: o) { try? d.write(to: dir.appendingPathComponent("response.json"), options: .atomic) }
            }
        }
    }
    static func poll(id: String) -> [String: Any] {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("response.json")),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return ["waiting": true] }
        if let rid = o["id"] as? String, rid != id { return ["waiting": true] }  // an old answer
        return ["answer": o]
    }
    static func cancel() { if let p = proc, p.isRunning { p.terminate() }; proc = nil }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, NSWindowDelegate, NSMenuItemValidation {
    var window: NSWindow!
    var web: AppWebView!
    let scheme = SchemeHandler()
    lazy var bridge = Bridge(scheme: scheme)
    let testFiles = ProcessInfo.processInfo.environment["FSF_TEST_FILES"]   // used only by automated tests

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)   // the editor is dark, so menus, sheets and panels are too
        buildMenu()
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(scheme, forURLScheme: "fsf")
        config.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "native")
        let info = "window.APP = { auto: \(autoClaudeCode), linkDir: \(jsString(ClaudeCode.folder)), ask: \(jsString(ClaudeCode.phrase)), version: \(jsString(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")) };"
        config.userContentController.addUserScript(WKUserScript(source: info, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = AppWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        if testFiles != nil {
            bridge.onLog = { print("TEST:", $0); fflush(stdout); if $0.hasPrefix("DONE") { NSApp.terminate(nil) } }
        }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 900),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "scan.edit"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        let bar = NSToolbar(identifier: "bar"); bar.showsBaselineSeparator = false
        window.toolbar = bar; window.toolbarStyle = .unified    // a 52 pt bar, with the window buttons centred in it
        window.backgroundColor = NSColor(srgbRed: 0.118, green: 0.118, blue: 0.118, alpha: 1)
        window.minSize = NSSize(width: 900, height: 560)
        window.contentView = web
        window.delegate = self
        window.setFrameAutosaveName("MainWindow")
        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.makeKeyAndOrderFront(nil)
        bridge.window = window
        web.load(URLRequest(url: URL(string: "fsf://app/index.html")!))
        NSApp.activate(ignoringOtherApps: true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageClass("fs", window.styleMask.contains(.fullScreen))
        guard let list = testFiles else { return }
        let paths = list.split(separator: ":").map(String.init)
        for p in paths { scheme.allowed.insert(p) }
        let entries = paths.map { p -> String in
            let size = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? NSNumber)?.intValue ?? 0
            return "{name:\(jsString((p as NSString).lastPathComponent)),size:\(size),path:\(jsString(p))}"
        }.joined(separator: ",")
        let script = (try? String(contentsOfFile: ProcessInfo.processInfo.environment["FSF_TEST_SCRIPT"] ?? "", encoding: .utf8)) ?? ""
        web.evaluateJavaScript("window.__testFiles=[\(entries)];\n" + script + "\n;0") { _, e in if let e = e { print("TEST: JS error", e); NSApp.terminate(nil) } }
    }

    func pageClass(_ c: String, _ on: Bool) { web.evaluateJavaScript("document.body.classList.toggle('\(c)', \(on)); 0", completionHandler: nil) }
    func windowDidEnterFullScreen(_ n: Notification) { pageClass("fs", true) }
    func windowDidExitFullScreen(_ n: Notification) { pageClass("fs", false) }

    func jsString(_ s: String) -> String {
        let d = try! JSONSerialization.data(withJSONObject: [s]); let a = String(data: d, encoding: .utf8)!
        return String(a.dropFirst().dropLast())
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    // Almost every command is the editor's own (see menu() in index.html), so the menus hand them to the page.
    @objc func menuJS(_ sender: NSMenuItem) {
        guard let cmd = sender.representedObject as? String else { return }
        web.evaluateJavaScript("window.FSF && FSF.menu('\(cmd)', true); 0", completionHandler: nil)
    }
    // One-key shortcuts (P, Y, 1…) must not fire while typing in a text box or with a dialog open.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.tag == 1 { return !bridge.uiTextFocus && !bridge.uiModal }
        if item.tag == 2 { return !bridge.uiModal }
        return true
    }

    func buildMenu() {
        let main = NSMenu()
        func menu(_ title: String, _ fill: (NSMenu) -> Void) -> NSMenu {
            let item = NSMenuItem(); main.addItem(item)
            let m = NSMenu(title: title); fill(m); item.submenu = m; return m
        }
        // A page command. key "" = none; mods [] = a one-key shortcut.
        func js(_ m: NSMenu, _ title: String, _ cmd: String, _ key: String = "", _ mods: NSEvent.ModifierFlags = [.command]) {
            let it = NSMenuItem(title: title, action: #selector(menuJS(_:)), keyEquivalent: key)
            it.keyEquivalentModifierMask = mods; it.representedObject = cmd; it.target = self
            it.tag = key.isEmpty ? 2 : (mods.isEmpty ? 1 : 2)
            m.addItem(it)
        }
        func sys(_ m: NSMenu, _ title: String, _ sel: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = [.command]) {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: key); it.keyEquivalentModifierMask = mods; m.addItem(it)
        }
        _ = menu("scan.edit") { m in
            sys(m, "About scan.edit", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
            m.addItem(.separator())
            js(m, "Settings…", "settings", ",")
            m.addItem(.separator())
            sys(m, "Hide scan.edit", #selector(NSApplication.hide(_:)), "h")
            sys(m, "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
            sys(m, "Show All", #selector(NSApplication.unhideAllApplications(_:)))
            m.addItem(.separator())
            sys(m, "Quit scan.edit", #selector(NSApplication.terminate(_:)), "q")
        }
        _ = menu("File") { m in
            js(m, "Open…", "open", "o"); js(m, "Open Folder…", "openFolder", "o", [.command, .shift])
            m.addItem(.separator())
            js(m, "Export…", "export", "e"); js(m, "Export Album…", "exportAlbum", "e", [.command, .shift])
            m.addItem(.separator())
            js(m, "Show in Finder", "reveal", "r", [.command, .shift])
            m.addItem(.separator())
            sys(m, "Close Window", #selector(NSWindow.performClose(_:)), "w")
        }
        _ = menu("Edit") { m in
            js(m, "Undo", "undo", "z"); js(m, "Redo", "redo", "z", [.command, .shift])
            m.addItem(.separator())
            sys(m, "Cut", #selector(NSText.cut(_:)), "x"); sys(m, "Copy", #selector(NSText.copy(_:)), "c")
            sys(m, "Paste", #selector(NSText.paste(_:)), "v"); sys(m, "Select All", #selector(NSText.selectAll(_:)), "a")
            m.addItem(.separator())
            js(m, "Copy Settings", "copySettings", "c", [.command, .shift]); js(m, "Paste Settings…", "pasteSettings", "v", [.command, .shift])
            js(m, "Apply Settings to All Shown", "applyAll")
            m.addItem(.separator())
            js(m, "Revert to Original", "revert")
        }
        _ = menu("Photo") { m in
            js(m, "Add to Album / Remove", "pick", "p", [])
            let rate = NSMenuItem(title: "Rating", action: nil, keyEquivalent: ""); let rm = NSMenu(title: "Rating")
            js(rm, "No Rating", "rate0", "0", []); for i in 1...5 { js(rm, String(repeating: "★", count: i), "rate\(i)", "\(i)", []) }
            rate.submenu = rm; m.addItem(rate)
            m.addItem(.separator())
            js(m, "Auto Balance", "autoBalance", "a", [.command, .shift])
            js(m, "Rotate Left", "rotateLeft", "r"); js(m, "Rotate Right", "rotateRight", "r", [.command, .option])
            js(m, "Crop & Straighten", "crop", "c", []); js(m, "Pick Neutral Grey", "neutral", "w", []); js(m, "Remove Dust Spots", "dust", "d", [])
            m.addItem(.separator())
            js(m, "Next Photo", "next"); js(m, "Previous Photo", "prev")
        }
        _ = menu("View") { m in
            js(m, "Before & After", "split", "y", []); js(m, "Show Clipping", "clip", "j", [])
            m.addItem(.separator())
            js(m, "Zoom In", "zoomIn", "+"); js(m, "Zoom Out", "zoomOut", "-"); js(m, "Zoom to Fit", "zoomFit", "0"); js(m, "Actual Size", "zoom100", "z", [])
            m.addItem(.separator())
            js(m, "Show Filmstrip", "toggleStrip", "s", [.command, .option]); js(m, "Show Adjustments", "toggleInspector", "i", [.command, .option])
            m.addItem(.separator())
            sys(m, "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
        }
        let win = menu("Window") { m in
            sys(m, "Minimise", #selector(NSWindow.miniaturize(_:)), "m"); sys(m, "Zoom", #selector(NSWindow.zoom(_:)))
            m.addItem(.separator()); sys(m, "Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))
        }
        NSApp.windowsMenu = win
        let help = menu("Help") { m in js(m, "Keyboard Shortcuts", "shortcuts", "/") }
        NSApp.helpMenu = help
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
