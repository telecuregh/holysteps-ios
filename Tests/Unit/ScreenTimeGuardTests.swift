import XCTest
@testable import HolySteps

/// App Review rejects Apple's Screen Time APIs without the Family Controls distribution entitlement, so the App Store
/// build must not even import them. Every import of those frameworks has to sit inside `#if HS_SCREEN_TIME`, and
/// project.yml may define that condition only for Debug builds for a device. (The workflows also check the built app:
/// .github/scripts/check_no_screen_time.sh.)
final class ScreenTimeGuardTests: XCTestCase {
    private static let frameworks = ["FamilyControls", "ManagedSettings", "ManagedSettingsUI", "DeviceActivity", "NetworkExtension"]

    private static func repoRoot() -> URL? {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) {
            root.deleteLastPathComponent()
        }
        return root.path == "/" ? nil : root
    }

    /// The gated frameworks imported outside `#if HS_SCREEN_TIME`, as "line: text". An `#else` or `#elseif` branch
    /// doesn't count as inside.
    static func ungatedImports(in text: String) -> [String] {
        var inside: [Bool] = []
        var out: [String] = []
        for (n, raw) in text.components(separatedBy: "\n").enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#if ") {
                let condition = line.dropFirst(4).components(separatedBy: "//")[0].trimmingCharacters(in: .whitespaces)
                inside.append(condition == "HS_SCREEN_TIME")
            } else if line.hasPrefix("#elseif") || line.hasPrefix("#else") {
                if !inside.isEmpty { inside[inside.count - 1] = false }
            } else if line.hasPrefix("#endif") {
                if !inside.isEmpty { inside.removeLast() }
            } else if line.contains("import ") {
                let words = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
                guard let at = words.firstIndex(of: "import"), at + 1 < words.count,
                      words[..<at].allSatisfy({ $0.hasPrefix("@") }) else { continue }
                // "import struct FamilyControls.FamilyActivitySelection" names the module after the kind.
                let named = words[(at + 1)...].map { $0.components(separatedBy: ".")[0] }
                if named.contains(where: { Self.frameworks.contains($0) }), !inside.contains(true) { out.append("\(n + 1): \(line)") }
            }
        }
        return out
    }

    func testTheCheckItselfCatchesAnUngatedImport() {
        XCTAssertEqual(Self.ungatedImports(in: "import SwiftUI\nimport FamilyControls\n"), ["2: import FamilyControls"])
        XCTAssertEqual(Self.ungatedImports(in: "#if HS_SCREEN_TIME\nimport ManagedSettings\n#endif\nimport DeviceActivity"), ["4: import DeviceActivity"])
        XCTAssertEqual(Self.ungatedImports(in: "#if HS_SCREEN_TIME\n#else\n@preconcurrency import NetworkExtension\n#endif"), ["3: @preconcurrency import NetworkExtension"])
        XCTAssertEqual(Self.ungatedImports(in: "#if DEBUG\nimport FamilyControls\n#endif"), ["2: import FamilyControls"])
        XCTAssertEqual(Self.ungatedImports(in: "import struct FamilyControls.FamilyActivitySelection"), ["1: import struct FamilyControls.FamilyActivitySelection"])
        XCTAssertTrue(Self.ungatedImports(in: "#if HS_SCREEN_TIME\n#if DEBUG\nimport FamilyControls\n#endif\nimport ManagedSettings\n#endif\nimport Network").isEmpty)
    }

    func testScreenTimeFrameworksAreImportedOnlyInsideTheCompileCondition() throws {
        let root = try XCTUnwrap(Self.repoRoot(), "Could not locate the repo from \(#filePath)")
        var files = 0
        for folder in ["Sources", "Widget", "Watch"] {
            let dir = root.appendingPathComponent(folder)
            for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") {
                files += 1
                let text = try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8)
                for hit in Self.ungatedImports(in: text) {
                    XCTFail("\(folder)/\(path):\(hit) is outside #if HS_SCREEN_TIME, so it would ship in the App Store build")
                }
            }
        }
        XCTAssertGreaterThan(files, 100)
    }

    /// project.yml: the condition is defined once, for Debug on a device only, and the app's own entitlements
    /// (what Release signs with) have neither Screen Time key.
    func testOnlyDebugDeviceBuildsDefineTheCondition() throws {
        let root = try XCTUnwrap(Self.repoRoot(), "Could not locate the repo from \(#filePath)")
        let yml = try String(contentsOf: root.appendingPathComponent("project.yml"), encoding: .utf8)
        let lines = yml.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.hasPrefix("#") }
        let defining = lines.filter { $0.contains("HS_SCREEN_TIME") }
        XCTAssertEqual(defining, [#""SWIFT_ACTIVE_COMPILATION_CONDITIONS[sdk=iphoneos*]": "$(inherited) HS_SCREEN_TIME""#])
        let debug = try XCTUnwrap(lines.firstIndex(of: "Debug:")), release = try XCTUnwrap(lines.firstIndex(of: "Release:"))
        let at = try XCTUnwrap(lines.firstIndex { $0.contains("HS_SCREEN_TIME") })
        XCTAssertTrue(debug < at && at < release, "HS_SCREEN_TIME must be defined under the Debug config only")
        for key in ["family-controls", "networkextension", "NSFamilyControlsUsageDescription", "deviceactivity"] {
            XCTAssertFalse(lines.contains { $0.lowercased().contains(key.lowercased()) }, "project.yml has \(key)")
        }
    }
}
