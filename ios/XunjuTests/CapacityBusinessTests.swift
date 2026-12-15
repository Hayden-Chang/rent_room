import XCTest
@testable import Xunju

@MainActor final class CapacityTestStorefront: CapacityStorefront {
    nonisolated static let testIdentity = PurchaseIdentity(appTransactionID: "9001", bundleID: "test.xunju", environment: "Sandbox", signedAppTransaction: "signed-app-proof")
    var purchaseIdentity = testIdentity
    var identityFails = false, historyFails = false, purchaseFails = false, productFails = false
    var historyGate: CheckedContinuation<Void, Never>?
    var historyStarted: (() -> Void)?
    var result: CapacityPurchaseResult?
    var outstanding: [CapacityTransaction] = [] // Full Apple history, including finished entries.
    var finished: [String] = []
    var syncs = 0, purchases = 0
    var displayPrice = "$1.99"
    var receive: (@MainActor (CapacityTransaction) async -> Void)?
    let accountToken = UUID()
    var transaction: CapacityTransaction { purchaseRecord(.year) }
    func purchaseRecord(_ plan: MembershipPlan, id: String = "10001") -> CapacityTransaction {
        CapacityTransaction(id: id, productID: plan.productID, accountToken: nil, environment: "Sandbox",
                            appTransactionID: purchaseIdentity.appTransactionID, purchaseDate: Date(),
                            expirationDate: plan == .lifetime ? nil : Date().addingTimeInterval(plan == .week ? 604800 : 31536000))
    }
    func identity(refresh: Bool) throws -> PurchaseIdentity {
        if identityFails { throw CoreFailure(message: "offline") }; return purchaseIdentity
    }
    func stopObserving() { receive = nil }
    func products(for ids: [String]) throws -> [CapacityProduct] {
        if productFails { throw CoreFailure(message: "商品暂不可用") }
        return ids.map { CapacityProduct(id: $0, displayPrice: displayPrice) }
    }
    func purchase(_ product: CapacityProduct, accountToken: UUID) throws -> CapacityPurchaseResult {
        purchases += 1
        if purchaseFails { throw CoreFailure(message: "购买凭证未通过校验") }
        let plan = try XCTUnwrap(MembershipPlan(productID: product.id))
        let value = result ?? .verified(purchaseRecord(plan))
        if case .verified(let transaction) = value { outstanding.append(transaction) }
        return value
    }
    func transactions(synchronize: Bool) async throws -> [CapacityTransaction] {
        if synchronize { syncs += 1 }
        if historyFails { throw CoreFailure(message: "购买历史未通过校验") }
        let snapshot = outstanding
        if historyStarted != nil { await withCheckedContinuation { historyGate = $0; historyStarted?() } }
        return snapshot
    }
    func finish(_ transaction: CapacityTransaction) { finished.append(transaction.id) }
    func observe(_ receive: @escaping @MainActor (CapacityTransaction) async -> Void) { self.receive = receive }
}

@MainActor final class CapacityBusinessTests: XCTestCase {
    private func fixture() throws -> (AppWorkspace, CapacityTestStorefront, VolatileSessionStorage) {
        let root = FileManager.default.temporaryDirectory.appending(path: "CapacityTests/\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let keychain = VolatileSessionStorage(), storefront = CapacityTestStorefront()
        return (try AppWorkspace(root: root, keychain: keychain, storefront: storefront), storefront, keychain)
    }
    func testChangedOrMissingPlatformPriceRequiresNewConfirmation() async throws {
        let (workspace, storefront, _) = try fixture()
        let billing = try XCTUnwrap(workspace.billing)
        await billing.load()
        XCTAssertEqual(billing.products[.year]?.displayPrice, "$1.99")
        storefront.displayPrice = "€8,49"
        await billing.purchase(.year)
        XCTAssertEqual(storefront.purchases, 0)
        XCTAssertEqual(billing.products[.year]?.displayPrice, "€8,49")
        XCTAssertFalse(billing.error.isEmpty)
        storefront.productFails = true
        await billing.purchase(.year)
        XCTAssertEqual(storefront.purchases, 0)
        XCTAssertTrue(billing.products.isEmpty)
        XCTAssertFalse(workspace.membershipStatus.unlimited)
        storefront.productFails = false
        await billing.load()
        await billing.purchase(.year)
        XCTAssertEqual(storefront.purchases, 1)
        XCTAssertTrue(workspace.membershipStatus.unlimited)
    }
    func testAllMembershipPlansGrantUnlimitedOnlyAfterMatchingPurchase() async throws {
        for plan in MembershipPlan.allCases {
            let (workspace, storefront, _) = try fixture()
            await workspace.billing.load()
            XCTAssertEqual(workspace.membershipStatus, .free(2))
            XCTAssertEqual(Set(workspace.billing.products.keys), Set(MembershipPlan.allCases))
            storefront.result = .verified(storefront.purchaseRecord(plan == .week ? .year : .week))
            await workspace.billing.purchase(plan)
            XCTAssertFalse(workspace.billing.error.isEmpty)
            XCTAssertEqual(workspace.membershipStatus, .free(2))
            XCTAssertTrue(storefront.finished.isEmpty)
            storefront.outstanding = []
            storefront.result = nil
            await workspace.billing.purchase(plan)
            XCTAssertTrue(workspace.membershipStatus.unlimited)
            XCTAssertEqual(storefront.outstanding.first?.productID, plan.productID)
            for number in 1...5 { _ = try workspace.store.add("房源\(number)") }
            XCTAssertTrue(workspace.canCreateHouse)
            await workspace.billing.purchase(plan)
            XCTAssertEqual(storefront.purchases, 2)
        }
    }
    func testExpirationRetiresUnusedFreePointsOfflineAndRenewalRestoresAccess() async throws {
        let (workspace, storefront, keychain) = try fixture()
        let house = try workspace.store.add("仍可编辑")
        XCTAssertEqual(workspace.membershipStatus, .free(1))
        let end = Date().addingTimeInterval(-10)
        var elapsed = storefront.purchaseRecord(.week)
        elapsed.purchaseDate = end.addingTimeInterval(-604800)
        elapsed.expirationDate = end
        XCTAssertEqual(MembershipStatus.active(.week, end).current(at: end), .expired)
        storefront.outstanding = [elapsed]
        await workspace.billing.refreshMembership()
        XCTAssertEqual(workspace.membershipStatus, .expired)
        XCTAssertFalse(workspace.canCreateHouse)
        XCTAssertThrowsError(try workspace.store.add("不可新增"))
        try workspace.store.answer(house, field: "f1_6", value: .string("2400"))
        let reopened = try AppWorkspace(root: workspace.scopes.root, keychain: keychain, storefront: storefront)
        XCTAssertEqual(reopened.store.house(house)["answers"]["f1_6"]["value"].string, "2400")
        XCTAssertEqual(reopened.store.capacity.remaining, 0)
        XCTAssertThrowsError(try reopened.store.add("重启后仍不可新增"))
        storefront.outstanding = []
        await reopened.billing.restore()
        XCTAssertEqual(reopened.membershipStatus, .expired)
        let renewed = storefront.purchaseRecord(.year, id: "10002")
        storefront.outstanding = [renewed, elapsed]
        await reopened.billing.refreshMembership()
        XCTAssertEqual(reopened.membershipStatus, .active(.year, try XCTUnwrap(renewed.expirationDate)))
        XCTAssertNoThrow(try reopened.store.add("续订后可新增"))
    }
    func testUpgradedRevokedAndInvalidPlansCannotGrantAccess() async throws {
        let (workspace, storefront, _) = try fixture()
        var upgraded = storefront.purchaseRecord(.year)
        upgraded.isUpgraded = true
        var revoked = storefront.purchaseRecord(.lifetime, id: "10002")
        revoked.revocationDate = Date()
        storefront.outstanding = [upgraded, revoked]
        await workspace.billing.restore()
        XCTAssertEqual(workspace.membershipStatus, .expired)
        var invalid = storefront.purchaseRecord(.week, id: "10003")
        invalid.expirationDate = nil
        storefront.outstanding = [invalid]
        await workspace.billing.restore()
        XCTAssertFalse(workspace.billing.error.isEmpty)
        XCTAssertFalse(workspace.canCreateHouse)
        XCTAssertFalse(storefront.finished.contains(invalid.id))
    }
    func testRepeatPurchasesHistoryAndReinstallRestoreExactlyOnce() async throws {
        let (workspace, storefront, keychain) = try fixture()
        storefront.outstanding = ["10001", "10002"].map { id in
            CapacityTransaction(id: id, productID: PurchaseLedger.productID, accountToken: nil,
                                environment: "Sandbox", appTransactionID: storefront.purchaseIdentity.appTransactionID)
        }
        await workspace.billing.refreshMembership()
        XCTAssertEqual(workspace.membershipStatus, .free(22))
        for number in 1...3 { _ = try workspace.store.add("老用户房源\(number)") }
        await workspace.billing.restore(); await workspace.billing.restore()
        XCTAssertEqual(workspace.membershipStatus, .free(19))
        XCTAssertEqual(workspace.store.capacity.limit, 22); XCTAssertEqual(storefront.finished, ["10001", "10002"])
        let reopened = try AppWorkspace(root: workspace.scopes.root, keychain: keychain, storefront: storefront)
        XCTAssertEqual(reopened.membershipStatus, .free(19))
        let root = FileManager.default.temporaryDirectory.appending(path: "ReinstallTests/\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let installed = try AppWorkspace(root: root, keychain: keychain, storefront: storefront)
        await installed.billing.restore()
        XCTAssertEqual(installed.membershipStatus, .free(22)); XCTAssertNil(installed.session)
    }
    func testOldPackIsFrozenWhileActiveAndOnlyItsPaidBalanceSurvivesExpiry() async throws {
        for (used, remaining) in [(0, 10), (1, 10), (5, 7), (12, 0)] {
            let (workspace, storefront, keychain) = try fixture()
            let pack = CapacityTransaction(id: "10001", productID: PurchaseLedger.productID, accountToken: nil,
                environment: "Sandbox", appTransactionID: storefront.purchaseIdentity.appTransactionID)
            storefront.outstanding = [pack]
            await workspace.billing.load()
            XCTAssertEqual(workspace.membershipStatus, .free(12))
            for i in 0..<used { _ = try workspace.store.add("旧记录\(i)") }
            var sub = storefront.purchaseRecord(.week, id: "10002")
            storefront.result = .verified(sub)
            await workspace.billing.purchase(.week)
            XCTAssertTrue(workspace.membershipStatus.unlimited)
            for i in 0..<14 { _ = try workspace.store.add("会员房源\(i)") }
            sub.purchaseDate = Date().addingTimeInterval(-604810)
            sub.expirationDate = Date().addingTimeInterval(-10)
            sub.signedDate = Date()
            storefront.outstanding = [pack, sub]
            await workspace.billing.restore()
            XCTAssertEqual(workspace.membershipStatus, .expired)
            XCTAssertEqual(workspace.store.capacity.remaining, remaining)
            XCTAssertEqual(workspace.canCreateHouse, remaining > 0)
            if remaining > 0 { _ = try workspace.store.add("到期后新增") }
            let reopened = try AppWorkspace(root: workspace.scopes.root, keychain: keychain, storefront: storefront)
            XCTAssertEqual(reopened.store.capacity.remaining, max(0, remaining - 1))
            await reopened.billing.restore()
            XCTAssertEqual(reopened.store.capacity.remaining, max(0, remaining - 1))
        }
    }
    func testDeferredPlanSwitchKeepsCurrentEntitlementUntilVerifiedRenewal() async throws {
        for (old, next) in [(MembershipPlan.week, MembershipPlan.year), (.year, .week)] {
            let (workspace, storefront, _) = try fixture()
            let current = storefront.purchaseRecord(old)
            storefront.outstanding = [current]
            await workspace.billing.load()
            var returned = current
            returned.signedDate = Date()
            storefront.result = .verified(returned)
            await workspace.billing.purchase(next)
            XCTAssertTrue(workspace.billing.error.isEmpty, workspace.billing.error)
            XCTAssertEqual(workspace.billing.activity, .idle)
            XCTAssertEqual(workspace.membershipStatus, .active(old, try XCTUnwrap(current.expirationDate)))
            XCTAssertEqual(storefront.finished, [current.id])
            var previous = current
            previous.isUpgraded = true
            let renewal = storefront.purchaseRecord(next, id: "10002")
            storefront.outstanding = [previous, renewal]
            await workspace.billing.refreshMembership()
            XCTAssertEqual(workspace.membershipStatus, .active(next, try XCTUnwrap(renewal.expirationDate)))
            XCTAssertEqual(storefront.finished, [current.id, renewal.id])
        }
    }

    func testDeferredSwitchRejectsUnrelatedOrInvalidResults() async throws {
        let (workspace, storefront, _) = try fixture()
        let current = storefront.purchaseRecord(.week)
        storefront.outstanding = [current]
        await workspace.billing.load()
        var other = storefront.purchaseRecord(.week, id: "10003")
        other.purchaseDate = current.purchaseDate
        other.expirationDate = current.expirationDate
        var foreign = current
        foreign.appTransactionID = "9999"
        var revoked = current
        revoked.revocationDate = Date()
        var changed = current
        changed.expirationDate = Date().addingTimeInterval(31536000)
        for (plan, returned) in [(MembershipPlan.lifetime, current), (.year, other), (.year, foreign), (.year, revoked), (.year, changed)] {
            storefront.outstanding = [current]
            storefront.result = .verified(returned)
            await workspace.billing.purchase(plan)
            XCTAssertFalse(workspace.billing.error.isEmpty)
            XCTAssertEqual(workspace.membershipStatus, .active(.week, try XCTUnwrap(current.expirationDate)))
            XCTAssertEqual(storefront.finished, [current.id])
        }
    }
    func testActiveMemberCanSwitchOrBuyOutWithoutDuplicatingCurrentOrLifetime() async throws {
        let (workspace, storefront, _) = try fixture()
        storefront.outstanding = [storefront.purchaseRecord(.week)]
        await workspace.billing.load()
        await workspace.billing.purchase(.week)
        XCTAssertEqual(storefront.purchases, 0)
        let year = storefront.purchaseRecord(.year, id: "10002")
        storefront.result = .verified(year)
        await workspace.billing.purchase(.year)
        XCTAssertEqual(workspace.membershipStatus, .active(.year, try XCTUnwrap(year.expirationDate)))
        storefront.result = .verified(storefront.purchaseRecord(.lifetime, id: "10003"))
        await workspace.billing.purchase(.lifetime)
        await workspace.billing.restore()
        XCTAssertEqual(workspace.membershipStatus, .lifetime(legacy: false))
        XCTAssertEqual(workspace.purchaseBalance?.subscriptionEnd, year.expirationDate)
        for plan in MembershipPlan.allCases { await workspace.billing.purchase(plan) }
        XCTAssertEqual(storefront.purchases, 2)
    }
    func testCacheFailureDoesNotFinishAndRecoversAfterProcessRelaunch() async throws {
        let (workspace, storefront, keychain) = try fixture()
        let id = try workspace.store.add("保留房源")
        try workspace.store.answer(id, field: "f1_6", value: .string("1800"))
        await workspace.billing.load()
        let cache = workspace.scopes.root.appending(path: "purchase-capacity.json")
        // Block only the purchase's second durable write, after preflight completes.
        storefront.result = .pending; await workspace.billing.purchase(); workspace.billing.start()
        try FileManager.default.removeItem(at: cache)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: false)
        storefront.outstanding = [storefront.transaction]
        await storefront.receive?(storefront.transaction)
        XCTAssertEqual(storefront.finished, []); XCTAssertEqual(workspace.store.capacity.limit, 2)
        XCTAssertEqual(workspace.billing.activity, .pending)
        try FileManager.default.removeItem(at: cache)
        let reopened = try AppWorkspace(root: workspace.scopes.root, keychain: keychain, storefront: storefront)
        await reopened.billing.restore()
        XCTAssertTrue(reopened.membershipStatus.unlimited); XCTAssertEqual(storefront.finished, ["10001"])
        XCTAssertEqual(reopened.store.house(id)["answers"]["f1_6"]["value"].string, "1800")
    }
    func testCancelledPendingAndUnavailableProductNeverGrantButRestoreWorks() async throws {
        let (workspace, storefront, _) = try fixture()
        await workspace.billing.load(); storefront.result = .cancelled; await workspace.billing.purchase()
        XCTAssertEqual(workspace.store.capacity.limit, 2)
        storefront.result = .pending; await workspace.billing.purchase()
        XCTAssertEqual(workspace.billing.activity, .pending); XCTAssertEqual(storefront.finished, [])
        storefront.productFails = true; storefront.outstanding = [storefront.transaction]
        await workspace.billing.restore(); XCTAssertTrue(workspace.billing.error.isEmpty)
        XCTAssertTrue(workspace.membershipStatus.unlimited)
        await workspace.billing.load(); XCTAssertTrue(workspace.billing.products.isEmpty)
    }
    func testRefundRejectsStaleUpdatesAndKeepsAllHousesOffline() async throws {
        let (workspace, storefront, keychain) = try fixture()
        await workspace.billing.load(); await workspace.billing.purchase(); workspace.billing.start()
        for i in 1...3 { _ = try workspace.store.add("房源\(i)") }
        var refunded = storefront.transaction; refunded.revocationDate = Date(); refunded.signedDate = Date()
        storefront.outstanding = [refunded]; await workspace.billing.restore()
        await storefront.receive?(storefront.transaction)
        XCTAssertEqual(workspace.store.capacity.limit, 2); XCTAssertEqual(workspace.store.houses.count, 3)
        XCTAssertThrowsError(try workspace.store.add("超额"))
        storefront.identityFails = true
        let reopened = try AppWorkspace(root: workspace.scopes.root, keychain: keychain, storefront: storefront)
        await reopened.billing.load()
        XCTAssertEqual(reopened.store.capacity.limit, 2); XCTAssertEqual(reopened.store.houses.count, 3)
    }
    func testDuplicateUpdateDuringHistoryCannotBeLostOrCountedTwice() async throws {
        let (workspace, storefront, _) = try fixture()
        await workspace.billing.load(); workspace.billing.start()
        let started = expectation(description: "history snapshot captured")
        storefront.historyStarted = { started.fulfill() }
        let restoring = Task { await workspace.billing.restore() }
        await fulfillment(of: [started], timeout: 3)
        await storefront.receive?(storefront.transaction); await storefront.receive?(storefront.transaction)
        storefront.historyStarted = nil; storefront.historyGate?.resume(); storefront.historyGate = nil
        await restoring.value
        XCTAssertTrue(workspace.membershipStatus.unlimited); XCTAssertEqual(storefront.finished, ["10001"])
    }
    func testInvalidHistoryPreservesCacheAndAccountChangeNeverMovesHouses() async throws {
        let (workspace, storefront, _) = try fixture()
        let id = try workspace.store.add("本机记录"), directory = workspace.store.records.directory
        await workspace.billing.load(); await workspace.billing.purchase()
        storefront.historyFails = true; await workspace.billing.restore()
        XCTAssertTrue(workspace.membershipStatus.unlimited); XCTAssertFalse(workspace.billing.error.isEmpty)
        storefront.historyFails = false
        storefront.purchaseIdentity = PurchaseIdentity(appTransactionID: "9002", bundleID: "test.xunju", environment: "Sandbox", signedAppTransaction: "new-proof")
        // A mismatching history is not accepted for the new verified account.
        await workspace.billing.restore()
        XCTAssertEqual(workspace.store.capacity.limit, 2); XCTAssertFalse(workspace.billing.error.isEmpty)
        storefront.outstanding = []; await workspace.billing.restore()
        XCTAssertTrue(workspace.billing.error.isEmpty)
        XCTAssertEqual(workspace.store.records.directory, directory); XCTAssertEqual(workspace.store.house(id)["name"].string, "本机记录")
    }
    func testInvalidatedForegroundRefreshCannotGrantOrFinish() async throws {
        let (workspace, storefront, _) = try fixture()
        storefront.outstanding = [storefront.purchaseRecord(.lifetime)]
        let started = expectation(description: "foreground history in flight")
        storefront.historyStarted = { started.fulfill() }
        let refresh = Task { await workspace.billing.refreshMembership() }
        await fulfillment(of: [started], timeout: 3)
        workspace.billing.identityChanged()
        storefront.historyStarted = nil
        storefront.historyGate?.resume()
        await refresh.value
        XCTAssertEqual(workspace.membershipStatus, .free(2))
        XCTAssertTrue(storefront.finished.isEmpty)
    }
    func testInvalidatedIdentityDuringHistoryCannotGrantOrFinish() async throws {
        let (workspace, storefront, _) = try fixture()
        await workspace.billing.load()
        storefront.outstanding = [storefront.transaction]
        let started = expectation(description: "history in flight")
        storefront.historyStarted = { started.fulfill() }
        let restore = Task { await workspace.billing.restore() }
        await fulfillment(of: [started], timeout: 3)
        workspace.billing.identityChanged()
        storefront.historyStarted = nil; storefront.historyGate?.resume(); storefront.historyGate = nil
        await restore.value
        XCTAssertEqual(workspace.store.capacity.limit, 2); XCTAssertEqual(storefront.finished, [])
    }
    func testOldRefundDoesNotClearPendingApproval() async throws {
        let (workspace, storefront, _) = try fixture()
        await workspace.billing.load(); workspace.billing.start()
        storefront.result = .pending; await workspace.billing.purchase()
        var refunded = storefront.transaction; refunded.purchaseDate = .distantPast; refunded.revocationDate = Date()
        await storefront.receive?(refunded)
        XCTAssertEqual(workspace.billing.activity, .pending)
        let purchases = storefront.purchases; await workspace.billing.purchase()
        XCTAssertEqual(storefront.purchases, purchases); XCTAssertEqual(workspace.store.capacity.limit, 2)
    }
    func testConsumedCreditsSurviveRestoreRelaunchRefundAndAppleAccountSwitch() async throws {
        let (workspace, storefront, keychain) = try fixture()
        await workspace.billing.load(); await workspace.billing.purchase()
        for number in 1...4 { _ = try workspace.store.add("会员房源\(number)") }
        XCTAssertTrue(workspace.membershipStatus.unlimited)
        let first = workspace.store.houses[0].id
        try workspace.store.archive(first, archived: true)
        try workspace.store.call("remove", ["id": .string(first)])
        await workspace.billing.restore(); await workspace.billing.restore()
        XCTAssertTrue(workspace.membershipStatus.unlimited)
        let reopened = try AppWorkspace(root: workspace.scopes.root, keychain: keychain, storefront: storefront)
        XCTAssertTrue(reopened.membershipStatus.unlimited)
        await reopened.billing.restore(); XCTAssertTrue(reopened.membershipStatus.unlimited)
        let originalIdentity = storefront.purchaseIdentity, original = storefront.transaction
        storefront.purchaseIdentity = PurchaseIdentity(appTransactionID: "9002", bundleID: "test.xunju", environment: "Sandbox", signedAppTransaction: "other-proof")
        storefront.outstanding = []; await reopened.billing.restore()
        XCTAssertTrue(reopened.billing.error.isEmpty)
        XCTAssertEqual(reopened.membershipStatus, .free(2))
        storefront.purchaseIdentity = originalIdentity; storefront.outstanding = [original]
        await reopened.billing.restore(); XCTAssertTrue(reopened.membershipStatus.unlimited)
        var refund = original; refund.revocationDate = Date(); refund.signedDate = Date()
        storefront.outstanding = [refund]; await reopened.billing.restore()
        XCTAssertEqual(reopened.store.capacity.remaining, 0)
        XCTAssertEqual(reopened.store.houses.count, 3)
    }
    func testCorruptRecordsRecoveryDoesNotRefundConsumedCredits() async throws {
        let (workspace, storefront, keychain) = try fixture()
        _ = try workspace.store.add("第一套"); _ = try workspace.store.add("第二套")
        let file = workspace.store.records.directory.appending(path: "state.json")
        try Data("broken".utf8).write(to: file)
        let reopened = try AppWorkspace(root: workspace.scopes.root, keychain: keychain, storefront: storefront)
        XCTAssertTrue(reopened.store.status.blocked)
        try reopened.store.call("recover")
        XCTAssertEqual(reopened.store.houses.count, 1)
        XCTAssertEqual(reopened.store.capacity.remaining, 0)
        XCTAssertThrowsError(try reopened.store.add("不可退点"))
    }
    func testFixtureRequiresExplicitUUIDAndKnownMode() {
        XCTAssertNil(CapacityBusinessFixture.mode(arguments: []))
        XCTAssertNil(CapacityBusinessFixture.mode(arguments: ["--business-test", "invalid", "--capacity-business-fixture", "pending"]))
        let args = ["--business-test", UUID().uuidString, "--capacity-business-fixture", "pending"]
        XCTAssertEqual(CapacityBusinessFixture.mode(arguments: args), "pending")
        XCTAssertFalse(CapacityBusinessFixture.suppressesSystemReview(arguments: args))
        XCTAssertTrue(CapacityBusinessFixture.suppressesSystemReview(arguments: args + ["--stub-system-review"]))
    }
}
