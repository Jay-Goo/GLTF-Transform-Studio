import Foundation
import AppKit

@MainActor
final class EnvironmentManager: NSObject, ObservableObject {
    @Published private(set) var status: EnvironmentStatus = .idle
    @Published private(set) var installLogs: [String] = []
    @Published private(set) var toolchain: DiscoveredToolchain?
    @Published var customBinaryPath: String {
        didSet {
            UserDefaults.standard.set(customBinaryPath, forKey: Self.customBinaryKey)
        }
    }

    private static let customBinaryKey = "GLTFTransformStudio.CustomBinaryPath"

    private var activeTask: Task<Void, Never>?
    private var activeProcess: Process?
    private var activeDownloadTask: URLSessionDownloadTask?
    private var progressTickerTask: Task<Void, Never>?

    override init() {
        self.customBinaryPath = UserDefaults.standard.string(forKey: Self.customBinaryKey) ?? ""
        super.init()
    }

    func checkAndEnsureInstalled() {
        activeTask?.cancel()
        activeTask = Task { [weak self] in
            await self?.runStartupCheck(autoInstallIfMissing: true)
        }
    }

    func recheckOnly() {
        activeTask?.cancel()
        activeTask = Task { [weak self] in
            await self?.runStartupCheck(autoInstallIfMissing: false)
        }
    }

    func installOrUpdateInAppPrefix() {
        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            self.installLogs.removeAll()
            await self.performAutoInstall(forceAppManaged: true)
        }
    }

    func cancelActiveOperation() {
        activeProcess?.terminate()
        activeProcess = nil
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        progressTickerTask?.cancel()
        progressTickerTask = nil
        activeTask?.cancel()
        activeTask = nil
        appendLog("用户已取消安装操作。")
        status = .failed(message: "安装已取消，点击「重试安装」可继续。")
    }

    func chooseCustomBinary() {
        let panel = NSOpenPanel()
        panel.title = "选择 gltf-transform 可执行文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            customBinaryPath = url.path
            recheckOnly()
        }
    }

    func clearCustomBinary() {
        customBinaryPath = ""
        checkAndEnsureInstalled()
    }

    private func runStartupCheck(autoInstallIfMissing: Bool) async {
        installLogs.removeAll()
        status = .checking
        appendLog("正在检测运行环境 (\(CPUArchitecture.current.rawValue))...")

        let discovered = await ShellEnvironment.discoverToolchain(customBinaryPath: customBinaryPath)
        self.toolchain = discovered

        if let binary = discovered.gltfTransformPath, let version = discovered.gltfTransformVersion {
            let sourceLabel = discovered.managedByApp ? "应用内置环境" : "系统环境"
            appendLog("已检测到 gltf-transform v\(version) (\(sourceLabel): \(binary))")
            if let nodePath = discovered.nodePath, let major = discovered.nodeMajorVersion {
                appendLog("Node.js 运行时: v\(major) (\(nodePath))")
            }
            status = .ready(
                version: version,
                binaryPath: binary,
                nodePath: discovered.nodePath ?? "node",
                managedByApp: discovered.managedByApp
            )
            return
        }

        appendLog("未检测到可用的 gltf-transform。")
        if autoInstallIfMissing {
            await performAutoInstall(forceAppManaged: false)
        } else {
            status = .failed(message: "未检测到 gltf-transform，请点击「自动安装」。")
        }
    }

    private func performAutoInstall(forceAppManaged: Bool) async {
        let arch = CPUArchitecture.current
        appendLog("准备自动安装 gltf-transform (\(arch.rawValue))...")

        var discovered = await ShellEnvironment.discoverToolchain(customBinaryPath: customBinaryPath)
        self.toolchain = discovered

        // Step 1: Ensure Node.js >= 20 and npm exist
        var nodePath = discovered.nodePath
        var npmPath = discovered.npmPath
        let nodeMajor = discovered.nodeMajorVersion ?? 0

        if nodePath == nil || npmPath == nil || nodeMajor < 20 {
            appendLog("未检测到 Node.js >= 20 (当前: \(nodeMajor > 0 ? "v\(nodeMajor)" : "未安装"))，开始自动安装 Node.js...")
            let nodeInstalled = await installNodeJS(brewPath: discovered.brewPath, arch: arch)
            guard nodeInstalled, !Task.isCancelled else {
                if !Task.isCancelled {
                    status = .failed(message: "Node.js 自动安装失败，请检查网络连接或手动安装 Node.js >= 20 后重试。")
                }
                return
            }
            discovered = await ShellEnvironment.discoverToolchain(customBinaryPath: customBinaryPath)
            self.toolchain = discovered
            nodePath = discovered.nodePath
            npmPath = discovered.npmPath
        } else {
            appendLog("检测到 Node.js v\(nodeMajor): \(nodePath ?? "")")
        }

        guard let validNpm = npmPath, let validNode = nodePath else {
            status = .failed(message: "未能定位 npm 可执行文件，请检查 Node.js 安装。")
            return
        }

        // Step 2: Install @gltf-transform/cli into app-managed prefix (no sudo required)
        let prefixURL = ShellEnvironment.appManagedNpmPrefix
        do {
            try FileManager.default.createDirectory(at: prefixURL, withIntermediateDirectories: true)
        } catch {
            appendLog("创建安装目录失败: \(error.localizedDescription)")
            status = .failed(message: "无法创建应用支持目录: \(error.localizedDescription)")
            return
        }

        let nodeDir = (validNode as NSString).deletingLastPathComponent
        let pathEnv = ShellEnvironment.buildEffectivePATH(extraDirs: [nodeDir])

        updateInstallProgress(
            stage: "正在安装 @gltf-transform/cli",
            progress: 0.48,
            detail: "通过 npm 安装至 \(prefixURL.path)..."
        )
        appendLog("执行: \(validNpm) install -g --prefix \(prefixURL.path) @gltf-transform/cli --loglevel info --no-audit --no-fund")

        startProgressTicker(from: 0.48, ceiling: 0.90, stage: "正在安装 @gltf-transform/cli", detail: "正在下载依赖包与原生编码器 (Draco / Sharp / WebP)...")

        let installExit = await ShellEnvironment.runStreamingCommand(
            executable: validNpm,
            arguments: [
                "install", "-g",
                "--prefix", prefixURL.path,
                "@gltf-transform/cli",
                "--loglevel", "info",
                "--no-audit",
                "--no-fund"
            ],
            pathEnv: pathEnv,
            onProcessStart: { [weak self] proc in
                Task { @MainActor in
                    self?.activeProcess = proc
                }
            },
            onOutputLine: { [weak self] line in
                Task { @MainActor in
                    guard let self else { return }
                    self.appendLog(line)
                    self.advanceProgressFromNpmLog(line)
                }
            }
        )

        stopProgressTicker()
        activeProcess = nil

        if Task.isCancelled { return }

        guard installExit == 0 else {
            appendLog("npm 安装退出码: \(installExit)")
            status = .failed(message: "npm 安装 @gltf-transform/cli 失败 (退出码 \(installExit))，请查看下方日志后重试。")
            return
        }

        // Step 3: Verify installation
        updateInstallProgress(stage: "正在验证安装", progress: 0.94, detail: "检查 gltf-transform --version...")
        appendLog("正在验证 gltf-transform 安装结果...")

        let checkCustom = forceAppManaged ? "" : customBinaryPath
        let verified = await ShellEnvironment.discoverToolchain(customBinaryPath: checkCustom)
        self.toolchain = verified

        if let bin = verified.gltfTransformPath, let ver = verified.gltfTransformVersion {
            updateInstallProgress(stage: "安装完成", progress: 1.0, detail: "gltf-transform v\(ver) 已就绪")
            appendLog("安装成功！gltf-transform v\(ver) 位于 \(bin)")
            try? await Task.sleep(nanoseconds: 350_000_000)
            status = .ready(
                version: ver,
                binaryPath: bin,
                nodePath: verified.nodePath ?? validNode,
                managedByApp: verified.managedByApp
            )
        } else {
            status = .failed(message: "安装已完成但无法执行 gltf-transform，请点击重试或查看日志。")
        }
    }

    private func installNodeJS(brewPath: String?, arch: CPUArchitecture) async -> Bool {
        // Strategy 1: Try downloading official Node.js LTS tarball into App Support (no sudo, exact progress, works without Homebrew)
        updateInstallProgress(
            stage: "正在安装 Node.js 运行时",
            progress: 0.12,
            detail: "正在获取适用于 \(arch.rawValue) 的 Node.js LTS 版本信息..."
        )

        if await downloadAndExtractNodeJS(arch: arch) {
            return true
        }

        // Strategy 2: Fallback to Homebrew if available
        if let brewPath, !Task.isCancelled {
            appendLog("尝试使用 Homebrew 安装 Node.js: \(brewPath) install node")
            updateInstallProgress(
                stage: "正在通过 Homebrew 安装 Node.js",
                progress: 0.22,
                detail: "执行 brew install node..."
            )
            startProgressTicker(from: 0.22, ceiling: 0.44, stage: "正在通过 Homebrew 安装 Node.js", detail: "请稍候...")
            let code = await ShellEnvironment.runStreamingCommand(
                executable: brewPath,
                arguments: ["install", "node"],
                pathEnv: ShellEnvironment.buildEffectivePATH(),
                onProcessStart: { [weak self] proc in
                    Task { @MainActor in self?.activeProcess = proc }
                },
                onOutputLine: { [weak self] line in
                    Task { @MainActor in self?.appendLog(line) }
                }
            )
            stopProgressTicker()
            activeProcess = nil
            if code == 0 {
                return true
            }
        }

        return false
    }

    private func downloadAndExtractNodeJS(arch: CPUArchitecture) async -> Bool {
        let fallbackVersion = "v22.14.0"
        let resolvedVersion = await resolveLatestNodeV22Version() ?? fallbackVersion
        let distName = "node-\(resolvedVersion)-\(arch.nodeDistArch)"
        let urlString = "https://nodejs.org/dist/\(resolvedVersion)/\(distName).tar.gz"
        guard let url = URL(string: urlString) else { return false }

        appendLog("开始下载 Node.js \(resolvedVersion) (\(arch.nodeDistArch)): \(urlString)")
        updateInstallProgress(
            stage: "正在下载 Node.js \(resolvedVersion)",
            progress: 0.15,
            detail: "连接 nodejs.org..."
        )

        do {
            let localTarball = try await downloadFileWithProgress(from: url) { [weak self] fraction, receivedMB, totalMB in
                Task { @MainActor in
                    let mapped = 0.15 + fraction * 0.24
                    let detail = totalMB > 0
                        ? String(format: "已下载 %.1f MB / %.1f MB (%.0f%%)", receivedMB, totalMB, fraction * 100)
                        : String(format: "已下载 %.1f MB...", receivedMB)
                    self?.updateInstallProgress(
                        stage: "正在下载 Node.js \(resolvedVersion)",
                        progress: mapped,
                        detail: detail
                    )
                }
            }

            if Task.isCancelled { return false }

            updateInstallProgress(
                stage: "正在解压 Node.js",
                progress: 0.41,
                detail: "部署独立 Node.js 运行环境..."
            )
            appendLog("正在解压 Node.js 至 \(ShellEnvironment.appManagedNodeDir.path)...")

            let fm = FileManager.default
            let nodeDest = ShellEnvironment.appManagedNodeDir
            if fm.fileExists(atPath: nodeDest.path) {
                try fm.removeItem(at: nodeDest)
            }
            try fm.createDirectory(at: nodeDest, withIntermediateDirectories: true)

            let extractResult = await ShellEnvironment.runSimpleCommand(
                executable: "/usr/bin/tar",
                arguments: ["-xzf", localTarball.path, "-C", nodeDest.path, "--strip-components=1"],
                pathEnv: "/usr/bin:/bin"
            )

            try? fm.removeItem(at: localTarball)

            if extractResult.exitCode == 0 {
                appendLog("Node.js \(resolvedVersion) 解压部署完成。")
                updateInstallProgress(stage: "Node.js 安装完成", progress: 0.45, detail: "准备安装 gltf-transform CLI...")
                return true
            } else {
                appendLog("tar 解压失败: \(extractResult.output)")
                return false
            }
        } catch {
            appendLog("下载 Node.js 失败: \(error.localizedDescription)")
            return false
        }
    }

    private func resolveLatestNodeV22Version() async -> String? {
        guard let url = URL(string: "https://nodejs.org/dist/index.json") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            struct NodeIndexEntry: Decodable {
                let version: String
            }
            let entries = try JSONDecoder().decode([NodeIndexEntry].self, from: data)
            return entries.first(where: { $0.version.hasPrefix("v22.") })?.version
                ?? entries.first(where: { $0.version.hasPrefix("v20.") })?.version
        } catch {
            return nil
        }
    }

    private func downloadFileWithProgress(
        from url: URL,
        onProgress: @escaping @Sendable (Double, Double, Double) -> Void
    ) async throws -> URL {
        final class Delegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
            let onProgress: @Sendable (Double, Double, Double) -> Void
            private let lock = NSLock()
            private var continuation: CheckedContinuation<URL, Error>?

            init(onProgress: @escaping @Sendable (Double, Double, Double) -> Void) {
                self.onProgress = onProgress
            }

            func setContinuation(_ continuation: CheckedContinuation<URL, Error>) {
                lock.lock()
                self.continuation = continuation
                lock.unlock()
            }

            private func resumeOnce(with result: Result<URL, Error>) {
                lock.lock()
                let cont = continuation
                continuation = nil
                lock.unlock()
                cont?.resume(with: result)
            }

            func urlSession(
                _ session: URLSession,
                downloadTask: URLSessionDownloadTask,
                didWriteData bytesWritten: Int64,
                totalBytesWritten: Int64,
                totalBytesExpectedToWrite: Int64
            ) {
                let receivedMB = Double(totalBytesWritten) / (1024 * 1024)
                let totalMB = totalBytesExpectedToWrite > 0 ? Double(totalBytesExpectedToWrite) / (1024 * 1024) : 0
                let fraction = totalBytesExpectedToWrite > 0
                    ? min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
                    : 0.0
                onProgress(fraction, receivedMB, totalMB)
            }

            func urlSession(
                _ session: URLSession,
                downloadTask: URLSessionDownloadTask,
                didFinishDownloadingTo location: URL
            ) {
                let tempDest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("nodejs-\(UUID().uuidString).tar.gz")
                do {
                    if FileManager.default.fileExists(atPath: tempDest.path) {
                        try FileManager.default.removeItem(at: tempDest)
                    }
                    try FileManager.default.moveItem(at: location, to: tempDest)
                    resumeOnce(with: .success(tempDest))
                } catch {
                    resumeOnce(with: .failure(error))
                }
            }

            func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
                if let error {
                    resumeOnce(with: .failure(error))
                }
            }
        }

        let delegate = Delegate(onProgress: onProgress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        return try await withCheckedThrowingContinuation { continuation in
            delegate.setContinuation(continuation)
            let task = session.downloadTask(with: url)
            self.activeDownloadTask = task
            task.resume()
        }
    }

    private func advanceProgressFromNpmLog(_ line: String) {
        let lower = line.lowercased()
        let currentProgress: Double
        if case let .installing(_, p, _) = status {
            currentProgress = p
        } else {
            currentProgress = 0.48
        }

        if lower.contains("idealtree") {
            updateInstallProgress(stage: "正在解析依赖树", progress: max(currentProgress, 0.56), detail: line)
        } else if lower.contains("http fetch") {
            updateInstallProgress(stage: "正在下载依赖包", progress: min(0.82, max(currentProgress + 0.015, 0.62)), detail: line)
        } else if lower.contains("reify") {
            updateInstallProgress(stage: "正在解压与构建模块", progress: max(currentProgress, 0.84), detail: line)
        } else if lower.contains("added ") {
            updateInstallProgress(stage: "依赖安装完成", progress: 0.91, detail: line)
        }
    }

    private func startProgressTicker(from start: Double, ceiling: Double, stage: String, detail: String) {
        progressTickerTask?.cancel()
        progressTickerTask = Task { [weak self] in
            var current = start
            while !Task.isCancelled && current < ceiling {
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard let self, !Task.isCancelled else { break }
                if case let .installing(_, existing, _) = self.status {
                    current = max(current, existing)
                }
                current = min(ceiling, current + 0.012)
                if case let .installing(curStage, _, curDetail) = self.status {
                    self.status = .installing(stage: curStage, progress: current, detail: curDetail)
                } else {
                    self.status = .installing(stage: stage, progress: current, detail: detail)
                }
            }
        }
    }

    private func stopProgressTicker() {
        progressTickerTask?.cancel()
        progressTickerTask = nil
    }

    private func updateInstallProgress(stage: String, progress: Double, detail: String) {
        let clamped = min(1.0, max(0.0, progress))
        if case let .installing(_, existing, _) = status, clamped < existing {
            status = .installing(stage: stage, progress: existing, detail: detail)
        } else {
            status = .installing(stage: stage, progress: clamped, detail: detail)
        }
    }

    func appendLog(_ line: String) {
        let timestamp = Self.timeFormatter.string(from: Date())
        installLogs.append("[\(timestamp)] \(line)")
        if installLogs.count > 400 {
            installLogs.removeFirst(installLogs.count - 400)
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}
