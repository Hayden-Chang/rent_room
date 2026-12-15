import Foundation
import Observation

@MainActor @Observable final class CapacityController {
    private(set) var activity = CapacityActivity.idle
    private(set) var error = ""
    private(set) var products: [MembershipPlan: CapacityProduct] = [:]
    @ObservationIgnored private weak var workspace: AppWorkspace?
    @ObservationIgnored private let storefront: any CapacityStorefront
    @ObservationIgnored private var identityEpoch = 0
    @ObservationIgnored private var identity: PurchaseIdentity?
    @ObservationIgnored private var finished: Set<String> = []
    @ObservationIgnored private var pending = false
    @ObservationIgnored private var awaitingApproval = false

    init(workspace: AppWorkspace, storefront: any CapacityStorefront) {
        self.workspace = workspace; self.storefront = storefront
    }
    func identityChanged() {
        identityEpoch += 1
        identity = nil; products = [:]; pending = false; awaitingApproval = false; error = ""; activity = .idle
    }
    func start() {
        storefront.observe { [weak self] transaction in
            guard let self, PurchaseLedger.recognizes(transaction.productID) else { return }
            guard let identity = self.identity, self.matches(transaction, identity) else {
                await self.refreshMembership()
                return
            }
            do {
                try await self.confirm(transaction, identity: identity)
                if self.current(identity) {
                    self.pending = self.awaitingApproval; self.error = ""
                    if !self.activity.busy { self.activity = self.pending ? .pending : .idle }
                }
            } catch {
                if self.current(identity) {
                    self.pending = true; self.error = error.localizedDescription
                    if !self.activity.busy { self.activity = .pending }
                }
            }
        }
    }
    func stop() { storefront.stopObserving() }
    func refreshMembership() async {
        guard !activity.busy else { return }
        let epoch = identityEpoch
        do {
            let transactions = try await storefront.transactions(synchronize: false)
            guard epoch == identityEpoch, !activity.busy,
                  transactions.contains(where: { PurchaseLedger.recognizes($0.productID) }) || workspace?.purchaseBalance != nil else { return }
            let value = try await prepare()
            guard !activity.busy, current(value), let workspace else { return }
            try workspace.recordPurchases(transactions, identity: value)
            for transaction in transactions where matches(transaction, value) {
                try await acknowledge(transaction, identity: value)
            }
            guard epoch == identityEpoch, current(value), !activity.busy else { return }
            pending = awaitingApproval
            activity = pending ? .pending : .idle
        } catch { return }
    }
    func load() async {
        guard !activity.busy else { return }
        activity = .loading; error = ""
        defer { activity = pending ? .pending : .idle }
        do {
            let identity = try await reconcile(synchronize: false)
            try await refreshProducts(identity)
            if products.isEmpty, workspace?.membershipStatus.unlimited != true { error = "会员方案暂不可用，请稍后重试" }
        } catch is CancellationError {} catch { products = [:]; self.error = error.localizedDescription }
    }
    private func refreshProducts(_ identity: PurchaseIdentity) async throws {
        let epoch = identityEpoch
        let offers = try? await storefront.products(for: MembershipPlan.allCases.map(\.productID))
        guard epoch == identityEpoch, current(identity) else { throw CancellationError() }
        try Task.checkCancellation()
        var loaded: [MembershipPlan: CapacityProduct] = [:]
        for product in offers ?? [] where !product.displayPrice.isEmpty {
            if let plan = MembershipPlan(productID: product.id) { loaded[plan] = product }
        }
        products = loaded
    }
    func purchase(_ plan: MembershipPlan = .year) async {
        guard !activity.busy, !pending, let product = products[plan], let buyer = identity,
              workspace?.membershipStatus.canPurchase(plan) == true else { return }
        activity = .purchasing; error = ""
        defer { activity = pending ? .pending : .idle }
        do {
            let identity = try await reconcile(synchronize: false)
            guard buyer.account == identity.account, products[plan]?.id == product.id,
                  workspace?.membershipStatus.canPurchase(plan) == true else { return }
            try await refreshProducts(identity)
            guard !pending, workspace?.membershipStatus.canPurchase(plan) == true else { return }
            guard let currentProduct = products[plan] else {
                error = "会员方案暂不可用，请稍后重试"
                return
            }
            guard currentProduct.displayPrice == product.displayPrice else {
                error = "价格已更新，请确认后重新购买"
                return
            }
            let started = Date().timeIntervalSince1970
            switch try await storefront.purchase(currentProduct, accountToken: identity.accountToken) {
            case .cancelled: break
            case .pending:
                if current(identity) {
                    pending = true; awaitingApproval = true
                    _ = try? workspace?.store.call("reviewPurchasePending", ["value": .string("approval:\(started)")])
                }
            case .verified(let transaction):
                guard current(identity) else { return }
                if transaction.productID != product.id {
                    // A change of subscription duration can take effect at the next renewal.
                    // Keep the verified current term. Only the new transaction can grant the next one.
                    guard plan != .lifetime, matches(transaction, identity),
                          workspace?.repeatsCurrentSubscription(transaction) == true else {
                        throw CoreFailure(message: "会员购买记录无效，请恢复购买")
                    }
                    return
                }
                pending = true
                _ = try? workspace?.store.call("reviewPurchasePending", ["value": .string(transaction.id)])
                try await confirm(transaction, identity: identity, requestReview: true)
                if current(identity) { pending = awaitingApproval }
            }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    func restore() async {
        guard !activity.busy else { return }
        activity = .restoring; error = ""
        defer { activity = pending ? .pending : .idle }
        do { _ = try await reconcile(synchronize: true) }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func current(_ value: PurchaseIdentity) -> Bool { identity?.account == value.account }
    private func prepare(refresh: Bool = false) async throws -> PurchaseIdentity {
        let epoch = identityEpoch
        let value = try await storefront.identity(refresh: refresh).validated()
        guard epoch == identityEpoch else { throw CancellationError() }
        try Task.checkCancellation()
        if let old = identity, old.account != value.account {
            products = [:]; pending = false; awaitingApproval = false
        }
        identity = value
        if let workspace, let cached = workspace.purchaseBalance, cached.account != value.account {
            // A different verified Apple account cannot inherit this device's prior capacity.
            try workspace.recordPurchases([], identity: value, snapshotStartedAt: workspace.purchaseRevision)
        }
        return value
    }
    @discardableResult private func reconcile(synchronize: Bool) async throws -> PurchaseIdentity {
        let value = try await prepare(refresh: synchronize)
        let revision = workspace?.purchaseRevision ?? 0
        let transactions = try await storefront.transactions(synchronize: synchronize)
        guard current(value) else { throw CancellationError() }
        let confirmed = try await prepare()
        guard current(value), confirmed.account == value.account, let workspace else { throw CancellationError() }
        try workspace.recordPurchases(transactions, identity: confirmed, snapshotStartedAt: revision)
        for transaction in transactions where matches(transaction, confirmed) {
            try await acknowledge(transaction, identity: confirmed)
        }
        pending = awaitingApproval
        return confirmed
    }
    private func matches(_ transaction: CapacityTransaction, _ identity: PurchaseIdentity) -> Bool {
        // Old purchases may have no appAccountToken; Apple's signed appTransactionID
        // establishes ownership without creating an app account or a new device identity.
        PurchaseLedger.recognizes(transaction.productID) && transaction.environment == identity.environment
            && transaction.appTransactionID == identity.appTransactionID
    }
    private func confirm(_ transaction: CapacityTransaction, identity: PurchaseIdentity, requestReview: Bool = false) async throws {
        guard current(identity), matches(transaction, identity), let workspace else {
            throw CoreFailure(message: "请使用购买时的 App Store 账号恢复购买")
        }
        try workspace.recordPurchases([transaction], identity: identity)
        try await acknowledge(transaction, identity: identity, requestReview: requestReview)
    }
    private func acknowledge(_ transaction: CapacityTransaction, identity: PurchaseIdentity, requestReview: Bool = false) async throws {
        guard current(identity) else { throw CancellationError() }
        let pendingReview = workspace?.store.state["iosReview"]["pendingPurchase"].string ?? ""
        let approvalStarted = pendingReview.hasPrefix("approval:") ? Double(pendingReview.dropFirst(9)) : nil
        let approvedNewPurchase = approvalStarted.map { start in transaction.purchaseDate.map { $0.timeIntervalSince1970 >= start } ?? false } ?? false
        if workspace?.isActivePurchase(transaction.id) == true, transaction.revocationDate == nil, requestReview || pendingReview == transaction.id || approvedNewPurchase {
            _ = try? workspace?.store.call("reviewPurchaseConfirmed")
            awaitingApproval = false
        }
        let key = identity.account + ":" + transaction.id
        guard finished.insert(key).inserted else { return }
        // Both the ledger and capacity cache are already durable at this point.
        await storefront.finish(transaction)
    }
}
