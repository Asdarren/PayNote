import Foundation

enum StatisticsRange: String, CaseIterable, Identifiable {
    case week
    case month
    case year
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: "按周"
        case .month: "按月"
        case .year: "按年"
        case .custom: "自定义"
        }
    }
}
