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

@Suite("Free-space forecast")
struct ForecastTests {
    private func points(_ values: [Double]) -> [TrendPoint] {
        values.enumerated().map { TrendPoint(date: Date(timeIntervalSince1970: Double($0.offset) * 86_400), value: $0.element) }
    }

    @Test("losing 2 GB a day with 20 GB left is full in 10 days, and the line ends at zero")
    func filling() {
        let gb = 1_000_000_000.0
        let history = points([30, 28, 26, 24, 22, 20].map { $0 * gb })
        #expect(Forecast.daysUntilFull(history) == 10)
        #expect(Forecast.line(history).last?.value == 0)
    }

    @Test("free space that holds or grows has no forecast; fewer than 3 days has none either")
    func notFilling() {
        #expect(Forecast.daysUntilFull(points([20, 21, 22, 22])) == nil)
        #expect(Forecast.daysUntilFull(points([20, 10])) == nil)
        #expect(Forecast.line(points([20, 21, 22])).isEmpty)
    }
}
