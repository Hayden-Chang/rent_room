#if DEBUG
import SwiftUI

struct MembershipReviewHost: View {
    @State private var status = MembershipStatus.free(2)
    @State private var activity = CapacityActivity.idle
    @State private var error = ""
    @State private var available = true
    @State private var fromCreation = false
    @State private var event = ""
    @State private var hasPack = false
    @State private var expiredCredits = 0
    @State private var subscriptionAlongsideLifetime = false
    private var english: Bool { AppLanguage.shared.value == .english }

    var body: some View {
        NavigationStack {
            ScrollView {
                MembershipSurface(status: status, prices: available ? prices : [:], activity: activity,
                                  error: error, fromCreation: fromCreation, hasCreditPack: hasPack,
                                  expiredCredits: expiredCredits, subscriptionAlongsideLifetime: subscriptionAlongsideLifetime, purchase: { plan in
                    event = plan.rawValue
                    activity = .purchasing
                }, restore: {
                    event = "restore"
                    activity = .restoring
                }, manage: { event = "manage" })
                .padding(20)
                Text(event).font(.caption).accessibilityIdentifier("review.membership.event")
            }
            .background(.white)
            .navigationTitle(english ? "Property membership" : "房源会员").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("预览") {
                        Button("免费") { reset() }
                        Button("英文") { reset(); AppLanguage.shared.value = .english }
                        Button("用完") { reset(); status = .free(0); fromCreation = true }
                        Button("已到期") { reset(); status = .expired }
                        Button("订阅中") { reset(); status = .active(.year, Date(timeIntervalSince1970: 1830297600)) }
                        Button("已买断") { reset(); status = .lifetime(legacy: false) }
                        Button("老用户") { reset(); hasPack = true; status = .free(8) }
                        Button("到期有余额") { reset(); expiredCredits = 6; status = .expired }
                        Button("买断有订阅") { reset(); subscriptionAlongsideLifetime = true; status = .lifetime(legacy: false) }
                        Button("待确认") { reset(); activity = .pending }
                        Button("不可用") { reset(); available = false }
                        Button("恢复失败") { reset(); error = "购买记录暂时无法确认，请稍后重试" }
                    }.accessibilityIdentifier("review.membership.state")
                }
            }
        }.tint(XJTheme.primary)
    }

    private var prices: [MembershipPlan: String] {
        english ? [.week: "$0.99", .year: "$3.99", .lifetime: "$7.99"]
                : [.week: "¥6", .year: "¥24", .lifetime: "¥48"]
    }

    private func reset() {
        AppLanguage.shared.value = .chinese
        hasPack = false; expiredCredits = 0; subscriptionAlongsideLifetime = false
        available = true; fromCreation = false; status = .free(2); activity = .idle; error = ""; event = ""
    }
}
#endif
