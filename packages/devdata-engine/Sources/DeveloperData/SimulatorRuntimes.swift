import Foundation

/// Simulator runtimes: disk images in /Library/Developer/CoreSimulator that only `simctl` manages, so they're measured
/// and removed by asking it, never by walking folders.
public enum SimulatorRuntimes {
    /// The deletable runtimes from `xcrun simctl runtime list -j`, each marked to stay when it's the newest of its
    /// platform or a simulator in `xcrun simctl list devices -j` uses it. Nil when the output can't be read.
    public static func items(runtimesJSON: String, devicesJSON: String) -> [DevDataItem]? {
        guard let runtimes = try? JSONSerialization.jsonObject(with: Data(runtimesJSON.utf8)) as? [String: [String: Any]] else { return nil }
        let devicesRoot = try? JSONSerialization.jsonObject(with: Data(devicesJSON.utf8)) as? [String: Any]
        let devices = devicesRoot?["devices"] as? [String: [Any]] ?? [:]
        let dates = ISO8601DateFormatter()

        var found: [(item: DevDataItem, platform: String, version: [Int])] = []
        for runtime in runtimes.values where runtime["deletable"] as? Bool == true {
            guard let identifier = runtime["identifier"] as? String else { continue }
            let runtimeID = runtime["runtimeIdentifier"] as? String ?? ""
            let version = runtime["version"] as? String ?? ""
            let inUse = !(devices[runtimeID]?.isEmpty ?? true)
            let item = DevDataItem(
                id: identifier, name: "\(platformName(runtimeID)) \(version)", url: nil,
                freeableBytes: (runtime["sizeBytes"] as? NSNumber)?.uint64Value ?? 0,
                lastModified: (runtime["lastUsedAt"] as? String).flatMap(dates.date(from:)),
                keepReason: inUse ? "A simulator uses it" : nil)
            found.append((item, runtime["platformIdentifier"] as? String ?? platformName(runtimeID), version.split(separator: ".").compactMap { Int($0) }))
        }
        for platform in Set(found.map(\.platform)) {
            let newest = found.indices.filter { found[$0].platform == platform }
                .max { found[$0].version.lexicographicallyPrecedes(found[$1].version) }
            if let newest, found[newest].item.keepReason == nil { found[newest].item.keepReason = "The newest one is kept" }
        }
        return found.map(\.item).sorted { $0.freeableBytes > $1.freeableBytes }
    }

    /// Asks simctl. Nil when Xcode's tools aren't installed or don't answer.
    public static func read(runner: ToolCommandRunner = ToolCommandRunner(timeout: 60, outputLimit: 8 << 20)) async -> [DevDataItem]? {
        let runtimes = await runner.run(ToolCommand("xcrun", ["simctl", "runtime", "list", "-j"]))
        guard runtimes.succeeded else { return nil }
        let devices = await runner.run(ToolCommand("xcrun", ["simctl", "list", "devices", "-j"]))
        // Without the device list, nothing can be shown as unused: keep every runtime.
        guard devices.succeeded else { return items(runtimesJSON: runtimes.output, devicesJSON: "")?.map { $0.keeping("Simulators couldn't be listed") } }
        return items(runtimesJSON: runtimes.output, devicesJSON: devices.output)
    }

    /// What `simctl delete unavailable` would free: the simulators whose runtime is no longer installed. Nil when simctl
    /// doesn't answer.
    public static func unavailableDeviceBytes(runner: ToolCommandRunner = ToolCommandRunner(timeout: 60, outputLimit: 8 << 20)) async -> UInt64? {
        let result = await runner.run(ToolCommand("xcrun", ["simctl", "list", "devices", "-j"]))
        return result.succeeded ? unavailableDeviceBytes(devicesJSON: result.output) : nil
    }

    static func unavailableDeviceBytes(devicesJSON: String) -> UInt64? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(devicesJSON.utf8)) as? [String: Any],
              let devices = root["devices"] as? [String: [[String: Any]]] else { return nil }
        return devices.values.joined()
            .filter { $0["isAvailable"] as? Bool == false }
            .reduce(0) { $0 + (($1["dataPathSize"] as? NSNumber)?.uint64Value ?? 0) }
    }

    /// Removes exactly one runtime, by its identifier.
    public static func deleteCommand(for item: DevDataItem) -> ToolCommand {
        ToolCommand("xcrun", ["simctl", "runtime", "delete", item.id])
    }

    /// `com.apple.CoreSimulator.SimRuntime.iOS-26-4` → `iOS`.
    static func platformName(_ runtimeIdentifier: String) -> String {
        let last = runtimeIdentifier.split(separator: ".").last.map(String.init) ?? runtimeIdentifier
        return last.split(separator: "-").first.map(String.init) ?? last
    }
}

extension DevDataItem {
    func keeping(_ reason: String) -> DevDataItem {
        var copy = self
        copy.keepReason = copy.keepReason ?? reason
        return copy
    }
}
