import AppKit
import WebKit

/// The app: one core for the start screen, windows on it and on the projects it opens, and a quit that stops the core
/// and, when it runs this app's build, the daemon the start screen started.
final class App: NSObject, NSApplicationDelegate {
    /// What the app was opened to do.
    enum Purpose {
        case work
        case attached(URL)
        case smoke(open: URL?)
    }

    /// The start screen's core, and what it runs with.
    struct Started {
        let core: Core
        let installation: Installation
        let environment: Environment
    }

    /// Where the start screen's core is.
    enum Phase {
        /// The login shell's environment is being read.
        case resolving
        /// The core could not be started at all.
        case unstarted
        /// The core runs and has not printed its address yet.
        case starting(Started)
        case serving(Started, Address)
        /// The core ended, or printed no address in time; the daemon it started may still run.
        case broken(Started)
        case stopping
    }

    let purpose: Purpose
    let version: String
    private var phase = Phase.resolving
    private var windows: [BrowserWindow] = []
    private var build: String?
    private var signals: [DispatchSourceSignal] = []
    private var status: Int32 = 0
    private let recorder = Smoke.Recorder()
    private lazy var configuration: WKWebViewConfiguration = {
        UserDefaults.standard.register(defaults: [
            "WebAutomaticSpellingCorrectionEnabled": false, "WebAutomaticTextReplacementEnabled": false,
            "WebAutomaticQuoteSubstitutionEnabled": false, "WebAutomaticDashSubstitutionEnabled": false,
        ])
        let configuration = WKWebViewConfiguration()
        configuration.applicationNameForUserAgent = "TeaIDE/\(version)"
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        switch purpose {
        case .work, .attached: configuration.websiteDataStore = .default()
        case .smoke:
            configuration.websiteDataStore = .nonPersistent()
            configuration.userContentController.addUserScript(WKUserScript(source: Smoke.Recorder.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            configuration.userContentController.add(recorder, name: "teaide")
        }
        return configuration
    }()
    private var zoom: CGFloat {
        get { CGFloat(UserDefaults.standard.object(forKey: "pageZoom") as? Double ?? 1) }
        set {
            UserDefaults.standard.set(Double(newValue), forKey: "pageZoom")
            windows.forEach { $0.webView.pageZoom = newValue }
        }
    }

    init(purpose: Purpose, version: String) {
        self.purpose = purpose
        self.version = version
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = {
            let bar = NSMenu()
            let submenu = { (title: String, items: [NSMenuItem]) -> NSMenu in
                let menu = NSMenu(title: title)
                items.forEach(menu.addItem)
                let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                holder.submenu = menu
                bar.addItem(holder)
                return menu
            }
            let item = { (title: String, action: Selector?, key: String, modifiers: NSEvent.ModifierFlags) -> NSMenuItem in
                let made = NSMenuItem(title: title, action: action, keyEquivalent: key)
                made.keyEquivalentModifierMask = modifiers
                return made
            }
            let mine = { (made: NSMenuItem) -> NSMenuItem in
                made.target = self
                return made
            }
            _ = submenu("TeaIDE", [
                mine(item("About TeaIDE", #selector(about), "", [])),
                .separator(),
                item("Hide TeaIDE", #selector(NSApplication.hide(_:)), "h", [.command]),
                item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                item("Show All", #selector(NSApplication.unhideAllApplications(_:)), "", []),
                .separator(),
                item("Quit TeaIDE", #selector(NSApplication.terminate(_:)), "q", [.command]),
            ])
            _ = submenu("File", [
                mine(item("New Window", #selector(newWindow), "", [])),
                .separator(),
                item("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command]),
            ])
            _ = submenu("Edit", [
                item("Undo", Selector(("undo:")), "z", [.command]),
                item("Redo", Selector(("redo:")), "z", [.command, .shift]),
                .separator(),
                item("Cut", #selector(NSText.cut(_:)), "x", [.command]),
                item("Copy", #selector(NSText.copy(_:)), "c", [.command]),
                item("Paste", #selector(NSText.paste(_:)), "v", [.command]),
                item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
                item("Delete", #selector(NSText.delete(_:)), "", []),
                item("Select All", #selector(NSText.selectAll(_:)), "a", [.command]),
            ])
            _ = submenu("View", [
                item("Reload Page", #selector(WKWebView.reload(_:)), "r", [.command]),
                .separator(),
                mine(item("Actual Size", #selector(actualSize), "0", [.command])),
                mine(item("Zoom In", #selector(zoomIn), "+", [.command])),
                mine(item("Zoom Out", #selector(zoomOut), "-", [.command])),
                .separator(),
                item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
            ])
            NSApp.windowsMenu = submenu("Window", [
                item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", [.command]),
                item("Zoom", #selector(NSWindow.performZoom(_:)), "", []),
                .separator(),
                item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), "", []),
            ])
            return bar
        }()
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0) }
            source.resume()
            signals.append(source)
        }
        if case .attached(let address) = purpose {
            phase = .unstarted
            open(address)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let first = open(nil)
        first.say("Starting TeaIDE…", "")
        if case .smoke = purpose { NSApp.activate(ignoringOtherApps: true) }
        DispatchQueue.global().async {
            let environment = Environment.resolve(.current())
            DispatchQueue.main.async { self.start(environment, in: first) }
        }
    }

    private func start(_ environment: Environment, in first: BrowserWindow) {
        guard case .resolving = phase else { return }
        let installation = Installation.of(Bundle.main, environment: environment)
        let core = Core.start(
            installation, environment: environment,
            ended: { [weak self] status in self?.ended(status) },
            outcome: { [weak self] outcome in self?.started(outcome, in: first) })
        guard let core = core else {
            phase = .unstarted
            first.say("TeaIDE could not start", "Its core at \(installation.core.path) did not start. The log: \(installation.log.path)")
            if case .smoke = purpose { smokeUnstarted("the core at \(installation.core.path) did not start") }
            return
        }
        let started = Started(core: core, installation: installation, environment: environment)
        phase = .starting(started)
        DispatchQueue.global().async {
            let own = Daemon.build(installation, environment: environment)
            let found = Daemon.find(installation, environment: environment)
            DispatchQueue.main.async {
                self.build = own
                guard case .work = self.purpose, case .running(let theirs, let version, let pid) = found, let own = own, theirs != own else { return }
                self.offerToStop(daemon: pid, version: version, started)
            }
        }
    }

    private func started(_ outcome: Core.Outcome, in first: BrowserWindow) {
        switch (outcome, phase) {
        case (.serving(let address), .starting(let started)):
            phase = .serving(started, address)
            first.load(address.url)
            if case .smoke(let open) = purpose {
                Smoke.run(first, address: address, core: started.core.pid, version: version, open: open, recorder: recorder) { [weak self] verdict in self?.finish(verdict) }
            }
        case (.failed(let why), .starting(let started)):
            phase = .broken(started)
            first.say("TeaIDE could not start", why.prefix(1).uppercased() + why.dropFirst() + ".")
            if case .smoke = purpose { smokeUnstarted(why) }
        case (_, .resolving), (_, .unstarted), (_, .serving), (_, .broken), (_, .stopping): break
        }
    }

    private func ended(_ status: Int32) {
        guard case .serving(let started, let address) = phase else { return }
        phase = .broken(started)
        for shown in windows where shown.webView.url?.port == address.port {
            shown.say("TeaIDE's start screen stopped", "Its core ended (status \(status)). Quit TeaIDE and open it again. The log: \(started.installation.log.path)")
        }
    }

    private func offerToStop(daemon pid: Int, version: String, _ started: Started) {
        guard let shown = windows.first else { return }
        let alert = NSAlert()
        alert.messageText = "Another TeaIDE runs this Mac's projects"
        alert.informativeText = "A daemon of another build (version \(version), process \(pid)) is running. Projects you open here would run on that build, not on TeaIDE \(self.version). Stop it and the projects it runs, so they run on this app?"
        alert.addButton(withTitle: "Stop It")
        alert.addButton(withTitle: "Keep It")
        alert.beginSheetModal(for: shown.window) { answer in
            guard answer == .alertFirstButtonReturn else { return }
            started.installation.note("the person stopped the daemon \(pid) of another build")
            DispatchQueue.global().async { _ = started.installation.run(["daemon", "stop"], environment: started.environment) }
        }
    }

    private func finish(_ verdict: Smoke.Verdict) {
        switch verdict {
        case .passed: status = 0
        case .failed: status = 1
        }
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }

    private func smokeUnstarted(_ why: String) {
        let row: [String: Any] = ["name": "the core starts", "ok": false, "detail": why]
        if let data = try? JSONSerialization.data(withJSONObject: ["ok": false, "checks": [row]] as [String: Any]), let line = String(data: data, encoding: .utf8) {
            print(line)
            fflush(stdout)
        }
        finish(.failed)
    }

    @discardableResult
    private func open(_ url: URL?) -> BrowserWindow {
        let made = BrowserWindow(
            configuration: configuration,
            place: {
                switch (purpose, windows.last) {
                case (_, .some(let last)): return .after(last.window)
                case (.work, .none), (.attached, .none): return .remembered
                case (.smoke, .none): return .centred
                }
            }(),
            opened: { [weak self] url in self?.open(url) },
            closed: { [weak self] gone in self?.windows.removeAll { $0 === gone } })
        made.webView.pageZoom = zoom
        windows.append(made)
        made.show()
        url.map(made.load)
        return made
    }

    @objc private func about() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "TeaIDE",
            .applicationVersion: version,
            .version: "",
            .credits: NSAttributedString(string: "Agents write the code; you review it.", attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: 11)]),
        ])
    }

    @objc private func newWindow() {
        if case .attached(let address) = purpose {
            open(address)
            return
        }
        guard case .serving(_, let address) = phase else { return NSSound.beep() }
        open(address.url)
    }

    @objc private func actualSize() { zoom = 1 }
    @objc private func zoomIn() { zoom = min(3, zoom + 0.1) }
    @objc private func zoomOut() { zoom = max(0.5, zoom - 0.1) }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) { exit(status) }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        switch phase {
        case .stopping: return .terminateLater
        case .resolving, .unstarted: return .terminateNow
        case .starting(let started), .serving(let started, _), .broken(let started):
            phase = .stopping
            windows.forEach { $0.window.orderOut(nil) }
            let build = self.build
            DispatchQueue.global().async {
                started.core.stop()
                Daemon.stopIfOurs(started.installation, environment: started.environment, build: build)
                DispatchQueue.main.async { NSApp.reply(toApplicationShouldTerminate: true) }
            }
            return .terminateLater
        }
    }
}
