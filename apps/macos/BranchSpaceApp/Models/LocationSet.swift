import Foundation

/// The folders BranchSpace scans, primary first. A pure value so the overlap rules are tested on their own: a folder
/// inside a location is already covered, and a folder containing locations replaces them, so no project is ever scanned
/// (or cleaned) twice.
struct LocationSet: Equatable {
    enum Outcome: Equatable {
        /// The folder was added as a new location.
        case added(URL)
        /// The folder is `by`, or inside it, so it was already scanned.
        case alreadyIncluded(URL, by: URL)
        /// The folder contains these locations; it took their place.
        case replaced([URL], by: URL)
    }

    private(set) var locations: [URL]

    init(_ locations: [URL]) {
        self.locations = []
        for location in locations { _ = add(location) }
    }

    var primary: URL? { locations.first }
    var additional: [URL] { Array(locations.dropFirst()) }

    mutating func add(_ url: URL) -> Outcome {
        let candidate = Self.canonical(url)
        if let covering = locations.first(where: { Self.path($0, contains: candidate) }) {
            return .alreadyIncluded(candidate, by: covering)
        }
        let contained = locations.filter { Self.path(candidate, contains: $0) }
        guard let firstIndex = locations.firstIndex(where: { contained.contains($0) }) else {
            locations.append(candidate)
            return .added(candidate)
        }
        // Take the place of the first location it covers, so a covered primary is replaced by the new primary.
        locations.removeAll { contained.contains($0) }
        locations.insert(candidate, at: min(firstIndex, locations.count))
        return .replaced(contained, by: candidate)
    }

    /// Removes a location. The last one can't be removed: BranchSpace always has something to scan.
    @discardableResult
    mutating func remove(_ url: URL) -> Bool {
        let target = Self.canonical(url)
        guard locations.count > 1, let index = locations.firstIndex(of: target) else { return false }
        locations.remove(at: index)
        return true
    }

    static func canonical(_ url: URL) -> URL {
        URL(fileURLWithPath: url.standardizedFileURL.resolvingSymlinksInPath().path, isDirectory: true)
    }

    /// Whether `child` is `parent` or inside it, comparing whole path components.
    static func path(_ parent: URL, contains child: URL) -> Bool {
        let parentComponents = canonical(parent).pathComponents
        let childComponents = canonical(child).pathComponents
        return childComponents.count >= parentComponents.count
            && Array(childComponents.prefix(parentComponents.count)) == parentComponents
    }
}
