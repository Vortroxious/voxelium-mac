// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/AccountModel.swift), GPL-3.0; adapted for macOS.
import AppKit
import AuthenticationServices
import Foundation
import LauncherCore

/// The Microsoft account the user signed in with (tokens in the Keychain only, through
/// LauncherCore's AccountStore, which `vxl` shares). There are no offline accounts.
@MainActor
final class AccountModel: ObservableObject {
    enum SignIn: Equatable {
        case idle
        case waitingForUser(MicrosoftAuth.DeviceCode)
        case working(String)
        case failed(String)
    }

    @Published private(set) var account: MicrosoftAccount?
    @Published private(set) var signIn: SignIn = .idle

    /// Your own Azure app (client) ID, if one was bundled at build time; then sign-in
    /// uses the device code flow. Otherwise the Live web sign-in is used.
    let clientID: String?
    private let store: AccountStore
    private let log = Logger.shared
    private var task: Task<Void, Never>?
    private var webSession: ASWebAuthenticationSession?
    private let anchor = PresentationAnchor()

    init() {
        let id = Bundle.main.url(forResource: "microsoft-client-id", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        clientID = (id?.isEmpty ?? true) ? nil : id
        // scripts/test-dmg.sh starts the app with a Keychain service that holds
        // nothing, so a test run reads no account and macOS asks nothing.
        let service = ProcessInfo.processInfo.environment["VXL_ACCOUNT_SERVICE"] ?? AccountStore.service
        store = AccountStore(service: service, clientID: clientID)
        account = store.load()
    }

    func startSignIn() {
        let auth = store.auth
        task?.cancel()
        task = Task {
            do {
                let ms: MicrosoftAuth.MicrosoftTokens
                if clientID != nil {
                    signIn = .working("Contacting Microsoft…")
                    let code = try await auth.requestDeviceCode()
                    signIn = .waitingForUser(code)
                    ms = try await auth.pollForTokens(code)
                } else {
                    log.info("account", "Microsoft sign-in started (login.live.com web sign-in)")
                    signIn = .working("Waiting for the Microsoft sign-in page…")
                    let code = try await liveCode()
                    signIn = .working("Signing in to Microsoft…")
                    ms = try await auth.redeemLiveCode(code)
                }
                signIn = .working("Signing in to Xbox Live and Minecraft…")
                let acc = try await auth.minecraftAccount(from: ms)
                try store.save(acc)
                account = acc
                signIn = .idle
                log.info("account", "Signed in to Microsoft as \(acc.username)")
            } catch is CancellationError {
                log.info("account", "Microsoft sign-in cancelled")
                signIn = .idle
            } catch {
                signIn = .failed(String(describing: error))
                log.error("account", "Microsoft sign-in failed: \(error)")
            }
        }
    }

    /// Shows login.live.com in a web session and returns the authorization code.
    private func liveCode() async throws -> String {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            let session = ASWebAuthenticationSession(url: MicrosoftAuth.liveAuthorizeURL,
                                                     callbackURLScheme: MicrosoftAuth.liveCallbackScheme,
                                                     completionHandler: Self.liveCompletion(cont))
            session.presentationContextProvider = anchor
            session.prefersEphemeralWebBrowserSession = true
            webSession = session
            if !session.start() {
                cont.resume(throwing: AuthError.badResponse("Microsoft sign-in page (could not open)"))
            }
        }
    }

    /// The web session's completion handler. AuthenticationServices calls it on a queue of
    /// its own, so it must not belong to the main actor: written as a closure inside this
    /// class it did, and the runtime reported "data race detected" at each sign-in. It only
    /// resumes the continuation; the caller goes on on the main actor.
    nonisolated private static func liveCompletion(_ cont: CheckedContinuation<String, Error>) -> @Sendable (URL?, Error?) -> Void {
        { url, error in
            if let url {
                cont.resume(with: MicrosoftAuth.liveCode(from: url).mapError { $0 as Error })
            } else if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
                cont.resume(throwing: CancellationError())
            } else {
                cont.resume(throwing: error ?? AuthError.badResponse("Microsoft sign-in page"))
            }
        }
    }

    func cancelSignIn() {
        webSession?.cancel()
        webSession = nil
        task?.cancel()
        task = nil
        signIn = .idle
    }

    func signOut() {
        try? store.delete()
        account = nil
        log.info("account", "Signed out of Microsoft")
    }

    /// A launch identity with a valid Minecraft token (refreshed when near expiry).
    func launchIdentity() async throws -> LaunchIdentity {
        let (identity, acc) = try await store.launchIdentity()
        if acc != account { account = acc; log.info("account", "Refreshed the Minecraft token for \(acc.username)") }
        return identity
    }
}

/// Where the Microsoft page is presented: the launcher's key window.
private final class PresentationAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first ?? ASPresentationAnchor()
    }
}
