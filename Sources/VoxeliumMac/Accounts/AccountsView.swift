// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/Accounts/AccountsView.swift), GPL-3.0; adapted for macOS.
import AppKit
import SwiftUI
import LauncherCore

/// Accounts: who you play as. The Microsoft account, signed in on Microsoft's page with
/// the tokens in the Keychain. (Voxelium for iOS also has an offline profile; the Mac
/// launcher plays with a Microsoft account that owns Minecraft only.)
struct AccountsView: View {
    @EnvironmentObject var model: LauncherModel
    @EnvironmentObject var accounts: AccountModel
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    PageHeader("Accounts")
                    SectionLabel("Play as")
                    if let acc = accounts.account {
                        AccountRow(title: acc.username, detail: "Microsoft · single-player, servers and Realms", systemImage: "person.badge.key.fill",
                                   selected: true) {}
                    } else {
                        Text("Sign in with the Microsoft account that owns Minecraft: Java Edition to play.")
                            .font(.vxBody).foregroundStyle(VX.onSurfaceVariant)
                    }

                    SectionLabel("Microsoft account").padding(.top, 8)
                    microsoft
                }
                .vxAnimation(VX.Motion.content, value: accounts.account?.username)
                .padding(.horizontal, VX.pageMargin).padding(.bottom, 16)
                .frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .vxPage()
        }
        .confirmationDialog("Sign out of \(accounts.account?.username ?? "Microsoft")?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { accounts.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Voxelium forgets this account's sign-in. Your worlds and versions stay. You need to sign in again to play.")
        }
    }

    @ViewBuilder private var microsoft: some View {
        if let acc = accounts.account {
            VStack(alignment: .leading, spacing: 10) {
                LabeledContent("Signed in as", value: acc.username)
                LabeledContent("Sign-in valid until") {
                    Text(acc.minecraftTokenExpiry, format: .dateTime.day().month().hour().minute())
                }
                Text("Voxelium renews the sign-in by itself while you're online.")
                    .font(.vxCaption).foregroundStyle(VX.onSurfaceVariant)
                Button("Sign out") { confirmSignOut = true }
                    .buttonStyle(OutlineButtonStyle(tint: VX.error, height: 40))
            }
            .font(.subheadline).foregroundStyle(VX.onSurface)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(VX.surface, in: RoundedRectangle(cornerRadius: VX.Radius.medium))
        } else {
            SignInCard()
        }
    }
}

/// One account to play as, checked when it's the one Play uses.
private struct AccountRow: View {
    let title: String
    let detail: String
    let systemImage: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RowCard(selected: selected) {
                Image(systemName: systemImage).font(.body).foregroundStyle(VX.onSecondaryContainer)
                    .frame(width: 40, height: 40)
                    .background(VX.secondaryContainer, in: RoundedRectangle(cornerRadius: VX.Radius.small))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.vxHeadline).foregroundStyle(VX.onSurface).lineLimit(1)
                    Text(detail).font(.vxCaption).foregroundStyle(selected ? VX.onPrimaryContainer : VX.onSurfaceVariant).lineLimit(1)
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(VX.primary) }
            }
        }
        .buttonStyle(.vxPressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Microsoft sign-in: the button, then each step of it (device code or Microsoft's web page).
private struct SignInCard: View {
    @EnvironmentObject var accounts: AccountModel
    @EnvironmentObject var toasts: ToastCenter
    @Environment(\.openURL) private var openURL

    /// Each step fades and blurs into the next (Modrinth's modal steps do the same), so the
    /// card changes size smoothly; a failure shakes once.
    var body: some View {
        ZStack(alignment: .topLeading) { step.vxTransition(AnyTransition(.blurReplace)) }
            .vxAnimation(VX.Motion.content, value: Self.kind(accounts.signIn))
    }

    private static func kind(_ s: AccountModel.SignIn) -> Int {
        switch s {
        case .idle: 0
        case .working: 1
        case .waitingForUser: 2
        case .failed: 3
        }
    }

    @ViewBuilder private var step: some View {
        switch accounts.signIn {
        case .idle:
            VStack(alignment: .leading, spacing: 10) {
                Text("The account must own Minecraft: Java Edition. You sign in on Microsoft's own page; Voxelium never sees your password, and the sign-in is kept in your Mac's Keychain.")
                    .font(.vxCaption).foregroundStyle(VX.onSurfaceVariant)
                Button { accounts.startSignIn() } label: {
                    SwiftUI.Label("Sign in with Microsoft", systemImage: "person.badge.key")
                }
                .buttonStyle(PrimaryButtonStyle(height: 48))
            }
            .padding(14)
            .background(VX.surface, in: RoundedRectangle(cornerRadius: VX.Radius.medium))
        case .working(let message):
            Banner(.progress, message) { cancel }
        case .waitingForUser(let code):
            VStack(alignment: .leading, spacing: 10) {
                Text("Enter this code at \(code.verificationURL.host ?? "microsoft.com/link")").font(.subheadline)
                Text(code.userCode).font(.system(.largeTitle, design: .monospaced).weight(.heavy))
                    .foregroundStyle(VX.primary).textSelection(.enabled)
                    .accessibilityLabel("Code \(code.userCode.map(String.init).joined(separator: " "))")
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for you to approve…").font(.vxCaption).foregroundStyle(VX.onSurfaceVariant)
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code.userCode, forType: .string)
                    toasts.show("Code copied: paste it on Microsoft's page", symbol: "doc.on.clipboard")
                    openURL(code.verificationURL)
                } label: { SwiftUI.Label("Copy code and open the page", systemImage: "safari") }
                .buttonStyle(PrimaryButtonStyle(height: 48))
                cancel
            }
            .foregroundStyle(VX.onSurface)
            .padding(14)
            .background(VX.surface, in: RoundedRectangle(cornerRadius: VX.Radius.medium))
        case .failed(let message):
            Banner(.error, "Sign-in didn't work", message: message) {
                Button("Try again") { accounts.startSignIn() }.font(.footnote.weight(.bold))
            }
            .vxShake(trigger: message)
        }
    }

    private var cancel: some View {
        Button("Cancel") { accounts.cancelSignIn() }.font(.footnote.weight(.bold))
    }
}
