import XCTest
@testable import GLTFTransformMac

final class OptionsTests: XCTestCase {
    func testDefaultOneClickCommandMatchesRequirement() {
        let options = OptimizeOptions.defaultOneClick
        let args = options.buildCLIArguments(inputPath: "input.glb", outputPath: "output.glb")
        XCTAssertEqual(args, [
            "optimize",
            "input.glb",
            "output.glb",
            "--compress", "draco",
            "--texture-compress", "webp",
            "--texture-size", "1024"
        ])

        let preview = options.previewCommand(inputPath: "input.glb", outputPath: "output.glb")
        XCTAssertEqual(
            preview,
            "gltf-transform optimize input.glb output.glb --compress draco --texture-compress webp --texture-size 1024"
        )
    }

    func testCustomParametersAndExtraFlags() {
        var options = OptimizeOptions.defaultOneClick
        options.compress = .meshopt
        options.meshoptLevel = .medium
        options.textureCompress = .ktx2
        options.textureSize = 2048
        options.simplify = false
        options.prune = false
        options.verbose = true
        options.extraFlags = "--allow-net --config \"my config.js\""

        let args = options.buildCLIArguments(inputPath: "/tmp/my model.glb", outputPath: "/tmp/out.glb")
        XCTAssertEqual(args, [
            "optimize",
            "/tmp/my model.glb",
            "/tmp/out.glb",
            "--compress", "meshopt",
            "--texture-compress", "ktx2",
            "--texture-size", "2048",
            "--meshopt-level", "medium",
            "--simplify", "false",
            "--prune", "false",
            "--verbose",
            "--allow-net",
            "--config", "my config.js"
        ])

        let preview = options.previewCommand(inputPath: "/tmp/my model.glb", outputPath: "/tmp/out.glb")
        XCTAssertTrue(preview.contains("\"/tmp/my model.glb\""))
        XCTAssertTrue(preview.contains("\"--config\" \"my config.js\"") || preview.contains("\"my config.js\""))
    }
}
