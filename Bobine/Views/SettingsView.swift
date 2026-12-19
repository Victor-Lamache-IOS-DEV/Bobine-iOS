import SwiftUI

struct SignInView: View {
    @EnvironmentObject private var auth: GoogleAuth
    @EnvironmentObject private var library: Library
    @AppStorage("googleClientID") private var clientID = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "film.stack.fill")
                .font(.system(size: 64))
                .foregroundStyle(Theme.red)
            Text("Bobine").font(.largeTitle.bold())
            Text("Tes films de Google Drive, à télécharger et regarder partout.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondary)
            if !Config.hasBuiltInClientID {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Identifiant client Google (type iOS)").font(.caption).foregroundStyle(Theme.secondary)
                    TextField("xxxx.apps.googleusercontent.com", text: $clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            Button {
                Task { await signIn() }
            } label: {
                HStack {
                    if busy { ProgressView().tint(.black) }
                    Text("Se connecter à Google Drive")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(BigButton(primary: true))
            .disabled(busy)
            if let error {
                Text(error).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
            Spacer()
            Text("Bobine lit seulement ton Drive : il ne modifie et ne supprime jamais rien dessus.")
                .font(.caption).foregroundStyle(Color(white: 0.4)).multilineTextAlignment(.center)
        }
        .padding(28)
        .background(Color.black.ignoresSafeArea())
    }

    @MainActor
    private func signIn() async {
        busy = true
        defer { busy = false }
        do {
            try await auth.signIn()
            error = nil
            await library.refresh()
        } catch AuthError.cancelled {
            error = nil
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var auth: GoogleAuth
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @Environment(\.dismiss) private var dismiss

    @AppStorage("driveFolder") private var folder = "Films"
    @AppStorage("tmdbKey") private var tmdbKey = ""
    @AppStorage("deleteAfterWatching") private var deleteAfterWatching = true
    @State private var confirmDeleteAll = false
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Supprimer un film du téléphone quand il est fini", isOn: $deleteAfterWatching)
                } footer: {
                    Text("Le film reste toujours sur ton Google Drive.")
                }

                Section("Google Drive") {
                    LabeledContent("Dossier des films") {
                        TextField("Films", text: $folder)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Button("Se déconnecter", role: .destructive) { confirmSignOut = true }
                }

                Section {
                    TextField("Clé API ou jeton de lecture", text: $tmdbKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Affiches et résumés (TMDB)")
                } footer: {
                    Text("La même clé gratuite que dans Bobine sur le PC (themoviedb.org → Paramètres → API).")
                }

                Section("Stockage") {
                    LabeledContent("Films sur le téléphone", value: "\(downloads.local.count) · \(Format.size(downloads.usedSpace))")
                    LabeledContent("Espace libre", value: Format.size(AppPaths.freeSpace))
                    if !downloads.local.isEmpty {
                        Button("Supprimer tous les films du téléphone", role: .destructive) { confirmDeleteAll = true }
                    }
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .onDisappear {
                Task { @MainActor in
                    library.resetMetaIfKeyChanged()
                    await library.refresh()
                }
            }
            .confirmationDialog("Supprimer tous les films du téléphone ?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("Tout supprimer", role: .destructive) { downloads.deleteAll() }
            } message: {
                Text("Ils restent sur ton Google Drive.")
            }
            .confirmationDialog("Se déconnecter de Google Drive ?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Se déconnecter", role: .destructive) {
                    auth.signOut()
                    dismiss()
                }
            } message: {
                Text("Les films déjà téléchargés restent sur le téléphone.")
            }
        }
    }
}
