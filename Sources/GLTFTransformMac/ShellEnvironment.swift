import Foundation

struct DiscoveredToolchain: Sendable {
    let gltfTransformPath: String?
    let gltfTransformVersion: String?
    let nodePath: String?
    let nodeMajorVersion: Int?
    let npmPath: String?
    let brewPath: String?
    let managedByApp: Bool
    let effectivePATH: String
}

enum ShellEnvironment {
    static let appSupportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("GLTFTransformStudio", isDirectory: true)
    }()

    static var appManagedNpmPrefix: URL {
        appSupportDirectory.appendingPathComponent("npm-global", isDirectory: true)
    }

    static var appManagedNodeDir: URL {
        appSupportDirectory.appendingPathComponent("node", isDirectory: true)
    }

    static func candidateSearchDirectories() -> [String] {
        let home = NSHomeDirectory()
        var dirs: [String] = []

        // 1. App-managed binaries first or checked alongside system binaries
        dirs.append(appManagedNpmPrefix.appendingPathComponent("bin").path)
        dirs.append(appManagedNpmPrefix.appendingPathComponent("node_modules/.bin").path)
        dirs.append(appManagedNodeDir.appendingPathComponent("bin").path)

        // 2. Standard Apple Silicon & Intel Homebrew / official pkg paths
        dirs.append(contentsOf: [
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/local/sbin",
            "\(home)/.npm-global/bin",
            "\(home)/.volta/bin",
            "\(home)/.asdf/shims",
            "\(home)/.local/share/mise/shims",
            "\(home)/.local/bin"
        ])

        // 3. nvm node versions (newest first)
        let nvmDir = "\(home)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmDir) {
            for version in versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                dirs.append("\(nvmDir)/\(version)/bin")
            }
        }

        // 4. fnm node versions
        let fnmRoots = [
            "\(home)/.fnm/node-versions",
            "\(home)/Library/Application Support/fnm/node-versions"
        ]
        for root in fnmRoots {
            if let versions = try? FileManager.default.contentsOfDirectory(atPath: root) {
                for version in versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                    dirs.append("\(root)/\(version)/installation/bin")
                }
            }
        }

        // 5. System defaults & current process PATH
        if let currentPath = ProcessInfo.processInfo.environment["PATH"] {
            dirs.append(contentsOf: currentPath.split(separator: ":").map(String.init))
        }
        dirs.append(contentsOf: ["/usr/bin", "/bin", "/usr/sbin", "/sbin"])

        // Deduplicate preserving order
        var seen = Set<String>()
        return dirs.filter { dir in
            guard !dir.isEmpty else { return false }
            return seen.insert(dir).inserted
        }
    }

    static func findExecutable(named name: String, in directories: [String]) -> String? {
        let fm = FileManager.default
        for dir in directories {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    static func findAllExecutables(named name: String, in directories: [String]) -> [String] {
        let fm = FileManager.default
        var results: [String] = []
        var seenResolved = Set<String>()
        for dir in directories {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate) {
                let resolved = (candidate as NSString).resolvingSymlinksInPath
                if seenResolved.insert(resolved).inserted {
                    results.append(candidate)
                }
            }
        }
        return results
    }

    static func buildEffectivePATH(extraDirs: [String] = []) -> String {
        var dirs = extraDirs + candidateSearchDirectories()
        var seen = Set<String>()
        dirs = dirs.filter { !$0.isEmpty && seen.insert($0).inserted }
        return dirs.joined(separator: ":")
    }

    static func discoverToolchain(customBinaryPath: String? = nil) async -> DiscoveredToolchain {
        let dirs = candidateSearchDirectories()

        // Prefer system/user node >= 20, or fallback to any node found
        let nodeCandidates = findAllExecutables(named: "node", in: dirs)
        var chosenNode: String?
        var chosenNodeMajor: Int?

        for node in nodeCandidates {
            if let major = await queryNodeMajorVersion(nodePath: node) {
                if chosenNode == nil {
                    chosenNode = node
                    chosenNodeMajor = major
                }
                if major >= 20 {
                    chosenNode = node
                    chosenNodeMajor = major
                    break
                }
            }
        }

        let npmCandidates = findAllExecutables(named: "npm", in: dirs)
        let chosenNpm: String? = {
            if let chosenNode {
                let nodeDir = (chosenNode as NSString).deletingLastPathComponent
                let siblingNpm = (nodeDir as NSString).appendingPathComponent("npm")
                if FileManager.default.isExecutableFile(atPath: siblingNpm) {
                    return siblingNpm
                }
            }
            return npmCandidates.first
        }()

        let brewPath = findExecutable(named: "brew", in: dirs)

        // Discover gltf-transform: custom path -> app-managed -> system
        var gltfCandidates: [String] = []
        if let customBinaryPath, !customBinaryPath.isEmpty,
           FileManager.default.isExecutableFile(atPath: customBinaryPath) {
            gltfCandidates.append(customBinaryPath)
        }
        gltfCandidates.append(contentsOf: findAllExecutables(named: "gltf-transform", in: dirs))

        let nodeDirForEnv = chosenNode.map { ($0 as NSString).deletingLastPathComponent }
        let pathWithChosenNode = buildEffectivePATH(extraDirs: nodeDirForEnv.map { [$0] } ?? [])

        for binary in gltfCandidates {
            if let version = await queryGltfTransformVersion(binaryPath: binary, pathEnv: pathWithChosenNode) {
                let managed = binary.hasPrefix(appSupportDirectory.path)
                return DiscoveredToolchain(
                    gltfTransformPath: binary,
                    gltfTransformVersion: version,
                    nodePath: chosenNode,
                    nodeMajorVersion: chosenNodeMajor,
                    npmPath: chosenNpm,
                    brewPath: brewPath,
                    managedByApp: managed,
                    effectivePATH: pathWithChosenNode
                )
            }
        }

        return DiscoveredToolchain(
            gltfTransformPath: nil,
            gltfTransformVersion: nil,
            nodePath: chosenNode,
            nodeMajorVersion: chosenNodeMajor,
            npmPath: chosenNpm,
            brewPath: brewPath,
            managedByApp: false,
            effectivePATH: pathWithChosenNode
        )
    }

    static func queryNodeMajorVersion(nodePath: String) async -> Int? {
        let result = await runSimpleCommand(
            executable: nodePath,
            arguments: ["-v"],
            pathEnv: buildEffectivePATH()
        )
        guard result.exitCode == 0 else { return nil }
        let trimmed = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "v", with: "")
        guard let majorStr = trimmed.split(separator: ".").first,
              let major = Int(majorStr) else {
            return nil
        }
        return major
    }

    static func queryGltfTransformVersion(binaryPath: String, pathEnv: String) async -> String? {
        let result = await runSimpleCommand(
            executable: binaryPath,
            arguments: ["--version"],
            pathEnv: pathEnv
        )
        guard result.exitCode == 0 else { return nil }
        let version = result.output
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .last?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let version, !version.isEmpty else { return nil }
        return version
    }

    static func runSimpleCommand(
        executable: String,
        arguments: [String],
        pathEnv: String,
        workingDirectory: String? = nil
    ) async -> (exitCode: Int32, output: String) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                if let workingDirectory {
                    process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
                }

                var env = ProcessInfo.processInfo.environment
                env["PATH"] = pathEnv
                env["NO_COLOR"] = "1"
                process.environment = env

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                do {
                    try process.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    continuation.resume(returning: (process.terminationStatus, text))
                } catch {
                    continuation.resume(returning: (-1, error.localizedDescription))
                }
            }
        }
    }

    static func runStreamingCommand(
        executable: String,
        arguments: [String],
        pathEnv: String,
        workingDirectory: String? = nil,
        onProcessStart: (@Sendable (Process) -> Void)? = nil,
        onOutputLine: @escaping @Sendable (String) -> Void
    ) async -> Int32 {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                if let workingDirectory {
                    process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
                }

                var env = ProcessInfo.processInfo.environment
                env["PATH"] = pathEnv
                env["NO_COLOR"] = "1"
                env["FORCE_COLOR"] = "0"
                env["npm_config_color"] = "false"
                process.environment = env

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                let bufferLock = NSLock()
                var buffer = Data()

                pipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty { return }
                    bufferLock.lock()
                    buffer.append(chunk)
                    while let range = buffer.firstRange(of: Data([0x0A])) ?? buffer.firstRange(of: Data([0x0D])) {
                        let lineData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                        buffer.removeSubrange(buffer.startIndex...range.lowerBound)
                        if let line = String(data: lineData, encoding: .utf8) {
                            let cleaned = stripANSI(line).trimmingCharacters(in: .newlines)
                            if !cleaned.isEmpty {
                                onOutputLine(cleaned)
                            }
                        }
                    }
                    bufferLock.unlock()
                }

                process.terminationHandler = { proc in
                    pipe.fileHandleForReading.readabilityHandler = nil
                    let remaining = pipe.fileHandleForReading.readDataToEndOfFile()
                    bufferLock.lock()
                    if !remaining.isEmpty {
                        buffer.append(remaining)
                    }
                    if let tail = String(data: buffer, encoding: .utf8) {
                        for line in tail.components(separatedBy: .newlines) {
                            let cleaned = stripANSI(line).trimmingCharacters(in: .whitespacesAndNewlines)
                            if !cleaned.isEmpty {
                                onOutputLine(cleaned)
                            }
                        }
                    }
                    bufferLock.unlock()
                    continuation.resume(returning: proc.terminationStatus)
                }

                do {
                    try process.run()
                    onProcessStart?(process)
                } catch {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    onOutputLine("启动进程失败: \(error.localizedDescription)")
                    continuation.resume(returning: -1)
                }
            }
        }
    }

    static func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(
            of: "\u{1B}\\[[0-9;]*[A-Za-z]",
            with: "",
            options: .regularExpression
        )
    }
}
