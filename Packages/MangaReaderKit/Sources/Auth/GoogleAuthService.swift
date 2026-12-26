import AuthenticationServices
import Core
import CryptoKit
import Foundation
import Security
import UIKit

public enum AuthError: Error, LocalizedError, Sendable {
    case missingConfiguration
    case invalidCallbackURL
    case stateMismatch
    case missingAuthorizationCode
    case cancelled
    case tokenExchangeFailed(String)
    case profileFetchFailed(String)
    case keychainError(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .missingConfiguration:
            return "Falta configurar GOOGLE_CLIENT_ID y GOOGLE_REVERSED_CLIENT_ID en Config/Local.xcconfig."
        case .invalidCallbackURL:
            return "La URL de respuesta de Google no es válida."
        case .stateMismatch:
            return "Validación de seguridad (state) inválida en el inicio de sesión."
        case .missingAuthorizationCode:
            return "Google no devolvió el código de autorización."
        case .cancelled:
            return "Inicio de sesión cancelado."
        case .tokenExchangeFailed(let detail):
            return "No se pudo obtener el token de Google: \(detail)"
        case .profileFetchFailed(let detail):
            return "No se pudo obtener el perfil de Google: \(detail)"
        case .keychainError(let status):
            return "Error al guardar credenciales en Keychain (código \(status))."
        }
    }
}

public struct GoogleAuthConfiguration: Sendable, Equatable {
    public let clientID: String
    public let reversedClientID: String

    public init(clientID: String, reversedClientID: String) {
        self.clientID = clientID
        self.reversedClientID = reversedClientID
    }

    public var redirectURI: String {
        "\(reversedClientID):/oauth2redirect/google"
    }

    public static func fromBundle(_ bundle: Bundle = .main) -> GoogleAuthConfiguration? {
        let clientID = (bundle.object(forInfoDictionaryKey: "GOOGLE_CLIENT_ID") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let reversed = (bundle.object(forInfoDictionaryKey: "GOOGLE_REVERSED_CLIENT_ID") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let clientID, let reversed,
           !clientID.isEmpty, !reversed.isEmpty,
           !clientID.contains("$("),
           !clientID.contains("YOUR_GOOGLE_IOS_CLIENT_ID"),
           !clientID.contains("000000000000-replace") {
            return GoogleAuthConfiguration(clientID: clientID, reversedClientID: reversed)
        }

        // Public iOS OAuth client fallback (no client_secret exists on iOS).
        return GoogleAuthConfiguration(
            clientID: "693077602879-l5het3gqqofpdlr9fs55kvicf4b2g1n3.apps.googleusercontent.com",
            reversedClientID: "com.googleusercontent.apps.693077602879-l5het3gqqofpdlr9fs55kvicf4b2g1n3"
        )
    }
}

public struct GoogleAuthResult: Sendable, Equatable {
    public let subjectId: String
    public let displayName: String
    public let email: String?
    public let avatarURL: URL?

    public init(subjectId: String, displayName: String, email: String?, avatarURL: URL?) {
        self.subjectId = subjectId
        self.displayName = displayName
        self.email = email
        self.avatarURL = avatarURL
    }
}

public struct KeychainTokenStore: Sendable {
    private let service: String

    public init(service: String = "com.erick.mangareader.auth") {
        self.service = service
    }

    public func save(_ value: String, account: String) throws {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AuthError.keychainError(status)
        }
    }

    public func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
public final class GoogleAuthService: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let configuration: GoogleAuthConfiguration
    private let tokenStore: KeychainTokenStore
    private var activeSession: ASWebAuthenticationSession?

    private static let accessTokenAccount = "google_access_token"
    private static let refreshTokenAccount = "google_refresh_token"
    private static let expiresAtAccount = "google_access_token_expires_at"

    public init(
        configuration: GoogleAuthConfiguration,
        tokenStore: KeychainTokenStore = KeychainTokenStore()
    ) {
        self.configuration = configuration
        self.tokenStore = tokenStore
        super.init()
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first {
            return ASPresentationAnchor(windowScene: scene)
        }
        fatalError("No hay una escena UIWindowScene disponible para mostrar el inicio de sesión.")
    }

    public func signIn() async throws -> GoogleAuthResult {
        let codeVerifier = Self.generateRandomURLSafeString(length: 64)
        let codeChallenge = Self.pkceChallenge(for: codeVerifier)
        let state = Self.generateRandomURLSafeString(length: 24)

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: configuration.clientID),
            URLQueryItem(name: "redirect_uri", value: configuration.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile https://www.googleapis.com/auth/drive.appdata"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state)
        ]

        guard let authURL = components.url else {
            throw AuthError.missingConfiguration
        }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: configuration.reversedClientID
            ) { url, error in
                if let error = error as? ASWebAuthenticationSessionError,
                   error.code == .canceledLogin {
                    continuation.resume(throwing: AuthError.cancelled)
                    return
                }
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let url else {
                    continuation.resume(throwing: AuthError.invalidCallbackURL)
                    return
                }
                continuation.resume(returning: url)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            session.start()
        }

        defer { activeSession = nil }

        guard let callbackComponents = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let items = callbackComponents.queryItems
        else {
            throw AuthError.invalidCallbackURL
        }

        if let returnedError = items.first(where: { $0.name == "error" })?.value {
            throw AuthError.tokenExchangeFailed(returnedError)
        }
        guard items.first(where: { $0.name == "state" })?.value == state else {
            throw AuthError.stateMismatch
        }
        guard let code = items.first(where: { $0.name == "code" })?.value else {
            throw AuthError.missingAuthorizationCode
        }

        let accessToken = try await exchangeCodeForToken(code: code, codeVerifier: codeVerifier)
        return try await fetchUserProfile(accessToken: accessToken)
    }

    public func handleCallback(url: URL) {
        // ASWebAuthenticationSession handles the redirect automatically; kept for URL-scheme forwarding.
        _ = url
    }

    public func signOut() {
        tokenStore.delete(account: Self.accessTokenAccount)
        tokenStore.delete(account: Self.refreshTokenAccount)
        tokenStore.delete(account: Self.expiresAtAccount)
    }

    public func hasPersistedSession() -> Bool {
        if let refresh = tokenStore.load(account: Self.refreshTokenAccount), !refresh.isEmpty {
            return true
        }
        if let access = tokenStore.load(account: Self.accessTokenAccount), !access.isEmpty {
            return true
        }
        return false
    }

    public func refreshUserProfile() async -> GoogleAuthResult? {
        guard let token = await validAccessToken() else { return nil }
        return try? await fetchUserProfile(accessToken: token)
    }

    public func validAccessToken() async -> String? {
        if let token = tokenStore.load(account: Self.accessTokenAccount),
           let expRaw = tokenStore.load(account: Self.expiresAtAccount),
           let expTs = Double(expRaw),
           Date() < Date(timeIntervalSince1970: expTs) {
            return token
        }
        guard let refreshToken = tokenStore.load(account: Self.refreshTokenAccount),
              !refreshToken.isEmpty
        else {
            return nil
        }
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let params = [
            "client_id": configuration.clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ]
        request.httpBody = params
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)
        struct RefreshResponse: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Int?
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(RefreshResponse.self, from: data)
        else { return nil }
        try? tokenStore.save(decoded.access_token, account: Self.accessTokenAccount)
        if let newRefresh = decoded.refresh_token, !newRefresh.isEmpty {
            try? tokenStore.save(newRefresh, account: Self.refreshTokenAccount)
        }
        let expiresAt = Date().addingTimeInterval(TimeInterval(max(60, (decoded.expires_in ?? 3600) - 60)))
        try? tokenStore.save(String(expiresAt.timeIntervalSince1970), account: Self.expiresAtAccount)
        return decoded.access_token
    }

    public func currentAccessToken() -> String? {
        tokenStore.load(account: Self.accessTokenAccount)
    }

    private func exchangeCodeForToken(code: String, codeVerifier: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let params: [String: String] = [
            "client_id": configuration.clientID,
            "code": code,
            "code_verifier": codeVerifier,
            "grant_type": "authorization_code",
            "redirect_uri": configuration.redirectURI
        ]
        request.httpBody = params
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw AuthError.tokenExchangeFailed(body)
        }

        struct TokenResponse: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Int?
        }
        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        try tokenStore.save(decoded.access_token, account: Self.accessTokenAccount)
        if let refresh = decoded.refresh_token {
            try tokenStore.save(refresh, account: Self.refreshTokenAccount)
        }
        if let expiresIn = decoded.expires_in {
            let expiresAt = Date().addingTimeInterval(TimeInterval(max(60, expiresIn - 60)))
            try tokenStore.save(String(expiresAt.timeIntervalSince1970), account: Self.expiresAtAccount)
        }
        return decoded.access_token
    }

    private func fetchUserProfile(accessToken: String) async throws -> GoogleAuthResult {
        var request = URLRequest(url: URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw AuthError.profileFetchFailed(body)
        }

        struct UserInfo: Decodable {
            let sub: String
            let name: String?
            let email: String?
            let picture: String?
        }
        let info = try JSONDecoder().decode(UserInfo.self, from: data)
        return GoogleAuthResult(
            subjectId: info.sub,
            displayName: info.name ?? info.email ?? "Usuario Google",
            email: info.email,
            avatarURL: info.picture.flatMap(URL.init(string:))
        )
    }

    private static func generateRandomURLSafeString(length: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func pkceChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
