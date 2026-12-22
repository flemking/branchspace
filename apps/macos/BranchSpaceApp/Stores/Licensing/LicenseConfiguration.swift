import Foundation

/// Where Pro is sold, read from Info.plist so the store can be wired up without a code change:
/// `BSLemonSqueezyStoreID`, `BSLemonSqueezyProductID` (numbers; 0 while the store isn't set up) and `BSCheckoutURL`.
struct LicenseConfiguration: Equatable, Sendable {
    var storeID: Int
    var productID: Int
    var checkoutURL: URL
    /// Where buyers find their key again: Lemon Squeezy's order lookup.
    var ordersURL = URL(string: "https://app.lemonsqueezy.com/my-orders")!

    static let price = "$7.99"

    static let fallbackCheckoutURL = URL(string: "https://branchspace.flemking.com/pricing/")!

    /// Whether keys can be checked against a specific store and product. Until then any valid key activates.
    var restrictsProduct: Bool { storeID != 0 && productID != 0 }

    /// Whether Pro is on sale. It isn't: BranchSpace is free and open source, the store IDs are 0 and every feature is
    /// unlocked.
    // ponytail: the licence code stays dormant so existing keys can still be deactivated; delete it once nobody holds one.
    var isSelling: Bool { restrictsProduct }

    static func fromBundle(_ bundle: Bundle = .main) -> LicenseConfiguration {
        let info = bundle.infoDictionary ?? [:]
        func number(_ key: String) -> Int {
            if let value = info[key] as? Int { return value }
            return Int(info[key] as? String ?? "") ?? 0
        }
        let checkout = (info["BSCheckoutURL"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        return LicenseConfiguration(
            storeID: number("BSLemonSqueezyStoreID"),
            productID: number("BSLemonSqueezyProductID"),
            checkoutURL: checkout ?? fallbackCheckoutURL
        )
    }
}
