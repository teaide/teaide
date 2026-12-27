import AppKit
import WebKit

/// Where a link leads: a page this machine serves on loopback, which stays in the app, or anything else, which the
/// person's own browser opens.
enum Destination {
    case here
    case elsewhere

    init(_ url: URL) {
        switch (url.scheme?.lowercased(), url.host?.lowercased()) {
        case ("http", "127.0.0.1"), ("http", "localhost"), ("http", "[::1]"), ("http", "::1"), ("about", _), ("blob", _), ("data", _): self = .here
        default: self = .elsewhere
        }
    }
}

/// One window of the app: a WKWebView on a core's page, which keeps the page's links, file pickers, dialogs and
/// downloads working as they do in a browser.
final class BrowserWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    /// Where a new window goes.
    enum Place {
        /// Where the person left the app's first window last time.
        case remembered
        /// Below and to the right of another window.
        case after(NSWindow)
        /// In the middle of the screen, remembering nothing.
        case centred
    }

    let window: NSWindow
    let webView: WKWebView
    private let opened: (URL) -> Void
    private let closed: (BrowserWindow) -> Void
    private var titled: NSKeyValueObservation?
    private var tinted: NSKeyValueObservation?

    init(configuration: WKWebViewConfiguration, place: Place, opened: @escaping (URL) -> Void, closed: @escaping (BrowserWindow) -> Void) {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(1440, visible.width * 0.92), height: min(900, visible.height * 0.92))
        window = NSWindow(
            contentRect: NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        webView = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        self.opened = opened
        self.closed = closed
        super.init()
        window.title = "TeaIDE"
        window.minSize = NSSize(width: 800, height: 560)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0x16 / 255, green: 0x16 / 255, blue: 0x16 / 255, alpha: 1)
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.delegate = self
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        webView.underPageBackgroundColor = window.backgroundColor
        webView.navigationDelegate = self
        webView.uiDelegate = self
        #if DEBUG
            if #available(macOS 13.3, *) { webView.isInspectable = true }
        #endif
        window.contentView = webView
        switch place {
        case .remembered: window.setFrameAutosaveName("TeaIDE")
        case .after(let earlier): window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: earlier.frame.minX, y: earlier.frame.maxY)))
        case .centred: break
        }
        titled = webView.observe(\.title, options: [.new]) { [weak self] view, _ in
            self?.window.title = view.title.flatMap { $0.isEmpty ? nil : $0 } ?? "TeaIDE"
        }
        tinted = webView.observe(\.themeColor, options: [.new]) { [weak self] view, _ in
            guard let self, let ground = view.themeColor?.usingColorSpace(.sRGB) else { return }
            self.window.appearance = NSAppearance(named: ground.brightnessComponent > 0.5 ? .aqua : .darkAqua)
            self.window.backgroundColor = ground
            view.underPageBackgroundColor = ground
        }
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(webView)
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    func say(_ title: String, _ detail: String) {
        let escaped = { (text: String) in text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        webView.loadHTMLString(
            """
            <!doctype html><meta charset="utf-8"><title>TeaIDE</title>
            <style>html{background:#161616;color:#f4f4f4;font:14px/1.45 -apple-system,"IBM Plex Sans",sans-serif}
            body{margin:0;display:grid;place-items:center;min-height:100vh}main{max-width:36rem;padding:0 1rem}
            h1{font-size:20px;font-weight:400;margin:0 0 .75rem}p{color:#c6c6c6;margin:0;white-space:pre-wrap;overflow-wrap:anywhere}</style>
            <main><h1>\(escaped(title))</h1><p>\(escaped(detail))</p></main>
            """, baseURL: nil)
    }

    func windowWillClose(_ notification: Notification) {
        titled = nil
        tinted = nil
        closed(self)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard !action.shouldPerformDownload else { return decisionHandler(.download) }
        guard action.targetFrame?.isMainFrame == .some(true), let url = action.request.url else { return decisionHandler(.allow) }
        switch Destination(url) {
        case .here: decisionHandler(.allow)
        case .elsewhere:
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        switch ((error as NSError).domain, (error as NSError).code) {
        case (NSURLErrorDomain, NSURLErrorCancelled), ("WebKitErrorDomain", 102): return
        default: break
        }
        let failed = (error as NSError).userInfo[NSURLErrorFailingURLStringErrorKey] as? String ?? "the page"
        say("TeaIDE could not reach \(failed.replacingOccurrences(of: #"token=[0-9a-f]+"#, with: "token=…", options: .regularExpression))", "\(error.localizedDescription)\nIts core may have stopped. The logs are in ~/.teaide/logs.")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = action.request.url else { return nil }
        switch Destination(url) {
        case .here: opened(url)
        case .elsewhere: NSWorkspace.shared.open(url)
        }
        return nil
    }

    func webViewDidClose(_ webView: WKWebView) {
        window.close()
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.beginSheetModal(for: window) { answer in completionHandler(answer == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { answer in completionHandler(answer == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = prompt
        let field = NSTextField(string: defaultText ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { answer in completionHandler(answer == .alertFirstButtonReturn ? field.stringValue : nil) }
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let name = suggestedFilename as NSString
        let free = (1...999).lazy.map { copy in
            folder.appendingPathComponent(copy == 1 ? suggestedFilename : "\(name.deletingPathExtension) \(copy)" + (name.pathExtension.isEmpty ? "" : ".\(name.pathExtension)"))
        }.first { !FileManager.default.fileExists(atPath: $0.path) }
        completionHandler(free)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        NSSound.beep()
    }
}
