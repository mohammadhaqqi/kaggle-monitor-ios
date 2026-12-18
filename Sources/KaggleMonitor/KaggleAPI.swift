import Foundation

// Read-only calls to Kaggle's own API (the same ones the `kaggle` command line tool makes):
//   POST https://api.kaggle.com/v1/kernels.KernelsApiService/<Method>   with   Authorization: Bearer <token>
// The app never starts, stops or edits anything on Kaggle.

enum APIError: LocalizedError {
    case rejected
    case http(Int)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .rejected: return "Kaggle rejected the token (expired, revoked or account blocked)"
        case .http(let code): return "Kaggle answered HTTP \(code)"
        case .network(let message): return message
        }
    }
}

struct QuotaDTO: Decodable {
    var timeUsed: String?
    var totalTimeAllowed: String?
}

struct QuotaResponse: Decodable {
    var quotaRefreshTime: String?
    var gpuQuota: QuotaDTO?
    var tpuQuota: QuotaDTO?
}

struct KernelDTO: Decodable {
    var ref: String
    var title: String?
    var lastRunTime: String?
}

struct ListResponse: Decodable {
    var kernels: [KernelDTO]?
}

struct StatusResponse: Decodable {
    var status: String?
}

struct KaggleAPI {
    static let base = URL(string: "https://api.kaggle.com/v1/kernels.KernelsApiService/")!
    let token: String

    private func call<T: Decodable>(_ method: String, _ body: [String: Any], as type: T.Type) async throws -> T {
        var req = URLRequest(url: Self.base.appendingPathComponent(method))
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: req)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        let code = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw APIError.rejected }
        guard (200..<300).contains(code) else { throw APIError.http(code) }
        do {
            return try JSONDecoder().decode(T.self, from: result.0)
        } catch {
            throw APIError.network("Unexpected answer from Kaggle")
        }
    }

    func quota() async throws -> QuotaResponse {
        try await call("GetAcceleratorQuotaStatistics", [:], as: QuotaResponse.self)
    }

    /// The account's own notebooks, most recently run first.
    func recent(_ count: Int) async throws -> [KernelDTO] {
        let body: [String: Any] = ["group": "KERNELS_LIST_VIEW_TYPE_PROFILE", "sortBy": "DATE_RUN", "pageSize": count]
        let r = try await call("ListKernels", body, as: ListResponse.self)
        return r.kernels ?? []
    }

    /// RUNNING, QUEUED, COMPLETE, ERROR, CANCEL_ACKNOWLEDGED ... or UNKNOWN if the call fails.
    func status(_ ref: String) async -> String {
        let parts = ref.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return "UNKNOWN" }
        let body: [String: Any] = ["userName": parts[0], "kernelSlug": parts[1]]
        let r = try? await call("GetKernelSessionStatus", body, as: StatusResponse.self)
        return r?.status ?? "UNKNOWN"
    }

    func statuses(_ refs: [String]) async -> [String: String] {
        var out: [String: String] = [:]
        await withTaskGroup(of: (String, String).self) { group in
            for ref in refs {
                group.addTask { (ref, await self.status(ref)) }
            }
            for await (ref, status) in group { out[ref] = status }
        }
        return out
    }
}

extension KaggleAPI {
    private static func quota(_ d: QuotaDTO?) -> Quota? {
        guard let d, d.totalTimeAllowed != nil else { return nil }
        return Quota(used: Dates.hours(d.timeUsed), total: Dates.hours(d.totalTimeAllowed))
    }

    /// Quota and the last notebooks (with their status) of one account. Never throws: a failure
    /// comes back in `error`.
    static func checkAccount(label: String, token: String, recent: Int = 5) async -> AccountData {
        var out = AccountData()
        out.name = label
        out.checked = Date()
        let api = KaggleAPI(token: token)
        do {
            let q = try await api.quota()
            let list = try await api.recent(recent)
            out.gpu = quota(q.gpuQuota)
            out.tpu = quota(q.tpuQuota)
            out.refresh = Dates.parse(q.quotaRefreshTime)
            let statuses = await api.statuses(list.map { $0.ref })
            out.kernels = list.map {
                KernelInfo(ref: $0.ref, title: $0.title ?? $0.ref, lastRun: Dates.parse($0.lastRunTime),
                           status: statuses[$0.ref] ?? "UNKNOWN")
            }
            if label.isEmpty, let user = list.first?.ref.split(separator: "/").first {
                out.name = String(user)
            }
        } catch {
            out.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
        return out
    }

    /// nil if Kaggle accepts the token, otherwise a message for the user.
    static func validate(token: String) async -> String? {
        do {
            _ = try await KaggleAPI(token: token).quota()
            return nil
        } catch {
            return (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}
