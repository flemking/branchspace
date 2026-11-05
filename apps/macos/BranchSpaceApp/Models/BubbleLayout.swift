import CoreGraphics
import Foundation

/// Packs circles whose areas follow the given values into a rectangle, largest in the middle, none overlapping: the
/// Space Lens bubble map. Pure geometry, so it is tested without a screen.
///
/// Each circle is placed touching two already placed ones, at the spot closest to the center that overlaps nothing
/// (the usual greedy front packing). Then the whole cluster is scaled to fit and centered.
enum BubbleLayout {
    struct Bubble: Equatable {
        let center: CGPoint
        let radius: CGFloat
    }

    /// One bubble per value, in the same order. Values should be sorted largest first for the tightest packing;
    /// zero and negative values get a zero-size bubble.
    static func pack(_ values: [Double], in size: CGSize, spacing: CGFloat = 3) -> [Bubble] {
        guard !values.isEmpty, size.width > 0, size.height > 0 else { return [] }
        let radii = values.map { $0 > 0 ? sqrt($0) : 0 }
        guard let largest = radii.max(), largest > 0 else {
            return values.map { _ in Bubble(center: CGPoint(x: size.width / 2, y: size.height / 2), radius: 0) }
        }
        // A gap proportional to the largest bubble, so it survives the final scaling roughly as `spacing` points.
        let shortSide = max(Double(min(size.width, size.height)), 1)
        let gap = largest * Double(spacing) / shortSide * 2

        var centers = [Point?](repeating: nil, count: radii.count)
        var placed: [Int] = []

        func fits(_ point: Point, _ radius: Double) -> Bool {
            for j in placed {
                guard let other = centers[j] else { continue }
                if hypot(point.x - other.x, point.y - other.y) < radius + radii[j] + gap - 1e-9 { return false }
            }
            return true
        }

        for index in radii.indices {
            let radius = radii[index]
            guard radius > 0 else { continue }
            if placed.isEmpty {
                centers[index] = Point(x: 0, y: 0)
            } else if placed.count == 1, let first = centers[placed[0]] {
                centers[index] = Point(x: first.x + radii[placed[0]] + radius + gap, y: first.y)
            } else {
                var best: Point?
                var bestDistance = Double.greatestFiniteMagnitude
                for a in 0..<placed.count {
                    for b in (a + 1)..<placed.count {
                        let j = placed[a], k = placed[b]
                        guard let pj = centers[j], let pk = centers[k] else { continue }
                        for candidate in tangentPoints(pj, radii[j] + radius + gap, pk, radii[k] + radius + gap) {
                            let distance = hypot(candidate.x, candidate.y)
                            if distance < bestDistance, fits(candidate, radius) {
                                bestDistance = distance
                                best = candidate
                            }
                        }
                    }
                }
                if best == nil {
                    // Nothing fits between two neighbors (it shouldn't happen): put it just outside the cluster.
                    let outer = placed.compactMap { j in centers[j].map { hypot($0.x, $0.y) + radii[j] } }.max() ?? 0
                    best = Point(x: outer + radius + gap, y: 0)
                }
                centers[index] = best
            }
            placed.append(index)
        }

        // Scale the cluster's bounding box to fit the rectangle, centered.
        var minX = Double.greatestFiniteMagnitude, minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude
        for j in placed {
            guard let point = centers[j] else { continue }
            minX = min(minX, point.x - radii[j]); maxX = max(maxX, point.x + radii[j])
            minY = min(minY, point.y - radii[j]); maxY = max(maxY, point.y + radii[j])
        }
        let width = max(maxX - minX, 1e-9), height = max(maxY - minY, 1e-9)
        let scale = min(Double(size.width) / width, Double(size.height) / height)
        let offsetX = (Double(size.width) - width * scale) / 2
        let offsetY = (Double(size.height) - height * scale) / 2

        return radii.indices.map { index in
            guard let point = centers[index] else {
                return Bubble(center: CGPoint(x: size.width / 2, y: size.height / 2), radius: 0)
            }
            return Bubble(
                center: CGPoint(x: CGFloat((point.x - minX) * scale + offsetX), y: CGFloat((point.y - minY) * scale + offsetY)),
                radius: CGFloat(radii[index] * scale)
            )
        }
    }

    /// A point in the packing's own coordinates, in Double so no math mixes CGFloat in.
    struct Point: Equatable {
        var x: Double
        var y: Double
    }

    /// The (up to two) centers at distance `a` from `p` and `b` from `q`.
    static func tangentPoints(_ p: Point, _ a: Double, _ q: Point, _ b: Double) -> [Point] {
        let dx = q.x - p.x, dy = q.y - p.y
        let d = hypot(dx, dy)
        guard d > 0, d <= a + b, d >= abs(a - b) else { return [] }
        let x = (a * a - b * b + d * d) / (2 * d)
        let h2 = a * a - x * x
        guard h2 >= 0 else { return [] }
        let h = sqrt(h2)
        let ux = dx / d, uy = dy / d
        let base = Point(x: p.x + x * ux, y: p.y + x * uy)
        return [
            Point(x: base.x - h * uy, y: base.y + h * ux),
            Point(x: base.x + h * uy, y: base.y - h * ux)
        ]
    }
}
