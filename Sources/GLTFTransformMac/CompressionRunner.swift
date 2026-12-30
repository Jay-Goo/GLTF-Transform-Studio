import Foundation
import AppKit

@MainActor
final class CompressionRunner: ObservableObject {
    @Published var options: OptimizeOptions {
        didSet { saveOptions() }
    }
    @Published var outputMode: OutputMode {
        didSet {
            UserDefaults.standard.set(outputMode.rawValue, forKey: Self.outputModeKey)
            refreshPendingOutputPaths()
        }
    }
    @Published var customOutputFolder: URL? {
        didSet {
            UserDefaults.standard.set(customOutputFolder?.path, forKey: Self.customOutputKey)
            refreshPendingOutputPaths()
        }
    }
    @Published var outputSuffix: String {
        didSet {
            UserDefaults.standard.set(outputSuffix, forKey: Self.outputSuffixKey)
            refreshPendingOutputPaths()
        }
    }
    @Published var autoRunOnDrop: Bool {
        didSet {
            UserDefaults.standard.set(autoRunOnDrop, forKey: Self.autoRunOnDropKey)
        }
    }

    @Published private(set) var jobs: [CompressionJob] = []
    @Published private(set) var isRunning: Bool = false
    @Published var selectedJobID: UUID?

    private var activeProcess: Process?
    private var runTask: Task<Void, Never>?

    private static let optionsKey = "GLTFTransformStudio.OptimizeOptions"
    private static let outputModeKey = "GLTFTransformStudio.OutputMode"
    private static let customOutputKey = "GLTFTransformStudio.CustomOutputFolder"
    private static let outputSuffixKey = "GLTFTransformStudio.OutputSuffix"
    private static let autoRunOnDropKey = "GLTFTransformStudio.AutoRunOnDrop"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.optionsKey),
           let decoded = try? JSONDecoder().decode(OptimizeOptions.self, from: data) {
            self.options = decoded
        } else {
            self.options = .defaultOneClick
        }

        if let rawMode = UserDefaults.standard.string(forKey: Self.outputModeKey),
           let mode = OutputMode(rawValue: rawMode) {
            self.outputMode = mode
        } else {
            self.outputMode = .sameFolderSuffix
        }

        if let folderPath = UserDefaults.standard.string(forKey: Self.customOutputKey), !folderPath.isEmpty {
            self.customOutputFolder = URL(fileURLWithPath: folderPath, isDirectory: true)
        } else {
            self.customOutputFolder = nil
        }

        self.outputSuffix = UserDefaults.standard.string(forKey: Self.outputSuffixKey) ?? "_optimized"
        self.autoRunOnDrop = UserDefaults.standard.object(forKey: Self.autoRunOnDropKey) as? Bool ?? false
    }

    func resetOptionsToDefault() {
        options = .defaultOneClick
    }

    func applyPreset(_ preset: CompressionPreset) {
        options = preset.options
    }

    func addFiles(_ urls: [URL], startImmediatelyIfReady: Bool = false, toolchain: DiscoveredToolchain?, envStatus: EnvironmentStatus) {
        let supportedExtensions: Set<String> = ["glb", "gltf"]
        var addedAny = false

        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard supportedExtensions.contains(ext) else { continue }
            guard FileManager.default.fileExists(atPath: url.path) else { continue }

            let size = Self.fileSize(at: url)
            let outputURL = computeOutputURL(for: url)
            let job = CompressionJob(
                id: UUID(),
                inputURL: url,
                outputURL: outputURL,
                status: .pending,
                originalSize: size,
                commandString: options.previewCommand(inputPath: url.path, outputPath: outputURL.path)
            )
            jobs.insert(job, at: 0)
            selectedJobID = job.id
            addedAny = true
        }

        if addedAny && (startImmediatelyIfReady || autoRunOnDrop) && envStatus.isReady && !isRunning {
            startOneClickCompression(toolchain: toolchain, envStatus: envStatus)
        }
    }

    func pickInputFiles(toolchain: DiscoveredToolchain?, envStatus: EnvironmentStatus) {
        let panel = NSOpenPanel()
        panel.title = "选择要压缩的 glTF / GLB 模型"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.init(filenameExtension: "glb")!, .init(filenameExtension: "gltf")!]
        if panel.runModal() == .OK {
            addFiles(panel.urls, startImmediatelyIfReady: false, toolchain: toolchain, envStatus: envStatus)
        }
    }

    func pickCustomOutputFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择输出目录"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            customOutputFolder = url
            outputMode = .customFolder
        }
    }

    func pickOutputPathForJob(_ jobID: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        let job = jobs[index]
        let panel = NSSavePanel()
        panel.title = "设置输出文件路径"
        panel.nameFieldStringValue = job.outputURL.lastPathComponent
        panel.directoryURL = job.outputURL.deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url {
            jobs[index].outputURL = url
            jobs[index].commandString = options.previewCommand(inputPath: job.inputURL.path, outputPath: url.path)
        }
    }

    func removeJob(_ jobID: UUID) {
        jobs.removeAll { $0.id == jobID && $0.status != .running }
        if selectedJobID == jobID {
            selectedJobID = jobs.first?.id
        }
    }

    func clearFinishedJobs() {
        jobs.removeAll { $0.status != .running && $0.status != .pending }
        if selectedJobID == nil || !jobs.contains(where: { $0.id == selectedJobID }) {
            selectedJobID = jobs.first?.id
        }
    }

    func retryJob(_ jobID: UUID, toolchain: DiscoveredToolchain?, envStatus: EnvironmentStatus) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[index].status = .pending
        jobs[index].compressedSize = nil
        jobs[index].durationSeconds = nil
        jobs[index].logOutput = ""
        if !isRunning {
            startOneClickCompression(toolchain: toolchain, envStatus: envStatus)
        }
    }

    func startOneClickCompression(toolchain: DiscoveredToolchain?, envStatus: EnvironmentStatus) {
        guard case let .ready(_, binaryPath, nodePath, _) = envStatus else { return }
        guard !isRunning else { return }

        // If no pending jobs exist, allow re-running failed/completed jobs? No, if none pending, prompt or check selected
        let hasPending = jobs.contains(where: { $0.status == .pending })
        if !hasPending {
            return
        }

        let pathEnv = toolchain?.effectivePATH ?? ShellEnvironment.buildEffectivePATH(
            extraDirs: [(nodePath as NSString).deletingLastPathComponent]
        )

        isRunning = true
        runTask = Task { [weak self] in
            await self?.processQueue(binaryPath: binaryPath, pathEnv: pathEnv)
        }
    }

    func cancelCurrentCompression() {
        runTask?.cancel()
        activeProcess?.terminate()
        activeProcess = nil
        for idx in jobs.indices where jobs[idx].status == .running {
            jobs[idx].status = .cancelled
            jobs[idx].logOutput += "\n[已取消压缩]\n"
        }
        isRunning = false
    }

    var currentCommandPreview: String {
        if let selectedID = selectedJobID, let job = jobs.first(where: { $0.id == selectedID }) {
            return options.previewCommand(inputPath: job.inputURL.path, outputPath: job.outputURL.path)
        }
        if let first = jobs.first {
            return options.previewCommand(inputPath: first.inputURL.path, outputPath: first.outputURL.path)
        }
        return options.previewCommand(inputPath: "input.glb", outputPath: "output.glb")
    }

    var pendingCount: Int {
        jobs.filter { $0.status == .pending }.count
    }

    var totalSavedBytes: Int64 {
        jobs.compactMap { job -> Int64? in
            guard job.status == .succeeded else { return nil }
            return job.savedBytes
        }.reduce(0, +)
    }

    private func processQueue(binaryPath: String, pathEnv: String) async {
        defer {
            isRunning = false
            activeProcess = nil
        }

        while !Task.isCancelled {
            guard let nextIndex = jobs.lastIndex(where: { $0.status == .pending }) else {
                break
            }

            let jobID = jobs[nextIndex].id
            let inputURL = jobs[nextIndex].inputURL
            let finalOutputURL = jobs[nextIndex].outputURL
            let isOverwrite = inputURL.standardizedFileURL == finalOutputURL.standardizedFileURL
            let executionOutputURL = isOverwrite
                ? finalOutputURL.deletingLastPathComponent().appendingPathComponent(".\(finalOutputURL.deletingPathExtension().lastPathComponent).tmp.\(UUID().uuidString).\(finalOutputURL.pathExtension)")
                : finalOutputURL

            // Ensure output directory exists
            let outDir = finalOutputURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

            let args = options.buildCLIArguments(inputPath: inputURL.path, outputPath: executionOutputURL.path)
            let cmdPreview = options.previewCommand(inputPath: inputURL.path, outputPath: finalOutputURL.path)

            jobs[nextIndex].status = .running
            jobs[nextIndex].commandString = cmdPreview
            jobs[nextIndex].logOutput = "$ \(cmdPreview)\n"
            selectedJobID = jobID

            let startDate = Date()

            let exitCode = await ShellEnvironment.runStreamingCommand(
                executable: binaryPath,
                arguments: args,
                pathEnv: pathEnv,
                workingDirectory: inputURL.deletingLastPathComponent().path,
                onProcessStart: { [weak self] proc in
                    Task { @MainActor in
                        self?.activeProcess = proc
                    }
                },
                onOutputLine: { [weak self] line in
                    Task { @MainActor in
                        guard let self,
                              let idx = self.jobs.firstIndex(where: { $0.id == jobID }) else { return }
                        self.jobs[idx].logOutput += line + "\n"
                    }
                }
            )

            activeProcess = nil
            let elapsed = Date().timeIntervalSince(startDate)

            guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else {
                if isOverwrite { try? FileManager.default.removeItem(at: executionOutputURL) }
                continue
            }
            jobs[idx].durationSeconds = elapsed

            if Task.isCancelled {
                if isOverwrite { try? FileManager.default.removeItem(at: executionOutputURL) }
                jobs[idx].status = .cancelled
                break
            }

            if exitCode == 0 && FileManager.default.fileExists(atPath: executionOutputURL.path) {
                if isOverwrite {
                    do {
                        _ = try FileManager.default.replaceItemAt(finalOutputURL, withItemAt: executionOutputURL)
                    } catch {
                        try? FileManager.default.removeItem(at: executionOutputURL)
                        jobs[idx].status = .failed("替换原文件失败: \(error.localizedDescription)")
                        continue
                    }
                }
                jobs[idx].compressedSize = Self.fileSize(at: finalOutputURL)
                jobs[idx].status = .succeeded
            } else {
                if isOverwrite { try? FileManager.default.removeItem(at: executionOutputURL) }
                jobs[idx].status = .failed("退出码 \(exitCode)")
            }
        }
    }

    func computeOutputURL(for inputURL: URL) -> URL {
        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let ext = inputURL.pathExtension.isEmpty ? "glb" : inputURL.pathExtension
        let safeSuffix = outputSuffix.isEmpty ? "_optimized" : outputSuffix

        switch outputMode {
        case .sameFolderSuffix:
            let dir = inputURL.deletingLastPathComponent()
            return dir.appendingPathComponent("\(baseName)\(safeSuffix).\(ext)")
        case .customFolder:
            let dir = customOutputFolder ?? inputURL.deletingLastPathComponent()
            return dir.appendingPathComponent("\(baseName)\(safeSuffix).\(ext)")
        case .overwriteSource:
            return inputURL
        }
    }

    private func refreshPendingOutputPaths() {
        for idx in jobs.indices where jobs[idx].status == .pending {
            let newOutput = computeOutputURL(for: jobs[idx].inputURL)
            jobs[idx].outputURL = newOutput
            jobs[idx].commandString = options.previewCommand(
                inputPath: jobs[idx].inputURL.path,
                outputPath: newOutput.path
            )
        }
    }

    private func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: Self.optionsKey)
        }
    }

    static func fileSize(at url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func formatByteCount(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
