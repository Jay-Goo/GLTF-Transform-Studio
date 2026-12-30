import Foundation

enum GeometryCompression: String, CaseIterable, Codable, Identifiable, Sendable {
    case draco
    case meshopt
    case quantize
    case none = "false"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .draco: return "Draco (高压缩比)"
        case .meshopt: return "Meshopt (通用/高速解码)"
        case .quantize: return "Quantize (仅量化)"
        case .none: return "禁用 (false)"
        }
    }
}

enum MeshoptLevel: String, CaseIterable, Codable, Identifiable, Sendable {
    case high
    case medium

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .high: return "High (更高压缩)"
        case .medium: return "Medium (更快)"
        }
    }
}

enum TextureCompression: String, CaseIterable, Codable, Identifiable, Sendable {
    case webp
    case ktx2
    case avif
    case auto
    case none = "false"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .webp: return "WebP (体积小/Web推荐)"
        case .ktx2: return "KTX2 (GPU显存优化)"
        case .avif: return "AVIF (极限压缩)"
        case .auto: return "Auto (保持原格式压缩)"
        case .none: return "禁用 (false)"
        }
    }
}

enum VertexLayout: String, CaseIterable, Codable, Identifiable, Sendable {
    case interleaved
    case separate

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .interleaved: return "Interleaved (默认)"
        case .separate: return "Separate"
        }
    }
}

enum OutputMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case sameFolderSuffix
    case customFolder
    case overwriteSource

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sameFolderSuffix: return "同目录输出 (_optimized)"
        case .customFolder: return "指定输出目录"
        case .overwriteSource: return "覆盖原文件"
        }
    }
}

struct OptimizeOptions: Codable, Equatable, Sendable {
    // Primary one-click parameters (default matches user requirement)
    var compress: GeometryCompression = .draco
    var meshoptLevel: MeshoptLevel = .high
    var textureCompress: TextureCompression = .webp
    var textureSize: Int = 1024

    // Advanced optimize flags (defaults match gltf-transform 4.x optimize defaults)
    var simplify: Bool = true
    var simplifyError: Double = 0.0001
    var simplifyRatio: Double = 0.0
    var simplifyLockBorder: Bool = false

    var flatten: Bool = true
    var join: Bool = true
    var joinMeshes: Bool = true
    var joinNamed: Bool = true

    var instance: Bool = true
    var instanceMin: Int = 5

    var palette: Bool = true
    var paletteMin: Int = 5

    var prune: Bool = true
    var pruneAttributes: Bool = true
    var pruneSolidTextures: Bool = true

    var weld: Bool = true
    var resample: Bool = true
    var sparse: Bool = true

    var vertexLayout: VertexLayout = .interleaved
    var verbose: Bool = false
    var extraFlags: String = ""

    static let defaultOneClick = OptimizeOptions()

    static let textureSizePresets: [Int] = [256, 512, 1024, 2048, 4096]

    /// Builds the argument list passed to `gltf-transform` executable.
    func buildCLIArguments(inputPath: String, outputPath: String) -> [String] {
        var args = [
            "optimize",
            inputPath,
            outputPath,
            "--compress", compress.rawValue,
            "--texture-compress", textureCompress.rawValue,
            "--texture-size", String(max(16, textureSize))
        ]

        if compress == .meshopt && meshoptLevel != .high {
            args.append(contentsOf: ["--meshopt-level", meshoptLevel.rawValue])
        }

        if !simplify {
            args.append(contentsOf: ["--simplify", "false"])
        } else {
            if abs(simplifyError - 0.0001) > 1e-9 {
                args.append(contentsOf: ["--simplify-error", formatNumber(simplifyError)])
            }
            if simplifyRatio > 0 {
                args.append(contentsOf: ["--simplify-ratio", formatNumber(simplifyRatio)])
            }
            if simplifyLockBorder {
                args.append(contentsOf: ["--simplify-lock-border", "true"])
            }
        }

        if !flatten { args.append(contentsOf: ["--flatten", "false"]) }
        if !join {
            args.append(contentsOf: ["--join", "false"])
        } else {
            if !joinMeshes { args.append(contentsOf: ["--join-meshes", "false"]) }
            if !joinNamed { args.append(contentsOf: ["--join-named", "false"]) }
        }

        if !instance {
            args.append(contentsOf: ["--instance", "false"])
        } else if instanceMin != 5 {
            args.append(contentsOf: ["--instance-min", String(max(2, instanceMin))])
        }

        if !palette {
            args.append(contentsOf: ["--palette", "false"])
        } else if paletteMin != 5 {
            args.append(contentsOf: ["--palette-min", String(max(2, paletteMin))])
        }

        if !prune {
            args.append(contentsOf: ["--prune", "false"])
        } else {
            if !pruneAttributes { args.append(contentsOf: ["--prune-attributes", "false"]) }
            if !pruneSolidTextures { args.append(contentsOf: ["--prune-solid-textures", "false"]) }
        }

        if !weld { args.append(contentsOf: ["--weld", "false"]) }
        if !resample { args.append(contentsOf: ["--resample", "false"]) }
        if !sparse { args.append(contentsOf: ["--sparse", "false"]) }

        if vertexLayout != .interleaved {
            args.append(contentsOf: ["--vertex-layout", vertexLayout.rawValue])
        }

        if verbose {
            args.append("--verbose")
        }

        let trimmedExtra = extraFlags.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExtra.isEmpty {
            args.append(contentsOf: Self.splitShellArguments(trimmedExtra))
        }

        return args
    }

    func previewCommand(inputPath: String, outputPath: String) -> String {
        let args = buildCLIArguments(inputPath: inputPath, outputPath: outputPath)
        let escaped = args.map { arg -> String in
            if arg.contains(" ") || arg.contains("\"") || arg.contains("'") {
                let safe = arg.replacingOccurrences(of: "\"", with: "\\\"")
                return "\"\(safe)\""
            }
            return arg
        }
        return "gltf-transform " + escaped.joined(separator: " ")
    }

    private func formatNumber(_ value: Double) -> String {
        if value == value.rounded() {
            return String(format: "%.0f", value)
        }
        var str = String(format: "%.6f", value)
        while str.contains(".") && (str.hasSuffix("0") || str.hasSuffix(".")) {
            str.removeLast()
        }
        return str
    }

    static func splitShellArguments(_ input: String) -> [String] {
        var result: [String] = []
        var current = ""
        var quote: Character?

        for char in input {
            if let q = quote {
                if char == q {
                    quote = nil
                } else {
                    current.append(char)
                }
            } else if char == "\"" || char == "'" {
                quote = char
            } else if char.isWhitespace {
                if !current.isEmpty {
                    result.append(current)
                    current = ""
                }
            } else {
                current.append(char)
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }
}

struct CompressionPreset: Identifiable, Sendable {
    let id: String
    let name: String
    let subtitle: String
    let options: OptimizeOptions

    static let builtIn: [CompressionPreset] = [
        CompressionPreset(
            id: "default",
            name: "默认一键配置",
            subtitle: "Draco + WebP + 1024px",
            options: .defaultOneClick
        ),
        CompressionPreset(
            id: "extreme",
            name: "极限体积压缩",
            subtitle: "Draco + AVIF + 512px",
            options: {
                var opt = OptimizeOptions.defaultOneClick
                opt.compress = .draco
                opt.textureCompress = .avif
                opt.textureSize = 512
                return opt
            }()
        ),
        CompressionPreset(
            id: "high_quality",
            name: "高画质展示",
            subtitle: "Meshopt + WebP + 2048px",
            options: {
                var opt = OptimizeOptions.defaultOneClick
                opt.compress = .meshopt
                opt.meshoptLevel = .high
                opt.textureCompress = .webp
                opt.textureSize = 2048
                return opt
            }()
        ),
        CompressionPreset(
            id: "gpu_ktx2",
            name: "GPU / 游戏引擎",
            subtitle: "Meshopt + KTX2 + 2048px",
            options: {
                var opt = OptimizeOptions.defaultOneClick
                opt.compress = .meshopt
                opt.textureCompress = .ktx2
                opt.textureSize = 2048
                return opt
            }()
        )
    ]
}

enum JobStatus: Equatable, Sendable {
    case pending
    case running
    case succeeded
    case failed(String)
    case cancelled
}

struct CompressionJob: Identifiable, Sendable {
    let id: UUID
    let inputURL: URL
    var outputURL: URL
    var status: JobStatus = .pending
    var originalSize: Int64
    var compressedSize: Int64?
    var durationSeconds: TimeInterval?
    var commandString: String = ""
    var logOutput: String = ""

    var savedBytes: Int64? {
        guard let compressedSize else { return nil }
        return originalSize - compressedSize
    }

    var savedPercentage: Double? {
        guard originalSize > 0, let savedBytes else { return nil }
        return (Double(savedBytes) / Double(originalSize)) * 100.0
    }
}

enum EnvironmentStatus: Equatable, Sendable {
    case idle
    case checking
    case installing(stage: String, progress: Double, detail: String)
    case ready(version: String, binaryPath: String, nodePath: String, managedByApp: Bool)
    case failed(message: String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var isWorking: Bool {
        switch self {
        case .checking, .installing:
            return true
        default:
            return false
        }
    }
}

enum CPUArchitecture: String, Sendable {
    case appleSilicon = "Apple Silicon (arm64)"
    case intel = "Intel (x86_64)"

    static var current: CPUArchitecture {
        var sysinfo = utsname()
        uname(&sysinfo)
        let machine = withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
                String(cString: $0)
            }
        }
        return machine.contains("arm64") ? .appleSilicon : .intel
    }

    var nodeDistArch: String {
        switch self {
        case .appleSilicon: return "darwin-arm64"
        case .intel: return "darwin-x64"
        }
    }
}
