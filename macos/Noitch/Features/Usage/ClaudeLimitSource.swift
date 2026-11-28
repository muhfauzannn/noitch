import Foundation
import Security
import os

/// Asks Anthropic for Claude Code's five-hour and weekly limits, the numbers its `/usage` command
/// shows. This uses Claude Code's own login from the Keychain and an endpoint Anthropic doesn't
/// document: an approved exception, limited as described in docs/architecture.md.
///
/// - One request when the usage page is shown and one a minute while it stays shown; none otherwise.
/// - The token is read for each request and never stored, logged or refreshed. Refreshing would
///   replace Claude Code's own login and sign it out, so an expired token is only reported.
/// - After a Keychain refusal it stops asking until Noitch is opened again.
final class ClaudeLimitSource {
    private nonisolated static let logger = Logger(subsystem: "app.noitch.mac", category: "Usage")
    private nonisolated static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    /// Shared across instances: a refusal should hold until the app is opened again.
    private static var keychainDenied = false

    private var task: Task<Void, Never>?

    func cancel() {
        task?.cancel()
    }

    /// Completes with nil after a cancelled request has unwound, including any Keychain prompt.
    func fetch(completion: @escaping (ToolLimits?) -> Void) {
        guard !Self.keychainDenied else {
            completion(.failed(.keychainDenied))
            return
        }
        task = Task {
            let limits = await Self.request()
            if limits.problem == .keychainDenied { Self.keychainDenied = true }
            task = nil
            completion(Task.isCancelled ? nil : limits)
        }
    }

    private nonisolated enum LoginResult {
        case found(ClaudeUsageFormat.Login)
        case failed(LimitProblem)
    }

    @concurrent
    private static func request() async -> ToolLimits {
        let login: ClaudeUsageFormat.Login
        switch readLogin() {
        case let .failed(problem): return .failed(problem)
        case let .found(found): login = found
        }
        guard !Task.isCancelled else { return .failed(.unavailable) }
        if let expires = login.expiresAt, expires <= Date().timeIntervalSince1970 {
            logger.notice("Claude Code login has expired")
            return .failed(.expired)
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.httpAdditionalHeaders = ["User-Agent": "Noitch (https://github.com/muhfauzannn/noitch)"]
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: endpoint)
        request.setValue("Bearer \(login.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                logger.notice("Claude usage returned HTTP \(status)")
                return .failed(status == 401 ? .expired : .unavailable)
            }
            if let limits = ClaudeUsageFormat.limits(fromResponse: Array(data)[...]) { return limits }
            logger.notice("Claude usage response had no recognized limits")
            return .failed(.unavailable)
        } catch {
            if !Task.isCancelled {
                logger.notice("Claude usage request failed (code \((error as NSError).code))")
            }
            return .failed(.unavailable)
        }
    }

    /// Claude Code keeps its login as a generic password. The first read asks the user, through
    /// the system's own prompt, to let Noitch see it.
    private nonisolated static func readLogin() -> LoginResult {
        guard !Task.isCancelled else { return .failed(.unavailable) }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "Claude Code-credentials",
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data, let login = ClaudeUsageFormat.login(fromCredentials: Array(data)[...]) else {
                logger.notice("Claude credentials could not be decoded")
                return .failed(.unavailable)
            }
            return .found(login)
        default:
            logger.notice("Claude Keychain lookup failed (status \(status))")
            return .failed(keychainProblem(for: status))
        }
    }

    nonisolated static func keychainProblem(for status: OSStatus) -> LimitProblem {
        switch status {
        case errSecItemNotFound: .signedOut
        case errSecUserCanceled, errSecAuthFailed: .keychainDenied
        default: .unavailable
        }
    }
}
