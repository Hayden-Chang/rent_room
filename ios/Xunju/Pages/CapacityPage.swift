import SwiftUI
import StoreKit

struct CapacityPage: View {
    let workspace: AppWorkspace
    var continued: ((JSONValue) -> Void)? = nil
    @State private var resuming = false
    @State private var managing = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            MembershipSurface(status: workspace.membershipStatus,
                prices: workspace.billing.products.mapValues(\.displayPrice),
                activity: workspace.billing.activity, error: AppCopy.text(workspace.billing.error),
                fromCreation: continued != nil && workspace.store.state["xiaoda"]["intent"]["kind"].string == "create",
                hasCreditPack: workspace.store.capacity.packs > 0,
                expiredCredits: workspace.store.capacity.remaining,
                subscriptionAlongsideLifetime: (workspace.purchaseBalance?.subscriptionEnd ?? .distantPast) > Date(),
                purchase: { plan in Task { await workspace.billing.purchase(plan) } },
                restore: { Task { await workspace.billing.restore() } }, manage: { managing = true })
                .padding(20).frame(maxWidth: .infinity)
        }.background(.white).miniNavigation(AppCopy.text("房源会员"), background: .white, back: {
            if continued == nil || workspace.perform({ try workspace.store.call("cancelHouseAction") }) { dismiss() }
        })
            .task {
                workspace.billing.start()
                await workspace.billing.load()
                resume()
            }
            .onChange(of: workspace.billing.activity) { _, _ in resume() }
            .onChange(of: workspace.membershipStatus) { _, _ in resume() }
            .manageSubscriptionsSheet(isPresented: $managing)
            .onChange(of: managing) { _, shown in
                if !shown { Task { await workspace.billing.load() } }
            }
            .modifier(AppReviewPrompt(workspace: workspace, ready: continued == nil
                && workspace.billing.activity == .idle && workspace.billing.error.isEmpty))
    }
    private func resume() {
        guard !resuming, continued != nil, workspace.billing.activity == .idle, workspace.billing.error.isEmpty,
              workspace.canCreateHouse, workspace.store.state["xiaoda"]["intent"] != .null else { return }
        resuming = true
        if !workspace.perform({ let result = try workspace.store.call("finishHouseAction"); continued?(result); dismiss() }) { resuming = false }
    }
}
