import Darwin
import Foundation
import BranchSpaceModels

/// Puts trashed cleanup results back where they were.
///
/// Each item is checked first — it must still be in the Trash as the very item BranchSpace put there, and its original
/// folder must still exist — and is then moved back with `renamex_np(RENAME_EXCL)`, which never replaces anything
/// already at the original location. Runs off the main actor: it does file-system work.
public struct TrashRestorer: Sendable {
    /// What happened to one trashed item.
    public enum Outcome: Equatable, Sendable {
        /// Moved back to its original location.
        case restored
        /// Can't be put back: it left the Trash, isn't the item BranchSpace trashed, or has nowhere to go.
        case unavailable(String)
        /// Something already exists at the original location, so nothing was moved.
        case conflict(String)
        /// The move itself failed; the message says why.
        case failed(String)

        /// A plain sentence for anything but `.restored`.
        public var message: String? {
            switch self {
            case .restored: return nil
            case .unavailable(let message), .conflict(let message), .failed(let message): return message
            }
        }
    }

    /// One trashed result and what happened when BranchSpace tried to put it back.
    public struct Result: Equatable, Sendable {
        /// The item's original path.
        public let path: String
        public let outcome: Outcome

        public init(path: String, outcome: Outcome) {
            self.path = path
            self.outcome = outcome
        }
    }

    static let noLongerInTrash = "No longer in the Trash."
    static let originalFolderMissing = "The original folder no longer exists."
    static let somethingAtOriginal = "Something already exists at the original location."
    static let identityUnconfirmed = "BranchSpace can't confirm this is the same folder — use Show in Trash and Finder's Put Back."
    static let notAllowed = "macOS didn't allow BranchSpace to move it back — use Show in Trash and Finder's Put Back."

    public init() {}

    /// Restores every `.trashed` result, in order. Removed, skipped and failed results have nothing to put back and
    /// are left out of the returned list.
    public func restore(_ results: [CandidateResult]) -> [Result] {
        ThreadDiagnostics.assertOffMain("TrashRestorer.restore")
        return results.compactMap { result in
            guard case .trashed(let trashPath, let device, let inode) = result.outcome else { return nil }
            return Result(
                path: result.path,
                outcome: restore(trashPath: trashPath, to: result.path, device: device, inode: inode)
            )
        }
    }

    /// Moves the item at `trashPath` back to `originalPath` when it is still the item that was trashed (same device
    /// and inode) and the original folder still exists.
    ///
    /// Without a recorded device and inode the item's identity can't be confirmed, so nothing is moved. When the very
    /// item (same device and inode — a same-volume move keeps both) is already at `originalPath`, say from an earlier
    /// Put Back, it counts as restored.
    public func restore(trashPath: String, to originalPath: String, device: Int64?, inode: UInt64?) -> Outcome {
        ThreadDiagnostics.assertOffMain("TrashRestorer.restore(trashPath:)")
        guard let device, let inode else { return .unavailable(Self.identityUnconfirmed) }

        var original = stat()
        if lstat(originalPath, &original) == 0, Int64(original.st_dev) == device, UInt64(original.st_ino) == inode {
            return .restored
        }

        var trashed = stat()
        guard lstat(trashPath, &trashed) == 0 else { return .unavailable(Self.noLongerInTrash) }
        guard Int64(trashed.st_dev) == device, UInt64(trashed.st_ino) == inode else {
            return .unavailable(Self.noLongerInTrash)
        }

        // The parent must still be a real folder: never follow a symbolic link that replaced it since cleanup.
        let parent = (originalPath as NSString).deletingLastPathComponent
        var parentInfo = stat()
        guard lstat(parent, &parentInfo) == 0, (parentInfo.st_mode & S_IFMT) == S_IFDIR else {
            return .unavailable(Self.originalFolderMissing)
        }

        guard renamex_np(trashPath, originalPath, UInt32(RENAME_EXCL)) == 0 else {
            return Self.outcome(forRenameErrno: errno)
        }
        return .restored
    }

    /// The outcome for a failed `renamex_np`: an existing destination is a conflict, a refused move says how to put
    /// it back by hand, and anything else reports the system's own description.
    static func outcome(forRenameErrno code: Int32) -> Outcome {
        switch code {
        case EEXIST: return .conflict(somethingAtOriginal)
        case EPERM, EACCES: return .failed(notAllowed)
        default: return .failed(String(cString: strerror(code)))
        }
    }
}
