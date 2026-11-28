import MINKCore
import SwiftUI

/// Sign in to sync with the phone and web apps. Without an account MINK works fully on
/// this Mac. Signing out keeps the cloud copy and removes this Mac's copy.
struct AccountView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var creating = false
    @State private var busy = false
    @State private var message: String?
    @State private var confirmSignOut = false

    var panel = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !panel { PageHeader(title: "Account", caption: "Sync") }
                if !model.syncAvailable {
                    Card { Text("Sync isn't set up in this build (no Supabase project configured). Everything is saved on this Mac.").font(.system(size: 12)).foregroundStyle(.secondary) }
                } else {
                    switch model.auth {
                    case .signedIn(_, let email): signedIn(email)
                    case .expired(_, let email): expired(email)
                    case .signedOut: form
                    }
                }
            }
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .padding(.top, 16).padding(.horizontal, 12).padding(.bottom, 24)
        }
    }

    private func signedIn(_ email: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label(email.isEmpty ? "Signed in" : email, systemImage: "person.crop.circle.fill").font(.system(size: 13, weight: .medium))
                if panel && model.panelMode(for: .account) == .expanded {
                    LabeledContent("Pending changes", value: "\(model.pending)")
                        .foregroundStyle(.secondary)
                }
                Text(statusText).font(.system(size: 12)).foregroundStyle(model.sync.phase == .error ? AnyShapeStyle(Mink.danger) : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Sync Now") { model.syncNow() }.disabled(model.sync.phase == .syncing)
                    Spacer()
                    Button("Sign Out…") { confirmSignOut = true }
                }
                .controlSize(.small)
            }
        }
        .confirmationDialog("Sign out of MINK?", isPresented: $confirmSignOut) {
            Button("Sign Out", role: .destructive) { Task { busy = true; await model.signOut(); busy = false } }
        } message: {
            Text(model.pending > 0
                 ? "\(model.pending) change\(model.pending == 1 ? " hasn’t" : "s haven’t") synced yet and will be lost from this Mac if they can't be sent now. Your account keeps everything else."
                 : "Your data stays in your account. This Mac's copy is removed.")
        }
    }

    private func expired(_ email: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Card {
                Text("Your session for \(email) has ended (for example, the password changed). Sign in again to keep syncing. Your data is still here.")
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            form
        }
    }

    private var statusText: String {
        switch model.sync.phase {
        case .syncing: return "Syncing…"
        case .offline: return model.sync.message ?? "Offline."
        case .error: return model.sync.message ?? "Sync problem. It will try again."
        default:
            let pending = model.pending > 0 ? " \(model.pending) change\(model.pending == 1 ? "" : "s") waiting." : ""
            guard let at = model.sync.lastSyncedAt else { return "Not synced yet." + pending }
            let date = Date(timeIntervalSince1970: Double(at) / 1000)
            return "Synced \(date.formatted(.relative(presentation: .named)))." + pending
        }
    }

    private var form: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text(creating ? "Create an account" : "Sign in to sync with your phone and the web app.").font(.system(size: 12)).foregroundStyle(.secondary)
                TextField("Email", text: $email).textFieldStyle(.roundedBorder).textContentType(.username)
                SecureField("Password", text: $password).textFieldStyle(.roundedBorder).textContentType(creating ? .newPassword : .password)
                    .onSubmit(submit)
                if let message { Text(message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                HStack {
                    Button(creating ? "I have an account" : "Create account") { creating.toggle(); message = nil }.buttonStyle(.link).controlSize(.small)
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    Button(creating ? "Create Account" : "Sign In", action: submit).buttonStyle(.borderedProminent).controlSize(.small)
                        .disabled(busy || email.isEmpty || password.count < 6)
                        .keyboardShortcut(.defaultAction)
                }
                Text("Your data on this Mac is merged into the account the first time you sign in.").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
        }
    }

    private func submit() {
        guard !busy, !email.isEmpty, password.count >= 6 else { return }
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do {
                if creating {
                    if case .confirmEmail(let e) = try await model.signUp(email: email, password: password) {
                        message = "Check \(e) for a confirmation link, then sign in."
                        creating = false
                    }
                } else {
                    try await model.signIn(email: email, password: password)
                }
                password = ""
            } catch let e as APIError {
                message = e.message
            } catch {
                message = "Couldn't reach the server. Check your connection."
            }
        }
    }
}
