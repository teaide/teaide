import Foundation

/// The variables the core starts with: the person's login shell's when launchd started the app, so their PATH,
/// toolchains and keys reach the core as they do in a terminal; the caller's own when a process started it.
struct Environment {
    /// Who started the launcher.
    enum Starter {
        /// Finder, the Dock or `open`: an environment without the person's PATH.
        case launchd
        /// A terminal or a test, whose environment is passed on as it is.
        case process

        static func current() -> Starter { getppid() == 1 ? .launchd : .process }
    }

    /// Where the variables came from.
    enum Source {
        /// The person's login shell, by its path.
        case loginShell(String)
        /// The process that started the launcher.
        case caller
        /// The launcher's own with the usual tool folders added, because the shell gave nothing; why.
        case fallback(String)

        var said: String {
            switch self {
            case .loginShell(let shell): return "the login shell \(shell)"
            case .caller: return "the caller"
            case .fallback(let why): return "the launcher's own, because \(why)"
            }
        }
    }

    let variables: [String: String]
    let source: Source

    var home: String { variables["HOME"] ?? NSHomeDirectory() }

    var teaideHome: URL {
        URL(fileURLWithPath: variables["TEAIDE_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? (home as NSString).appendingPathComponent(".teaide"))
    }

    var block: [String] { variables.map { "\($0.key)=\($0.value)" } }

    static func resolve(_ starter: Starter, own: [String: String] = ProcessInfo.processInfo.environment) -> Environment {
        switch starter {
        case .process:
            return Environment(variables: own, source: .caller)
        case .launchd:
            enum Printed {
                case variables([String: String])
                case nothing(String)
            }
            let shell = own["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? String(cString: getpwuid(getuid()).pointee.pw_shell)
            let printed: Printed = {
                let marker = "__TEAIDE_ENVIRONMENT_\(UUID().uuidString)__"
                let process = Process()
                process.executableURL = URL(fileURLWithPath: shell)
                process.arguments = ["-l", "-i", "-c", "printf '%s' '\(marker)'; /usr/bin/env -0; printf '%s' '\(marker)'"]
                process.environment = own
                process.currentDirectoryURL = URL(fileURLWithPath: own["HOME"] ?? NSHomeDirectory())
                process.standardInput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                let output = Pipe()
                process.standardOutput = output
                do { try process.run() } catch { return .nothing("\(shell) did not start: \(error.localizedDescription)") }
                let read = DispatchSemaphore(value: 0)
                var data = Data()
                DispatchQueue.global().async {
                    data = output.fileHandleForReading.readDataToEndOfFile()
                    read.signal()
                }
                guard read.wait(timeout: .now() + 10) == .success else {
                    process.terminate()
                    return .nothing("\(shell) -l -i took more than 10 s")
                }
                process.waitUntilExit()
                let text = String(decoding: data, as: UTF8.self)
                guard let start = text.range(of: marker), let end = text.range(of: marker, options: .backwards), start.upperBound <= end.lowerBound else {
                    return .nothing("\(shell) -l -i printed no environment (exit \(process.terminationStatus))")
                }
                let pairs = text[start.upperBound..<end.lowerBound].split(separator: "\0").compactMap { entry -> (String, String)? in
                    entry.firstIndex(of: "=").map { (String(entry[..<$0]), String(entry[entry.index(after: $0)...])) }
                }
                return pairs.isEmpty ? .nothing("\(shell) -l -i printed an empty environment") : .variables(Dictionary(pairs, uniquingKeysWith: { _, last in last }))
            }()
            switch printed {
            case .variables(let found):
                var merged = own
                for (name, value) in found where !["_", "SHLVL", "PWD", "OLDPWD"].contains(name) { merged[name] = value }
                for (name, value) in own where name.hasPrefix("TEAIDE_") { merged[name] = value }
                return Environment(variables: merged, source: .loginShell(shell))
            case .nothing(let why):
                var widened = own
                let home = own["HOME"] ?? NSHomeDirectory()
                widened["PATH"] = [own["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin", "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", home + "/.local/bin"].joined(separator: ":")
                return Environment(variables: widened, source: .fallback(why))
            }
        }
    }
}
