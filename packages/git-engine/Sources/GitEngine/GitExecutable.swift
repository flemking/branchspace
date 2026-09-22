import Foundation

/// Locates the real Git binary once per process.
///
/// BranchSpace never executes the `/usr/bin` Git shim: when the developer tools are missing, the shim pops the
/// "install command line developer tools" dialog instead of failing, which an automatic scan must never do.
enum GitExecutable {
    /// The resolved Git binary, or `nil` when none is installed.
    static let resolved: URL? = resolve()

    static let fallbackPaths = ["/opt/homebrew/bin/git", "/usr/local/bin/git"]

    static func resolve() -> URL? {
        if let developerDirectory = activeDeveloperDirectory() {
            let git = developerDirectory.appendingPathComponent("usr/bin/git")
            if isExecutable(git) { return git }
        }
        return fallbackPaths.map { URL(fileURLWithPath: $0) }.first(where: isExecutable)
    }

    /// The active developer directory reported by `xcode-select -p`, which never prompts to install anything.
    private static func activeDeveloperDirectory() -> URL? {
        guard
            let output = try? ProcessLauncher.run(
                executableURL: URL(fileURLWithPath: "/usr/bin/xcode-select"),
                arguments: ["-p"],
                directory: nil,
                environment: GitEnvironment.make(),
                timeout: 5
            ),
            output.status == 0,
            let path = String(data: output.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            path.hasPrefix("/")
        else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func isExecutable(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: url.path)
    }
}
