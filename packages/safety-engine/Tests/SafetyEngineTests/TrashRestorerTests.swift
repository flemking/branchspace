import Darwin
import Foundation
import Testing
@testable import SafetyEngine
@testable import BranchSpaceModels

/// A temporary folder stands in for the Trash: nothing here ever touches the real `~/.Trash`.
@Suite("Trash restorer")
struct TrashRestorerTests {
    @Test("a trashed folder moves back to where it was")
    func restoresTrashedFolder() throws {
        let fixture = try RestoreFixture()
        defer { fixture.remove() }
        let result = try fixture.trash("node_modules")

        let restored = TrashRestorer().restore([result])

        #expect(restored == [TrashRestorer.Result(path: result.path, outcome: .restored)])
        #expect(FileManager.default.fileExists(atPath: result.path))
        #expect(FileManager.default.fileExists(atPath: fixture.originalURL("node_modules").appendingPathComponent("marker").path))
        #expect(!FileManager.default.fileExists(atPath: fixture.trashURL("node_modules").path))
    }

    @Test("something already at the original location is a conflict, and nothing is overwritten")
    func conflictWhenDestinationExists() throws {
        let fixture = try RestoreFixture()
        defer { fixture.remove() }
        let result = try fixture.trash("node_modules")
        try FileManager.default.createDirectory(at: fixture.originalURL("node_modules"), withIntermediateDirectories: false)

        let restored = TrashRestorer().restore([result])

        #expect(restored.map(\.outcome) == [.conflict("Something already exists at the original location.")])
        #expect(FileManager.default.fileExists(atPath: fixture.trashURL("node_modules").path))
        #expect(!FileManager.default.fileExists(atPath: fixture.originalURL("node_modules").appendingPathComponent("marker").path))
    }

    @Test("a trash item that is gone is unavailable")
    func unavailableWhenTrashItemMissing() throws {
        let fixture = try RestoreFixture()
        defer { fixture.remove() }
        let result = try fixture.trash("node_modules")
        try FileManager.default.removeItem(at: fixture.trashURL("node_modules"))

        let restored = TrashRestorer().restore([result])

        #expect(restored.map(\.outcome) == [.unavailable("No longer in the Trash.")])
        #expect(!FileManager.default.fileExists(atPath: result.path))
    }

    @Test("a different item at the trash path (another inode) is unavailable and stays put")
    func unavailableWhenInodeDiffers() throws {
        let fixture = try RestoreFixture()
        defer { fixture.remove() }
        let result = try fixture.trash("node_modules")
        // Replace the trashed folder with a different one under the same name. The replacement exists alongside the
        // original before it is removed, so it can't reuse the original's inode.
        let replacement = fixture.trashURL("replacement")
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: false)
        try FileManager.default.removeItem(at: fixture.trashURL("node_modules"))
        try FileManager.default.moveItem(at: replacement, to: fixture.trashURL("node_modules"))

        let restored = TrashRestorer().restore([result])

        #expect(restored.map(\.outcome) == [.unavailable("No longer in the Trash.")])
        #expect(FileManager.default.fileExists(atPath: fixture.trashURL("node_modules").path))
        #expect(!FileManager.default.fileExists(atPath: result.path))
    }

    @Test("a missing original parent folder is unavailable")
    func unavailableWhenParentMissing() throws {
        let fixture = try RestoreFixture()
        defer { fixture.remove() }
        let result = try fixture.trash("node_modules")
        try FileManager.default.removeItem(at: fixture.project)

        let restored = TrashRestorer().restore([result])

        #expect(restored.map(\.outcome) == [.unavailable("The original folder no longer exists.")])
        #expect(FileManager.default.fileExists(atPath: fixture.trashURL("node_modules").path))
    }

    @Test("only trashed results are restored; removed, skipped and failed ones are left out")
    func onlyTrashedResultsAreConsidered() throws {
        let fixture = try RestoreFixture()
        defer { fixture.remove() }
        let trashed = try fixture.trash("node_modules")
        let others = [
            CandidateResult(path: fixture.originalURL("dist").path, outcome: .removed),
            CandidateResult(path: fixture.originalURL(".next").path, outcome: .skipped(reason: "In use.")),
            CandidateResult(path: fixture.originalURL("build").path, outcome: .failed(message: "Nope."))
        ]

        let restored = TrashRestorer().restore(others + [trashed])

        #expect(restored == [TrashRestorer.Result(path: trashed.path, outcome: .restored)])
    }

    @Test("rename errors map to plain outcomes")
    func errnoMapping() {
        let denied = "macOS didn't allow BranchSpace to move it back — use Show in Trash and Finder's Put Back."
        #expect(TrashRestorer.outcome(forRenameErrno: EEXIST) == .conflict("Something already exists at the original location."))
        #expect(TrashRestorer.outcome(forRenameErrno: EPERM) == .failed(denied))
        #expect(TrashRestorer.outcome(forRenameErrno: EACCES) == .failed(denied))
        #expect(TrashRestorer.outcome(forRenameErrno: EXDEV) == .failed(String(cString: strerror(EXDEV))))
    }

    @Test("each outcome has a message; a restore has none")
    func outcomeMessages() {
        #expect(TrashRestorer.Outcome.restored.message == nil)
        #expect(TrashRestorer.Outcome.unavailable("No longer in the Trash.").message == "No longer in the Trash.")
        #expect(TrashRestorer.Outcome.conflict("Something already exists at the original location.").message == "Something already exists at the original location.")
        #expect(TrashRestorer.Outcome.failed("Boom.").message == "Boom.")
    }
}

/// A project folder and a stand-in Trash folder under one temporary directory.
private struct RestoreFixture {
    let base: URL
    let project: URL
    let trash: URL

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrashRestorerTests-\(UUID().uuidString)", isDirectory: true)
        project = base.appendingPathComponent("project", isDirectory: true)
        trash = base.appendingPathComponent("FakeTrash", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    }

    func originalURL(_ name: String) -> URL { project.appendingPathComponent(name, isDirectory: true) }
    func trashURL(_ name: String) -> URL { trash.appendingPathComponent(name, isDirectory: true) }

    /// Creates `name` in the project, "trashes" it by moving it into the stand-in Trash, and returns the result the
    /// executor would have recorded, with the item's device and inode in the Trash.
    func trash(_ name: String) throws -> CandidateResult {
        let original = originalURL(name)
        try FileManager.default.createDirectory(at: original, withIntermediateDirectories: false)
        try Data("x".utf8).write(to: original.appendingPathComponent("marker"))
        try FileManager.default.moveItem(at: original, to: trashURL(name))
        var info = stat()
        guard lstat(trashURL(name).path, &info) == 0 else { throw CocoaError(.fileReadUnknown) }
        return CandidateResult(path: original.path, outcome: .trashed(
            trashPath: trashURL(name).path,
            device: Int64(info.st_dev),
            inode: UInt64(info.st_ino)
        ))
    }

    func remove() {
        try? FileManager.default.removeItem(at: base)
    }
}
