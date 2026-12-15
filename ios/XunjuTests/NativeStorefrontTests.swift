import XCTest
import StoreKit
import StoreKitTest
@testable import Xunju

@MainActor final class NativeStorefrontTests: XCTestCase {
    func testFinishedConsumableHistoryAndExistingPrivacyKeysReachBuiltApp() throws {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "MinimumOSVersion") as? String, "18.0")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "SKIncludeConsumableInAppPurchaseHistory") as? Bool, true)
        // Validate the build setting separately from localized branding.
        XCTAssertEqual(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String, "看房搭子")
        let names = ["zh-Hans": "看房搭子", "en": "RentVisit"]
        for (language, name) in names {
            let url = try XCTUnwrap(Bundle.main.url(forResource: "InfoPlist", withExtension: "strings", subdirectory: "\(language).lproj"))
            let values = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String])
            XCTAssertEqual(values["CFBundleDisplayName"], name)
        }
        XCTAssertTrue(names.values.contains(try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)))
        for key in ["NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSLocationWhenInUseUsageDescription"] {
            XCTAssertFalse((Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").isEmpty)
        }
    }
    func testWeeklySubscriptionAcceptsOneWeekOrSevenDaysOnly() {
        XCTAssertTrue(NativeStorefront.matchesSubscriptionPeriod(.week, value: 1, unit: .week))
        XCTAssertTrue(NativeStorefront.matchesSubscriptionPeriod(.week, value: 7, unit: .day))
        XCTAssertFalse(NativeStorefront.matchesSubscriptionPeriod(.week, value: 1, unit: .day))
        XCTAssertFalse(NativeStorefront.matchesSubscriptionPeriod(.week, value: 6, unit: .day))
        XCTAssertFalse(NativeStorefront.matchesSubscriptionPeriod(.week, value: 8, unit: .day))
        XCTAssertFalse(NativeStorefront.matchesSubscriptionPeriod(.week, value: 2, unit: .week))
        XCTAssertFalse(NativeStorefront.matchesSubscriptionPeriod(.week, value: 1, unit: .year))
        XCTAssertTrue(NativeStorefront.matchesSubscriptionPeriod(.year, value: 1, unit: .year))
        XCTAssertFalse(NativeStorefront.matchesSubscriptionPeriod(.year, value: 7, unit: .day))
        XCTAssertFalse(NativeStorefront.matchesSubscriptionPeriod(.lifetime, value: 7, unit: .day))
    }
    func testLocalStoreKitMembershipProductsAndTransactions() async throws {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Capacity", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: file)
        session.disableDialogs = true
        defer { session.clearTransactions() }
        let storefront = NativeStorefront()
        let products = try await storefront.products(for: MembershipPlan.allCases.map(\.productID))
        XCTAssertEqual(products.count, 3)
        for plan in MembershipPlan.allCases {
            session.clearTransactions()
            let product = try XCTUnwrap(products.first { $0.id == plan.productID })
            XCTAssertFalse(product.displayPrice.isEmpty)
            let token = UUID()
            guard case .verified(let purchase) = try await storefront.purchase(product, accountToken: token) else {
                return XCTFail("Local membership purchase did not verify")
            }
            let history = try await storefront.transactions(synchronize: false)
            let record = try XCTUnwrap(history.first { $0.id == purchase.id })
            XCTAssertEqual(record.environment, "Xcode")
            XCTAssertEqual(record.productID, plan.productID)
            XCTAssertEqual(record.accountToken, token)
            XCTAssertEqual(record.expirationDate == nil, plan == .lifetime)
            await storefront.finish(record)
        }
    }
    func testRealStoreKitConsumableUsesAccountTokenAndStaysUnfinishedUntilAcknowledged() async throws {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Capacity", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: file)
        session.disableDialogs = true; session.clearTransactions()
        defer { session.clearTransactions() }
        let storefront = NativeStorefront(), account = UUID()
        let products = try await storefront.products(for: [PurchaseLedger.productID])
        let product = try XCTUnwrap(products.first)
        XCTAssertFalse(product.displayPrice.isEmpty)
        guard case .verified(let first) = try await storefront.purchase(product, accountToken: account) else { return XCTFail("Local purchase did not verify") }
        XCTAssertEqual(first.accountToken, account); XCTAssertEqual(first.environment, "Xcode")
        XCTAssertNotNil(first.purchaseDate); XCTAssertEqual(first.quantity, 1)
        let outstanding = try await storefront.transactions(synchronize: false)
        XCTAssertTrue(outstanding.contains { $0.id == first.id })
        await storefront.finish(first)
        let completed = try await storefront.transactions(synchronize: false)
        XCTAssertTrue(completed.contains { $0.id == first.id }, "Finished consumables must remain restorable on iOS 18")
        guard case .verified(let second) = try await storefront.purchase(product, accountToken: account) else { return XCTFail("Consumable cannot be bought twice") }
        XCTAssertNotEqual(first.id, second.id); XCTAssertEqual(second.accountToken, account)
        await storefront.finish(second)
    }
}
