import AppKit
import WebKit

/// The app checking itself for the smoke test: the start screen draws with its version and no page errors, a folder
/// opens in the same window on the Agents canvas, the IDE's shortcuts reach the page while the menus take none of
/// them, and then it quits the way ⌘Q does. It prints one JSON line.
enum Smoke {
    /// How the checks went.
    enum Verdict {
        case passed
        case failed
    }

    /// How one check went, with what it saw.
    enum Outcome {
        case passed(String)
        case failed(String)
    }

    /// What the page reported that went wrong: uncaught errors but ResizeObserver's loop notice (which Chrome does
    /// not report either), unhandled rejections, and console errors.
    final class Recorder: NSObject, WKScriptMessageHandler {
        private(set) var said: [String] = []

        static let script = """
            (() => {
              const tell = (kind, text) => window.webkit.messageHandlers.teaide.postMessage(kind + ": " + String(text).slice(0, 500));
              window.addEventListener("error", (event) => /^ResizeObserver loop/.test(event.message) || tell("error", `${event.message} ${event.filename ?? ""}:${event.lineno ?? ""}`));
              window.addEventListener("unhandledrejection", (event) => tell("rejection", event.reason?.stack ?? event.reason));
              const original = console.error.bind(console);
              console.error = (...parts) => { tell("console", parts.map(String).join(" ")); original(...parts); };
              window.__teaideKeys = [];
              window.addEventListener("keydown", (event) => { if (event.metaKey) window.__teaideKeys.push(event.code); }, true);
            })();
            """

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            said.append("\(message.frameInfo.request.url?.path ?? "") \(message.body)")
        }
    }

    static func run(_ shown: BrowserWindow, address: Address, core: pid_t, version: String, open: URL?, recorder: Recorder, done: @escaping (Verdict) -> Void) {
        Task { @MainActor in
            var checks: [(String, Outcome)] = []
            let view = shown.webView
            let ask = { (body: String) async -> String? in
                switch try? await view.callAsyncJavaScript(body, arguments: [:], in: nil, contentWorld: .page) {
                case .some(let text as String) where !text.isEmpty: return text
                case .some(let number as NSNumber): return number.stringValue
                default: return nil
                }
            }
            let wait = { (body: String, seconds: Double) async -> String? in
                let deadline = Date().addingTimeInterval(seconds)
                while Date() < deadline {
                    if let found = await ask(body) { return found }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
                return nil
            }
            let path = shown.window.isKeyWindow ? "NSApp.sendEvent, the key window's path" : "the window's performKeyEquivalent, as the app is not active"
            let press = { (characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags) async in
                for type in modifiers.isEmpty ? [NSEvent.EventType.keyDown, .keyUp] : [.keyDown] {
                    let event = NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: shown.window.windowNumber,
                        context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
                    switch (shown.window.isKeyWindow, modifiers.isEmpty) {
                    case (true, _): NSApp.sendEvent(event)
                    case (false, false): _ = shown.window.performKeyEquivalent(with: event)
                    case (false, true): shown.window.sendEvent(event)
                    }
                }
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            let escape = { await press("\u{1b}", 53, []) }
            let shortcuts: [(label: String, characters: String, code: UInt16, page: String)] = [
                ("⌘1", "1", 18, "Digit1"), ("⌘2", "2", 19, "Digit2"), ("⌘E", "e", 14, "KeyE"), ("⌘J", "j", 38, "KeyJ"),
                ("⌘K", "k", 40, "KeyK"), ("⌘P", "p", 35, "KeyP"), ("⌘N", "n", 45, "KeyN"), ("⌘/", "/", 44, "Slash"),
            ]
            let shortcut = { (label: String) async in
                guard let found = shortcuts.first(where: { $0.label == label }) else { return }
                await press(found.characters, found.code, [.command])
            }

            let started = await wait("return document.querySelector('#start-prompt') ? document.querySelector('.sp-foot-version')?.textContent ?? '' : null", 60)
            checks.append(("the start screen draws its prompt", started.map { .passed("footer: \($0)") } ?? .failed("no #start-prompt in 60 s")))
            let footer = await wait("return document.querySelector('.sp-foot-version')?.textContent ?? null", 15)
            checks.append(("its footer says TeaIDE \(version)", footer == "TeaIDE \(version)" ? .passed(footer ?? "") : .failed(footer ?? "no .sp-foot-version")))

            let items: [NSMenuItem] = {
                var all: [NSMenuItem] = []
                var pending = NSApp.mainMenu?.items ?? []
                while let item = pending.popLast() {
                    all.append(item)
                    pending.append(contentsOf: item.submenu?.items ?? [])
                }
                return all
            }()
            let taken = shortcuts.filter { key in
                items.contains { $0.keyEquivalent.lowercased() == key.characters && $0.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == .command }
            }
            checks.append(("the menus bind none of the IDE's shortcuts", taken.isEmpty ? .passed(shortcuts.map(\.label).joined(separator: " ")) : .failed("taken: " + taken.map(\.label).joined(separator: " "))))
            let wanted: [(String, Selector, String, NSEvent.ModifierFlags)] = [
                ("Quit", #selector(NSApplication.terminate(_:)), "q", .command), ("Close Window", #selector(NSWindow.performClose(_:)), "w", .command),
                ("Copy", #selector(NSText.copy(_:)), "c", .command), ("Paste", #selector(NSText.paste(_:)), "v", .command),
                ("Cut", #selector(NSText.cut(_:)), "x", .command), ("Select All", #selector(NSText.selectAll(_:)), "a", .command),
                ("Undo", Selector(("undo:")), "z", .command), ("Full screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
            ]
            let missing = wanted.filter { entry in
                !items.contains { $0.action == entry.1 && $0.keyEquivalent == entry.2 && $0.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == entry.3 }
            }
            checks.append(("⌘Q, ⌘W, the Edit menu and full screen are in the menus", missing.isEmpty ? .passed("") : .failed("missing: " + missing.map(\.0).joined(separator: ", "))))
            checks.append(("the window can go full screen", shown.window.collectionBehavior.contains(.fullScreenPrimary) ? .passed("") : .failed("no .fullScreenPrimary")))

            let projectPort: String? = await {
                guard let folder = open else { return nil }
                let chosen = try? await view.callAsyncJavaScript(
                    """
                    const field = document.getElementById("start-prompt");
                    const pause = () => new Promise((done) => setTimeout(done, 150));
                    field.focus();
                    field.value = parent + "/";
                    field.dispatchEvent(new Event("input", { bubbles: true }));
                    const titles = () => [...document.querySelectorAll(".sp-option .sp-option-title")].map((node) => node.textContent);
                    for (let tries = 0; tries < 200 && !titles().includes(name); tries++) await pause();
                    for (let tries = 0; tries < 30 && document.querySelector(".sp-option--active .sp-option-title")?.textContent !== name; tries++) {
                      field.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true }));
                      await pause();
                    }
                    const active = document.querySelector(".sp-option--active .sp-option-title")?.textContent ?? "";
                    if (active === name) field.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true }));
                    return active;
                    """,
                    arguments: ["parent": folder.deletingLastPathComponent().path, "name": folder.lastPathComponent], in: nil, contentWorld: .page)
                let canvas = await wait(
                    """
                    const field = document.querySelector('#canvas[data-view="start"] .sp-field');
                    return location.port !== "\(address.port)" && document.querySelector(".wb")?.dataset.layout === "Agents" && field && field.getBoundingClientRect().height > 0 ? location.port : null
                    """, 180)
                checks.append(("\(folder.lastPathComponent) opens in the same window, on the Agents canvas", canvas.map { .passed("port \($0), chosen \(chosen as? String ?? "")") } ?? .failed("chosen \(chosen as? String ?? "nothing"), at \(view.url?.path ?? "")")))
                return canvas
            }()

            _ = await ask("window.__teaideKeys = []; return ''")
            switch projectPort {
            case .some:
                for (label, name, state, wanted) in [
                    ("⌘2", "⌘2 shows Diff", "document.querySelector('.wb')?.dataset.layout", "Diff"),
                    ("⌘1", "⌘1 shows Agents", "document.querySelector('.wb')?.dataset.layout", "Agents"),
                    ("⌘E", "⌘E shows the code panel", "document.querySelector('.wb')?.dataset.code", "shown"),
                ] {
                    await shortcut(label)
                    let seen = await wait("return \(state) === '\(wanted)' ? '\(wanted)' : null", 10)
                    let now = await ask("return \(state) ?? ''") ?? ""
                    checks.append((name, seen.map { .passed($0) } ?? .failed("it is \(now)")))
                }
                for label in ["⌘J", "⌘/", "⌘N"] {
                    await shortcut(label)
                    await escape()
                }
            case .none:
                for label in ["⌘1", "⌘2", "⌘E", "⌘J", "⌘/", "⌘N"] {
                    await shortcut(label)
                    await escape()
                }
            }
            await shortcut("⌘K")
            let palette = await wait("return document.querySelector('#finder') ? 'open' : null", 10)
            checks.append(("⌘K opens the palette", palette.map { .passed($0) } ?? .failed("no #finder")))
            await escape()
            await shortcut("⌘P")
            await escape()
            let reached = await ask("return window.__teaideKeys.join(' ')") ?? ""
            let lost = shortcuts.filter { !reached.split(separator: " ").contains(Substring($0.page)) }
            checks.append(("the shortcuts reach the page (\(path))", lost.isEmpty ? .passed(reached) : .failed("lost: " + lost.map(\.label).joined(separator: " ") + "; reached: " + reached)))
            checks.append(("no page errors", recorder.said.isEmpty ? .passed("") : .failed(recorder.said.joined(separator: " | "))))

            let rows = checks.map { name, outcome -> [String: Any] in
                switch outcome {
                case .passed(let detail): return ["name": name, "ok": true, "detail": detail]
                case .failed(let detail): return ["name": name, "ok": false, "detail": detail]
                }
            }
            let verdict: Verdict = checks.allSatisfy { if case .passed = $0.1 { return true } else { return false } } ? .passed : .failed
            let report: [String: Any] = ["ok": { if case .passed = verdict { return true } else { return false } }(), "version": version, "core": Int(core), "checks": rows]
            if let data = try? JSONSerialization.data(withJSONObject: report), let line = String(data: data, encoding: .utf8) {
                print(line)
                fflush(stdout)
            }
            done(verdict)
        }
    }
}
