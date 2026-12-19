import Foundation
import AuthenticationServices
import CryptoKit
import UIKit

enum AuthError: LocalizedError {
    case noClientID, cancelled, signedOut, server(String)

    var errorDescription: String? {
        switch self {
        case .noClientID: return "Ajoute l'identifiant client Google dans les réglages."
        case .cancelled: return "Connexion annulée."
        case .signedOut: return "Reconnecte-toi à Google Drive."
        case .server(let m): return "Google a refusé la connexion : \(m)"
        }
    }
}

/// Google sign-in with the system web sheet (OAuth 2 + PKCE, no Google SDK).
/// The refresh token lives in the Keychain; access tokens are renewed when needed.
final class GoogleAuth: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GoogleAuth()

    @Published private(set) var signedIn: Bool
    private var accessToken: String?
    private var expiry = Date.distantPast
    private var webSession: ASWebAuthenticationSession?
    /// Read the films (drive.readonly) and write only the files Bobine creates itself (drive.file):
    /// its progress file in "Bobine Sync". The films are never modified.
    private let scope = "https://www.googleapis.com/auth/drive.readonly https://www.googleapis.com/auth/drive.file"
    /// Bumped when the scopes change, so the app asks to sign in again once.
    private static let scopeVersion = 2

    override init() {
        signedIn = Keychain.get("refresh_token") != nil
            && UserDefaults.standard.integer(forKey: "authScopeVersion") == Self.scopeVersion
        super.init()
    }

    private var clientID: String { Config.googleClientID }
    /// iOS clients use the reversed client ID as their redirect scheme.
    private var scheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }
    private var redirectURI: String { scheme + ":/oauth2redirect" }

    @MainActor
    func signIn() async throws {
        guard !clientID.isEmpty else { throw AuthError.noClientID }
        let verifier = Self.randomString()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        let authURL = c.url!
        let callbackScheme = scheme
        let callback: URL = try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: callbackScheme) { url, error in
                if let url {
                    cont.resume(returning: url)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    cont.resume(throwing: AuthError.cancelled)
                } else {
                    cont.resume(throwing: error ?? AuthError.cancelled)
                }
            }
            session.presentationContextProvider = self
            self.webSession = session
            session.start()
        }
        webSession = nil
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let err = items.first(where: { $0.name == "error" })?.value { throw AuthError.server(err) }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw AuthError.cancelled }
        let json = try await tokenRequest([
            "code": code, "client_id": clientID, "redirect_uri": redirectURI,
            "grant_type": "authorization_code", "code_verifier": verifier,
        ])
        guard let refresh = json["refresh_token"] as? String else { throw AuthError.server("pas de jeton de rafraîchissement") }
        Keychain.set(refresh, for: "refresh_token")
        UserDefaults.standard.set(Self.scopeVersion, forKey: "authScopeVersion")
        apply(json)
        signedIn = true
    }

    func signOut() {
        Keychain.set(nil, for: "refresh_token")
        accessToken = nil
        DispatchQueue.main.async { self.signedIn = false }
    }

    /// Forget the current access token (after a 401) so the next call gets a fresh one.
    func invalidate() {
        accessToken = nil
    }

    func token() async throws -> String {
        if let t = accessToken, expiry > Date().addingTimeInterval(120) { return t }
        guard let refresh = Keychain.get("refresh_token") else { throw AuthError.signedOut }
        do {
            let json = try await tokenRequest(["refresh_token": refresh, "client_id": clientID, "grant_type": "refresh_token"])
            apply(json)
            guard let t = accessToken else { throw AuthError.signedOut }
            return t
        } catch AuthError.server(let message) where message.contains("invalid_grant") {
            signOut()
            throw AuthError.signedOut
        }
    }

    private func apply(_ json: [String: Any]) {
        accessToken = json["access_token"] as? String
        let seconds = (json["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        expiry = Date().addingTimeInterval(seconds)
    }

    private func tokenRequest(_ form: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        req.httpBody = form.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)
        }.joined(separator: "&").data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw AuthError.server((json["error"] as? String) ?? "erreur \((resp as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        return json
    }

    private static func randomString() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URL
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
            return windows.first(where: { $0.isKeyWindow }) ?? windows.first ?? ASPresentationAnchor()
        }
    }
}
