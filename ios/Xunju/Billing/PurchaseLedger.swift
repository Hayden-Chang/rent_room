import Foundation

/// A snapshot of verified Apple history, kept separately from house backups.
/// Revisions are local serialization markers, not server-provided entitlements.
struct PurchaseLedger: Codable {
    static let productID = "com.keeline.xunju.ios.capacity10"
    static func recognizes(_ id: String) -> Bool {
        id == productID || MembershipPlan(productID: id) != nil
    }
    struct Entry: Codable { let transaction: CapacityTransaction; let revision: Int }
    let account: String
    let environment: String
    var revision: Int = 0
    var entries: [String: Entry] = [:]
    var retiredFreeCredits: Bool?
    // Older ledgers retired free credit even for an ordinary ten-credit pack.
    // Only a membership can do so. Keep that fact after an empty restore.
    var retiredByMembership: Bool?
    private var hasMembershipHistory: Bool {
        if let retiredByMembership { return retiredByMembership }
        if entries.isEmpty { return retiredFreeCredits == true }
        return entries.values.contains { MembershipPlan(productID: $0.transaction.productID) != nil }
    }

    func balance(policy: CapacityPolicy) throws -> CapacityBalance {
        var packs = 0
        var purchasedLifetime = false
        var subscription: (plan: MembershipPlan, end: Date)?
        for entry in entries.values {
            let transaction = entry.transaction
            guard transaction.quantity > 0, transaction.quantity <= 10_000,
                  Self.recognizes(transaction.productID), transaction.environment == environment else {
                throw CoreFailure(message: "购买记录无效，请恢复容量")
            }
            guard transaction.revocationDate == nil, transaction.isUpgraded != true else { continue }
            if transaction.productID == Self.productID {
                packs += transaction.quantity
            } else if let plan = MembershipPlan(productID: transaction.productID) {
                if plan == .lifetime { purchasedLifetime = true }
                else if let end = transaction.expirationDate, end > (subscription?.end ?? .distantPast) {
                    subscription = (plan, end)
                }
            }
        }
        let membership: MembershipStatus?
        if purchasedLifetime { membership = .lifetime(legacy: false) }
        else if let subscription { membership = .active(subscription.plan, subscription.end) }
        else { membership = hasMembershipHistory ? .expired : nil }
        return try CapacityBalance(account: account, environment: environment, packs: packs,
            limit: policy.freeLimit + packs * 10, revision: revision, capacity: policy,
            membership: membership, subscriptionEnd: subscription?.end).validated()
    }

    mutating func apply(_ transactions: [CapacityTransaction], identity: PurchaseIdentity,
                        snapshotStartedAt: Int?, minimumRevision: Int) throws {
        guard account == identity.account, environment == identity.environment else { throw CancellationError() }
        guard revision >= 0, minimumRevision >= 0, max(revision, minimumRevision) < Int.max else {
            throw CoreFailure(message: "购买记录版本无效，请恢复容量")
        }
        let nextRevision = max(revision, minimumRevision) + 1
        var updated: [String: Entry] = snapshotStartedAt == nil ? entries : [:]
        for transaction in transactions where Self.recognizes(transaction.productID) {
            guard transaction.environment == environment, transaction.appTransactionID == identity.appTransactionID,
                  !transaction.id.isEmpty, transaction.quantity > 0, transaction.quantity <= 10_000 else {
                throw CoreFailure(message: "请使用购买时的 App Store 账号恢复容量")
            }
            if let plan = MembershipPlan(productID: transaction.productID) {
                guard transaction.quantity == 1, (plan == .lifetime) == (transaction.expirationDate == nil),
                      transaction.expirationDate.map({ $0 > (transaction.purchaseDate ?? .distantPast) }) ?? true else {
                    throw CoreFailure(message: "会员购买记录无效，请恢复购买")
                }
            }
            if let old = updated[transaction.id] ?? entries[transaction.id],
               old.transaction.productID != transaction.productID { throw CoreFailure(message: "会员购买记录无效，请恢复购买") }
            if let old = updated[transaction.id] ?? entries[transaction.id],
               old.transaction.signedDate > transaction.signedDate ||
               (old.transaction.signedDate == transaction.signedDate && old.transaction.revocationDate != nil) {
                updated[transaction.id] = old
            } else {
                updated[transaction.id] = Entry(transaction: transaction, revision: nextRevision)
            }
        }
        if let started = snapshotStartedAt {
            // Transaction.updates may arrive while a full history is being enumerated.
            // Preserve those later writes even if the snapshot omitted the purchase.
            for (id, entry) in entries where entry.revision > started {
                if let snapshot = updated[id], snapshot.transaction.signedDate > entry.transaction.signedDate ||
                    (snapshot.transaction.signedDate == entry.transaction.signedDate && snapshot.transaction.revocationDate != nil) { continue }
                updated[id] = entry
            }
        }
        retiredByMembership = hasMembershipHistory || updated.values.contains {
            MembershipPlan(productID: $0.transaction.productID) != nil
        }
        retiredFreeCredits = retiredByMembership
        entries = updated; revision = nextRevision
    }
}

struct PurchaseLedgerStorage {
    let root: URL
    var url: URL { root.appending(path: "storekit-purchases.json") }
    func read() throws -> PurchaseLedger? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(PurchaseLedger.self, from: Data(contentsOf: url))
    }
    func write(_ ledger: PurchaseLedger) throws {
        try JSONEncoder().encode(ledger).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
