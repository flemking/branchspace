import Foundation
import Testing
@testable import BranchSpaceApp

@Suite("Redesign charts")
struct RedesignChartTests {
    @Test("the treemap fills the rect without overlaps, areas proportional to values, in input order")
    func treemapLayout() {
        let values: [Double] = [25.1, 14.7, 4.8, 4.0, 3.6, 3.6, 3.1, 2.5, 0, 1.2]
        let bounds = CGRect(x: 0, y: 0, width: 900, height: 500)
        let rects = TreemapLayout.rects(for: values, in: bounds)
        #expect(rects.count == values.count)
        #expect(rects[8] == .zero)
        let total = values.reduce(0, +)
        for (value, rect) in zip(values, rects) where value > 0 {
            let expected = Double(bounds.width * bounds.height) * value / total
            #expect(abs(Double(rect.width * rect.height) - expected) < 1)
            #expect(bounds.insetBy(dx: -0.5, dy: -0.5).contains(rect))
        }
        for i in rects.indices where values[i] > 0 {
            for j in rects.indices where j > i && values[j] > 0 {
                #expect(rects[i].intersection(rects[j]).width * rects[i].intersection(rects[j]).height < 1)
            }
        }
    }

    @Test("an empty or zero treemap yields empty rects")
    func treemapEmpty() {
        #expect(TreemapLayout.rects(for: [], in: CGRect(x: 0, y: 0, width: 10, height: 10)).isEmpty)
        #expect(TreemapLayout.rects(for: [0, 0], in: CGRect(x: 0, y: 0, width: 10, height: 10)) == [.zero, .zero])
    }
}
