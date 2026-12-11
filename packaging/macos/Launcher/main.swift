import AppKit

/// What the launcher was started to do.
enum Run {
    /// The app: a window on the start screen.
    case app
    /// A window on a local TeaIDE core that is already running.
    case attach(URL)
    /// The app checking itself, then quitting: `--smoke [--open FOLDER]`.
    case smoke(open: URL?)
    /// No window: start the core as the app does, print its address, and stop it on SIGTERM or the end of stdin.
    case address
    /// Print the environment the core would get had launchd started the app.
    case environment

    static func parse(_ arguments: [String]) -> Run {
        switch arguments.first {
        case "--attach":
            guard arguments.count == 2, let url = URL(string: arguments[1]), url.scheme == "http", url.port != nil, case .here = Destination(url) else {
                FileHandle.standardError.write(Data("teaide: --attach requires a localhost HTTP address with a port\n".utf8))
                exit(2)
            }
            return .attach(url)
        case "--smoke": return .smoke(open: arguments.firstIndex(of: "--open").flatMap { at in arguments.indices.contains(at + 1) ? URL(fileURLWithPath: arguments[at + 1]) : nil })
        case "--address": return .address
        case "--environment": return .environment
        default: return .app
        }
    }
}

let launch = { (purpose: App.Purpose) in
    let delegate = App(purpose: purpose, version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0")
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.regular)
    NSApplication.shared.run()
}

switch Run.parse(Array(CommandLine.arguments.dropFirst())) {
case .app:
    launch(.work)
case .attach(let address):
    launch(.attached(address))
case .smoke(let open):
    launch(.smoke(open: open))
case .environment:
    let found = Environment.resolve(.launchd)
    let report: [String: Any] = ["source": found.source.said, "PATH": found.variables["PATH"] ?? "", "variables": found.variables.count]
    print(String(data: try! JSONSerialization.data(withJSONObject: report), encoding: .utf8)!)
case .address:
    let environment = Environment.resolve(.current())
    let installation = Installation.of(Bundle.main, environment: environment)
    var signals: [DispatchSourceSignal] = []
    var ending: (Int32) -> Void = { exit($0) }
    let core = Core.start(
        installation, environment: environment,
        ended: { status in ending(status == 0 ? 1 : status) },
        outcome: { outcome in
            switch outcome {
            case .serving(let address):
                print("TeaIDE: \(address.url.absoluteString)")
                fflush(stdout)
            case .failed(let why):
                FileHandle.standardError.write(Data("teaide: \(why)\n".utf8))
                ending(1)
            }
        })
    guard let core = core else {
        FileHandle.standardError.write(Data("teaide: the core at \(installation.core.path) did not start\n".utf8))
        exit(1)
    }
    print("core: \(core.pid)")
    fflush(stdout)
    ending = { status in
        ending = { _ in }
        DispatchQueue.global().async {
            core.stop()
            Daemon.stopIfOurs(installation, environment: environment, build: nil)
            exit(status)
        }
    }
    for number in [SIGTERM, SIGINT, SIGHUP] {
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler { ending(0) }
        source.resume()
        signals.append(source)
    }
    FileHandle.standardInput.readabilityHandler = { handle in
        guard handle.availableData.isEmpty else { return }
        handle.readabilityHandler = nil
        DispatchQueue.main.async { ending(0) }
    }
    dispatchMain()
}
