import Foundation

/// The signed-in Microsoft account, kept as one Keychain item (tokens never go to
/// files or logs). Shared by the app and `vxl`. On the Mac this is the login
/// keychain; macOS may ask once before another program reads the item.
public struct AccountStore: Sendable {
    public static let service = "io.github.voxelium.mac.microsoft"
    let keychain: KeychainStore
    let key: String
    /// Your own Azure app ID once Mojang approves it; nil = Live web sign-in.
    public let clientID: String?

    public init(service: String = AccountStore.service, key: String = "default", clientID: String? = nil) {
        keychain = KeychainStore(service: service)
        self.key = key
        self.clientID = clientID
    }

    public func load() -> MicrosoftAccount? {
        keychain.read(key).flatMap { try? JSONDecoder().decode(MicrosoftAccount.self, from: $0) }
    }

    public func save(_ account: MicrosoftAccount) throws {
        try keychain.write(try JSONEncoder().encode(account), for: key)
    }

    public func delete() throws { try keychain.delete(key) }

    /// The flow for a new sign-in.
    public var auth: MicrosoftAuth { clientID.map { MicrosoftAuth(clientID: $0) } ?? .live() }

    /// The flow for an existing account: the client ID it signed in with.
    public func auth(for account: MicrosoftAccount) -> MicrosoftAuth {
        guard let id = account.clientID, id != MicrosoftAuth.liveClientID else { return .live() }
        return MicrosoftAuth(clientID: id)
    }

    /// A launch identity with a current Minecraft token, refreshed and saved when
    /// it is near expiry.
    public func launchIdentity() async throws -> (identity: LaunchIdentity, account: MicrosoftAccount) {
        guard let account = load() else { throw AuthError.signInAgain }
        let valid = try await auth(for: account).validAccount(account)
        if valid != account { try save(valid) }
        return (valid.identity, valid)
    }
}
