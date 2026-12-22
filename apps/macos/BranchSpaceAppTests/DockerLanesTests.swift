import Foundation
import Testing
@testable import BranchSpaceApp
import DeveloperData

@Suite("Docker lanes")
struct DockerLanesTests {
    private let anonymous = String(repeating: "ab", count: 32)

    private var inventory: DockerInventory {
        let json = """
        {"Images":[
          {"ID":"sha256:aaa","Repository":"postgres","Tag":"16","Containers":"1","Size":"400MB","SharedSize":"100MB","UniqueSize":"300MB","CreatedSince":"2 weeks ago"},
          {"ID":"sha256:bbb","Repository":"php","Tag":"8.3","Containers":"0","Size":"700MB","SharedSize":"100MB","UniqueSize":"600MB","CreatedSince":"7 days ago"},
          {"ID":"sha256:bbb","Repository":"php","Tag":"latest","Containers":"0","Size":"700MB","SharedSize":"100MB","UniqueSize":"600MB","CreatedSince":"7 days ago"},
          {"ID":"sha256:ccc","Repository":"<none>","Tag":"<none>","Containers":"0","Size":"200MB","SharedSize":"0B","UniqueSize":"200MB","CreatedSince":"4 months ago"}],
         "Containers":[
          {"ID":"1","Names":"db","Image":"postgres:16","State":"running","Status":"Up","Size":"10MB"},
          {"ID":"2","Names":"old","Image":"postgres:16","State":"exited","Status":"Exited","Size":"5MB"}],
         "Volumes":[
          {"Name":"pgdata","Links":"1","Size":"1GB"},
          {"Name":"pgdata-old","Links":"0","Size":"2GB"},
          {"Name":"\(anonymous)","Links":"0","Size":"500MB"}],
         "BuildCache":[
          {"Size":"1GB","InUse":"false","Shared":"false","CreatedAt":"2026-09-01 10:00:00.5 +0000 UTC","LastUsedAt":"2026-10-01 10:00:00.123456789 +0000 UTC"},
          {"Size":"700MB","InUse":"false","Shared":"false","CreatedAt":"2026-11-10 22:44:59.526693937 +0000 UTC","LastUsedAt":""},
          {"Size":"3GB","InUse":"true","Shared":"false"}]}
        """
        return DockerInventory.parse(json)!
    }

    /// 2026-11-13: the first cache entry was last used six weeks before, the second made three days before.
    private let now = Date(timeIntervalSince1970: 1_794_528_000)

    @Test("the three figures add up to what Docker uses")
    func figures() {
        let lanes = DockerLanes(inventory, now: now)
        #expect(lanes.safeBytes == 1_000_000_000 + 700_000_000 + 600_000_000 + 200_000_000)
        #expect(lanes.checkBytes == 2_500_000_000)
        #expect(lanes.inUseBytes + lanes.safeBytes + lanes.checkBytes == lanes.totalBytes)
        #expect(lanes.kept.reduce(0) { $0 + $1.bytes } == lanes.inUseBytes, "the kept lane is exactly the in-use figure")
    }

    @Test("safe lane: spare build cache first, then one row per unused image; in-use images never appear")
    func safeLane() {
        let lanes = DockerLanes(inventory, now: now)
        #expect(lanes.safe.map(\.id) == [DockerLanes.buildCacheID, DockerLanes.recentCacheID, "sha256:bbb", "sha256:ccc"])
        #expect(lanes.safe[2].name.hasSuffix("+1 more name"))
        #expect(lanes.selected(excluding: ["sha256:ccc"]).map(\.id) == [DockerLanes.buildCacheID, DockerLanes.recentCacheID, "sha256:bbb"])
    }

    @Test("recent build cache has its own row, so it can stay while the older cache goes; the prune says so")
    func staleCache() {
        let lanes = DockerLanes(inventory, now: now)
        #expect(lanes.safe.first?.bytes == 1_000_000_000)
        #expect(lanes.safe.first { $0.id == DockerLanes.recentCacheID }?.bytes == 700_000_000)
        #expect(inventory.buildCache.reclaimable.allSatisfy { $0.lastUsed != nil }, "fractional dates parse")
        let plan = DevDataCleaningPlan.dockerBuildCache(everything: false, unusedForDays: 7, estimatedBytes: 1)
        #expect(plan.commands.map(\.display) == ["docker builder prune -f --filter until=168h"])
    }

    @Test("check lane holds only volumes no container is attached to")
    func checkLane() {
        let lanes = DockerLanes(inventory, now: now)
        #expect(lanes.check.map(\.id) == ["pgdata-old", anonymous])
        #expect(lanes.check[1].name == "abab…abab")
    }

    @Test("volumes are ticked only by hand, and only unattached ones are removed, one unforced rm each")
    func volumeRemoval() throws {
        let lanes = DockerLanes(inventory, now: now)
        #expect(lanes.selectedVolumes([]).isEmpty, "nothing is pre-ticked")
        #expect(lanes.selectedVolumes(["pgdata", "pgdata-old", "gone"]).map(\.id) == ["pgdata-old"], "attached or missing names drop out")

        let plan = try #require(DevDataCleaningPlan.dockerVolumes(inventory.volumes))
        #expect(plan.commands.map(\.display) == ["docker volume rm pgdata-old", "docker volume rm \(anonymous)"])
        #expect(plan.estimatedBytes == 2_500_000_000)
        #expect(DevDataCleaningPlan.dockerVolumes(inventory.volumes.filter(\.isInUse)) == nil)
    }

    @Test("today's change needs both today and yesterday")
    func todayChange() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        #expect(DockerLanes.todayChange([TrendPoint(date: today, value: 5)], now: now, calendar: calendar) == nil)
        let change = DockerLanes.todayChange([TrendPoint(date: yesterday, value: 7e9), TrendPoint(date: today, value: 10.1e9)],
                                             now: now, calendar: calendar)
        #expect(change == 3.1e9)
        #expect(DockerLanes.changeText(3.1e9).hasPrefix("+"))
        #expect(DockerLanes.changeText(-8e8).hasPrefix("−"))
        #expect(DockerLanes.changeText(0) == "No change today")
    }

    @Test("every item: unused images and build cache start ticked, unattached volumes tick by hand, the rest is locked")
    func everyItem() {
        let lanes = DockerLanes(inventory, now: now)
        func items(_ tab: DockerEveryItem.Tab) -> [DockerEveryItem.Item] { DockerEveryItem.items(tab, inventory: inventory, lanes: lanes) }
        #expect(items(.images).map(\.tick) == [.safe, .safe, .locked])
        #expect(items(.images).last?.status == .inUse)
        #expect(items(.containers).allSatisfy { $0.tick == .locked })
        #expect(items(.containers).map(\.status) == [.running, .stopped])
        #expect(items(.volumes).map(\.tick) == [.volume, .volume, .locked])
        #expect(items(.volumes).last?.id == "pgdata")
        #expect(items(.buildCache).map(\.status) == [.unused, .recent, .inUse])
        #expect(items(.buildCache).filter { $0.tick != .locked }.map(\.id) == [DockerLanes.buildCacheID, DockerLanes.recentCacheID])
    }

    @Test("Docker can't prune only recent cache, so recent is never ticked without the older cache")
    @MainActor func cacheTicks() {
        let docker = DockerController(reader: { nil })
        docker.setSafe(DockerLanes.buildCacheID, false)
        #expect(docker.deselected == [DockerLanes.buildCacheID, DockerLanes.recentCacheID])
        docker.setSafe(DockerLanes.recentCacheID, true)
        #expect(docker.deselected.isEmpty)
        docker.setSafe(DockerLanes.recentCacheID, false)
        #expect(docker.deselected == [DockerLanes.recentCacheID], "the older cache can still go by itself")
    }

    @Test("the cache chart spans the last 14 days, labelled from how far back history goes")
    func cacheAxis() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        func daysAgo(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: calendar.startOfDay(for: now))! }
        let points = [20, 13, 5, 0].map { TrendPoint(date: daysAgo($0), value: 1) }
        #expect(DockerLanes.lastTwoWeeks(points, now: now, calendar: calendar).map(\.date) == [daysAgo(13), daysAgo(5), daysAgo(0)])
        #expect(DockerLanes.axisStart(daysAgo(13), now: now, calendar: calendar) == "2 weeks ago")
        #expect(DockerLanes.axisStart(daysAgo(5), now: now, calendar: calendar) == "5 days ago")
        #expect(DockerLanes.axisStart(daysAgo(1), now: now, calendar: calendar) == "Yesterday")
        #expect(DockerLanes.axisStart(daysAgo(0), now: now, calendar: calendar) == "Today")
    }
}
