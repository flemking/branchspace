import Foundation

/// The license server BranchSpace talks to, and the only network traffic the app has: activating a key, an occasional
/// re-check, and deactivating this Mac. Project data never goes anywhere.
protocol LicenseAPI: Sendable {
    func activate(key: String, instanceName: String) async throws -> LicenseServerReply
    func validate(key: String, instanceID: String) async throws -> LicenseServerReply
    func deactivate(key: String, instanceID: String) async throws -> LicenseServerReply
}

/// What the server said about a key, reduced to what the app needs.
struct LicenseServerReply: Equatable, Sendable {
    /// `activated`, `valid` or `deactivated`, depending on the call.
    var succeeded: Bool
    var error: String?
    /// The key's status: `active`, `inactive`, `expired` or `disabled`.
    var status: String?
    var activationLimit: Int?
    var activationUsage: Int?
    var instanceID: String?
    var storeID: Int?
    var productID: Int?
    var customerName: String?
    var customerEmail: String?
}

enum LicenseAPIError: Error, Equatable, LocalizedError {
    /// No connection, a timeout, or a server error: the app keeps what it had and tries again later.
    case unreachable
    case unreadableReply

    var errorDescription: String? {
        switch self {
        case .unreachable: "BranchSpace couldn't reach the license server. Check your connection and try again."
        case .unreadableReply: "The license server sent a reply BranchSpace couldn't read. Try again in a moment."
        }
    }
}

/// Lemon Squeezy's public License API. It needs no API key: the license key itself is the credential.
struct LemonSqueezyLicenseAPI: LicenseAPI {
    var baseURL = URL(string: "https://api.lemonsqueezy.com/v1/licenses")!
    var session: URLSession = .shared

    func activate(key: String, instanceName: String) async throws -> LicenseServerReply {
        try await post("activate", ["license_key": key, "instance_name": instanceName], success: "activated")
    }

    func validate(key: String, instanceID: String) async throws -> LicenseServerReply {
        try await post("validate", ["license_key": key, "instance_id": instanceID], success: "valid")
    }

    func deactivate(key: String, instanceID: String) async throws -> LicenseServerReply {
        try await post("deactivate", ["license_key": key, "instance_id": instanceID], success: "deactivated")
    }

    private func post(_ path: String, _ form: [String: String], success: String) async throws -> LicenseServerReply {
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formBody(form)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LicenseAPIError.unreachable
        }
        // 4xx replies carry a JSON body with `error` (an unknown key, the activation limit…); 5xx means try later.
        if let http = response as? HTTPURLResponse, http.statusCode >= 500 { throw LicenseAPIError.unreachable }
        return try Self.parse(data, success: success)
    }

    static func formBody(_ form: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
            .data(using: .utf8) ?? Data()
    }

    /// Reads a License API reply. Kept static and pure so the parsing is tested against recorded replies.
    static func parse(_ data: Data, success: String) throws -> LicenseServerReply {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LicenseAPIError.unreadableReply
        }
        let key = json["license_key"] as? [String: Any]
        let instance = json["instance"] as? [String: Any]
        let meta = json["meta"] as? [String: Any]
        return LicenseServerReply(
            succeeded: json[success] as? Bool ?? false,
            error: json["error"] as? String,
            status: key?["status"] as? String,
            activationLimit: key?["activation_limit"] as? Int,
            activationUsage: key?["activation_usage"] as? Int,
            instanceID: instance?["id"] as? String,
            storeID: meta?["store_id"] as? Int,
            productID: meta?["product_id"] as? Int,
            customerName: meta?["customer_name"] as? String,
            customerEmail: meta?["customer_email"] as? String
        )
    }
}
