import Foundation
import Testing
@testable import BranchSpaceModels

@Suite("Scan skip list")
struct ScanSkipListTests {
    private let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)

    @Test("a folder named Library under a fake home is not special; only the real ~/Library is skipped")
    func onlyTheRealHomeLibraryIsSkipped() {
        let fakeHome = URL(fileURLWithPath: "/tmp/fixture/fake-home", isDirectory: true)
        let skipList = ScanSkipList(scanRoot: fakeHome, homeDirectory: home)

        #expect(skipList.shouldSkip(fakeHome.appendingPathComponent("Library")) == false)
        #expect(skipList.shouldSkip(fakeHome.appendingPathComponent(".Trash")) == false)
        #expect(skipList.shouldSkip(home.appendingPathComponent("Library")) == true)
        #expect(skipList.shouldSkip(home.appendingPathComponent(".Trash")) == true)
    }

    @Test("scanning the home folder skips ~/Library and ~/.Trash but not the projects beside them")
    func homeScanSkipsLibraryAndTrash() {
        let skipList = ScanSkipList(scanRoot: home, homeDirectory: home)

        #expect(skipList.shouldSkip(home.appendingPathComponent("Library")))
        #expect(skipList.shouldSkip(home.appendingPathComponent(".Trash")))
        #expect(skipList.shouldSkip(home.appendingPathComponent("Developer")) == false)
        #expect(skipList.shouldSkip(home.appendingPathComponent("Library/Mobile Documents")) == false)
    }

    @Test("scanning the home folder leaves tools' hidden folders alone but finds agents' worktrees")
    func homeScanSkipsToolFolders() {
        for root in [home, URL(fileURLWithPath: "/Users"), URL(fileURLWithPath: "/")] {
            let skipList = ScanSkipList(scanRoot: root, homeDirectory: home)
            for tool in [".nvm", ".nvm/versions/node", ".oh-my-zsh", ".pyenv", ".codex/plugins", ".cursor/extensions", ".config/nvim"] {
                #expect(skipList.shouldSkip(home.appendingPathComponent(tool)), "\(tool) should be skipped")
            }
            for kept in [".codex", ".codex/worktrees", ".codex/worktrees/6362/app", ".cursor/worktrees/x", ".config/superpowers", "Developer", "Developer/app/.claude/worktrees"] {
                #expect(!skipList.shouldSkip(home.appendingPathComponent(kept)), "\(kept) should be scanned")
            }
            #expect(skipList.isHome(home))
            #expect(!skipList.isHome(home.appendingPathComponent("Developer")))
        }
        // Choosing a tool's folder yourself still works, and a project scan elsewhere is unchanged.
        let chosen = ScanSkipList(scanRoot: home.appendingPathComponent(".nvm"), homeDirectory: home)
        #expect(!chosen.shouldSkip(home.appendingPathComponent(".nvm/versions")))
        #expect(!chosen.isHome(home))
    }

    @Test("scanning / skips the system folders and mounted volumes")
    func rootScanSkipsSystemFolders() {
        let skipList = ScanSkipList(scanRoot: URL(fileURLWithPath: "/"), homeDirectory: home)

        for path in ["/System", "/Library", "/private", "/usr", "/bin", "/sbin", "/Volumes"] {
            #expect(skipList.shouldSkip(URL(fileURLWithPath: path)), "\(path) should be skipped")
        }
        #expect(skipList.shouldSkip(URL(fileURLWithPath: "/Users")) == false)
        #expect(skipList.shouldSkip(URL(fileURLWithPath: "/opt")) == false)
    }

    @Test("a location is not skipped when the scan root is itself inside it")
    func rootInsideSkippedLocationIsHonored() {
        let root = home.appendingPathComponent("Library/Developer/Projects", isDirectory: true)
        let skipList = ScanSkipList(scanRoot: root, homeDirectory: home)
        #expect(skipList.shouldSkip(home.appendingPathComponent("Library")) == false)

        let volumeRoot = URL(fileURLWithPath: "/Volumes/External/Code", isDirectory: true)
        #expect(ScanSkipList(scanRoot: volumeRoot, homeDirectory: home).shouldSkip(URL(fileURLWithPath: "/Volumes")) == false)
        #expect(ScanSkipList(scanRoot: URL(fileURLWithPath: "/Volumes"), homeDirectory: home).shouldSkip(URL(fileURLWithPath: "/Volumes")) == false)
    }

    @Test("path decisions ignore trailing slashes and dot segments")
    func standardizesPaths() {
        let skipList = ScanSkipList(scanRoot: home, homeDirectory: home)
        #expect(skipList.shouldSkip(URL(fileURLWithPath: "/Users/tester/Developer/../Library/")))
    }
}
