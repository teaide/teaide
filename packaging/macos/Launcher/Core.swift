import Darwin
import Foundation

/// The address a core prints first: its page on loopback, with the token that opens it.
struct Address {
    let url: URL
    let port: Int

    static func parse(_ line: String) -> Address? {
        let pattern = try! NSRegularExpression(pattern: #"^TeaIDE: (http://127\.0\.0\.1:([0-9]{1,5})/\?token=[0-9a-f]+(?:&[A-Za-z0-9_=&-]*)?)$"#)
        return pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)).flatMap { found in
            Range(found.range(at: 1), in: line).flatMap { URL(string: String(line[$0])) }.flatMap { url in
                Range(found.range(at: 2), in: line).flatMap { Int(line[$0]) }.flatMap { port in (1...65535).contains(port) ? Address(url: url, port: port) : nil }
            }
        }
    }
}

/// The app's parts the launcher runs: the core, and the log it and the core write.
struct Installation {
    let core: URL
    let log: URL

    static func of(_ bundle: Bundle, environment: Environment) -> Installation {
        let logs = environment.teaideHome.appendingPathComponent("logs")
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return Installation(core: bundle.bundleURL.appendingPathComponent("Contents/Helpers/teaide"), log: logs.appendingPathComponent("app.log"))
    }

    func note(_ line: String) {
        let stamped = Data("\(ISO8601DateFormatter().string(from: Date())) launcher: \(line)\n".utf8)
        guard let handle = try? FileHandle(forWritingTo: log) else {
            FileManager.default.createFile(atPath: log.path, contents: stamped, attributes: [.posixPermissions: 0o600])
            return
        }
        handle.seekToEndOfFile()
        handle.write(stamped)
        try? handle.close()
    }

    func run(_ arguments: [String], environment: Environment) -> Data? {
        let process = Process()
        process.executableURL = core
        process.arguments = arguments
        process.environment = environment.variables
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }
}

/// This machine's daemon as the launcher finds it: none, or one with the build it runs.
enum Daemon {
    case absent
    case running(build: String, version: String, pid: Int)

    static func find(_ installation: Installation, environment: Environment) -> Daemon {
        guard let data = installation.run(["daemon", "status"], environment: environment),
              let status = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pid = status["pid"] as? Int
        else { return .absent }
        return .running(build: status["build"] as? String ?? "", version: status["version"] as? String ?? "an older version", pid: pid)
    }

    static func build(_ installation: Installation, environment: Environment) -> String? {
        installation.run(["version", "--json"], environment: environment)
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            .flatMap { $0["build"] as? String }
    }

    static func stopIfOurs(_ installation: Installation, environment: Environment, build known: String?) {
        guard case .running(let theirs, _, let pid) = find(installation, environment: environment),
              let own = known ?? build(installation, environment: environment), theirs == own
        else { return }
        installation.note("stopping the daemon \(pid), which runs this app's build, and the projects it runs")
        _ = installation.run(["daemon", "stop"], environment: environment)
    }
}

/// The launcher's core: `teaide core` with no folder, the start screen, in a process group of its own.
final class Core {
    /// What became of the core's start.
    enum Outcome {
        case serving(Address)
        case failed(String)
    }

    let pid: pid_t
    private let installation: Installation
    private let exit: DispatchSourceProcess
    private let gone: DispatchSemaphore

    private init(pid: pid_t, installation: Installation, exit: DispatchSourceProcess, gone: DispatchSemaphore) {
        self.pid = pid
        self.installation = installation
        self.exit = exit
        self.gone = gone
    }

    static func start(_ installation: Installation, environment: Environment, ended: @escaping (Int32) -> Void, outcome: @escaping (Outcome) -> Void) -> Core? {
        let record = environment.teaideHome.appendingPathComponent("app-core.pid")
        try? FileManager.default.createDirectory(at: environment.teaideHome, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let text = try? String(contentsOf: record, encoding: .utf8), let left = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            var path = [CChar](repeating: 0, count: 4096)
            if proc_pidpath(left, &path, UInt32(path.count)) > 0, String(cString: path) == installation.core.resolvingSymlinksInPath().path {
                installation.note("stopping the core \(left) an earlier launch left running")
                kill(-left, SIGTERM)
            }
        }
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return nil }
        let log = open(installation.log.path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, fds[1], 1)
        posix_spawn_file_actions_adddup2(&actions, log >= 0 ? log : fds[1], 2)
        posix_spawn_file_actions_addchdir_np(&actions, environment.home)
        var every = sigset_t()
        var none = sigset_t()
        sigfillset(&every)
        sigemptyset(&none)
        posix_spawnattr_setsigdefault(&attributes, &every)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        posix_spawnattr_setpgroup(&attributes, 0)
        let argv: [UnsafeMutablePointer<CChar>?] = ([installation.core.path, "core"] as [String]).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = environment.block.map { strdup($0) } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var pid: pid_t = 0
        let spawned = posix_spawn(&pid, installation.core.path, &actions, &attributes, argv, envp)
        close(fds[1])
        if log >= 0 { close(log) }
        guard spawned == 0 else {
            close(fds[0])
            installation.note("the core did not start: \(String(cString: strerror(spawned)))")
            return nil
        }
        try? "\(pid)\n".write(to: record, atomically: true, encoding: .utf8)
        installation.note("started the core \(pid) with the environment of \(environment.source.said)")
        var waiting: ((Outcome) -> Void)? = outcome
        let settle = { (settled: Outcome) in
            DispatchQueue.main.async {
                waiting?(settled)
                waiting = nil
            }
        }
        let gone = DispatchSemaphore(value: 0)
        let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: DispatchQueue(label: "teaide.core.exit"))
        exit.setEventHandler {
            var status: Int32 = 0
            waitpid(pid, &status, 0)
            exit.cancel()
            try? FileManager.default.removeItem(at: record)
            installation.note("the core \(pid) ended with status \(status)")
            gone.signal()
            settle(.failed("the core ended (status \(status)) before it printed its address; see \(installation.log.path)"))
            DispatchQueue.main.async { ended(status) }
        }
        exit.resume()
        let reader = FileHandle(fileDescriptor: fds[0], closeOnDealloc: true)
        DispatchQueue.global().async {
            var unread = Data()
            while true {
                let chunk = reader.availableData
                guard !chunk.isEmpty else { return }
                unread.append(chunk)
                while let newline = unread.firstIndex(of: 10) {
                    let line = String(decoding: unread[unread.startIndex..<newline], as: UTF8.self)
                    unread = unread.subdata(in: unread.index(after: newline)..<unread.endIndex)
                    if let address = Address.parse(line) { settle(.serving(address)) }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { settle(.failed("the core printed no address in 60 s; see \(installation.log.path)")) }
        return Core(pid: pid, installation: installation, exit: exit, gone: gone)
    }

    func stop() {
        kill(-pid, SIGTERM)
        if gone.wait(timeout: .now() + 3) == .timedOut {
            installation.note("the core \(pid) did not stop in 3 s; killing it")
            kill(-pid, SIGKILL)
            _ = gone.wait(timeout: .now() + 2)
        }
        gone.signal()
    }
}
