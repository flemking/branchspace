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
