// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "STRATA",
    platforms: [.macOS(.v14)],
    // The tests live in tests/, beside the golden renders: git tracks that spelling, which a case-sensitive checkout needs.
    targets: [
        // No Metal or AppKit: the sky clock, the autopilot, the birds, the map's CPU copy and tables, settings.
        .target(name: "StrataCore"),
        // Map generation and rendering on the GPU, snapshots, the saver's windows, menu and bug reports.
        .target(name: "Strata", dependencies: ["StrataCore"]),
        .executableTarget(name: "voxelreverie", dependencies: ["Strata", "StrataCore"]),
        // Grows the microscope's cultures offline, for tuning and trials.
        .executableTarget(name: "culture", dependencies: ["Strata", "StrataCore"], path: "tools/microscope"),
        // Fights the saver's battles offline: pictures, clips, trials, and the schooling of its generals.
        .executableTarget(name: "battle", dependencies: ["Strata", "StrataCore"], path: "tools/battle"),
        // Throws the saver's own powder offline, to be looked at and measured.
        .executableTarget(name: "powder", dependencies: ["Strata", "StrataCore", "Darkroom"], path: "tools/powder"),
        // Breaks the saver's own glass offline, likewise.
        .executableTarget(name: "glass", dependencies: ["Strata", "StrataCore", "Darkroom"], path: "tools/glass"),
        // What the workbenches make files with.
        .target(name: "Darkroom", path: "tools/darkroom"),
        .testTarget(name: "StrataCoreTests", dependencies: ["StrataCore"], path: "tests/StrataCoreTests"),
        // The shader's contracts with the CPU (built from Shaders/Saver.metal at test time) and the bug report's state.
        .testTarget(name: "StrataTests", dependencies: ["Strata", "StrataCore"], path: "tests/StrataTests", exclude: ["Shader/ShaderProbes.metal", "Shader/MicroscopeProbes.metal", "Shader/BattleProbes.metal", "Shader/BattleCameraProbes.metal", "Shader/PowderProbes.metal", "Shader/GlassProbes.metal"]),
    ]
)
