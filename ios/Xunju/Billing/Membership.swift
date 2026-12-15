import Foundation

enum MembershipPlan: String, CaseIterable, Codable, Sendable {
    case week, year, lifetime

    var productID: String { "com.keeline.xunju.ios.membership." + rawValue }

    init?(productID: String) {
        guard let plan = Self.allCases.first(where: { $0.productID == productID }) else { return nil }
        self = plan
    }
}

enum MembershipStatus: Equatable, Codable, Sendable {
    case free(Int), expired, active(MembershipPlan, Date), lifetime(legacy: Bool)

    func canPurchase(_ plan: MembershipPlan) -> Bool {
        switch current() {
        case .lifetime: false
        case .active(let subscribed, _): subscribed != plan
        case .free, .expired: true
        }
    }

    var unlimited: Bool {
        switch self {
        case .active, .lifetime: true
        case .free, .expired: false
        }
    }

    func current(at date: Date = Date()) -> Self {
        if case .active(_, let end) = self, end <= date { return .expired }
        return self
    }
}
