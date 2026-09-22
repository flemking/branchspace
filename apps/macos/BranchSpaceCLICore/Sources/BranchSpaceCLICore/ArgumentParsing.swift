import Foundation

/// A command's arguments, split into the path it operates on and the flags it was given.
public struct ParsedArguments: Equatable, Sendable {
    public let command: String
    public let path: URL
    public let flags: Set<String>
}

public enum ArgumentError: Error, LocalizedError, Equatable, Sendable {
    case pathRequired
    case unknownFlag(String)

    public var errorDescription: String? {
        switch self {
        case .pathRequired: return "A folder path is required."
        case .unknownFlag(let flag): return "Unknown flag: \(flag)."
        }
    }
}

/// Parses one command's arguments, `arguments`, the command name followed by its own arguments (for example
/// `["apply", "--confirm", "/tmp/x"]`).
///
/// The path is the first argument after the command that does not start with `--`. A `--flag` not listed in
/// `allowedFlags` is an error; every other `--flag` is collected regardless of position. Missing a path is
/// an error even when flags were given.
public func parseArguments(_ arguments: [String], allowedFlags: Set<String>) throws -> ParsedArguments {
    let command = arguments.first ?? ""
    var pathToken: String?
    var flags: Set<String> = []
    for token in arguments.dropFirst() {
        if token.hasPrefix("--") {
            guard allowedFlags.contains(token) else { throw ArgumentError.unknownFlag(token) }
            flags.insert(token)
        } else if pathToken == nil {
            pathToken = token
        }
    }
    guard let pathToken else { throw ArgumentError.pathRequired }
    return ParsedArguments(command: command, path: URL(fileURLWithPath: pathToken).standardizedFileURL, flags: flags)
}
