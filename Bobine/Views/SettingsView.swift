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
            Text("Bobine ne modifie ni ne supprime jamais tes films. Il écrit seulement ta progression dans le dossier « Bobine Sync » de ton Drive, pour la partager avec le PC.")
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
    @EnvironmentObject private var sync: Sync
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
                    LabeledContent("Dernière synchro") {
                        if let d = sync.lastSync {
                            Text(d, style: .relative)
                        } else {
                            Text("jamais")
                        }
                    }
                    if let e = sync.lastError {
                        Text(e).font(.caption).foregroundStyle(.orange)
                    }
                    Button("Synchroniser maintenant") {
                        Task { @MainActor in await sync.run() }
                    }
                } header: {
                    Text("Reprise partagée avec le PC")
                } footer: {
                    Text("Ta position dans chaque film et ta liste passent par le dossier « Bobine Sync » de ton Drive. Sans connexion, tout marche quand même et la synchro se fait au retour du réseau.")
                }

                Section {
                    TextField(Config.builtInTMDBKey.isEmpty ? "Colle ta clé API TMDB" : "Clé intégrée", text: $tmdbKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Recharger les affiches et infos") {
                        Task { @MainActor in await library.reloadMeta() }
                    }
                } header: {
                    Text("Affiches et infos (TMDB)")
                } footer: {
                    Text(Config.builtInTMDBKey.isEmpty ? "Clé gratuite sur themoviedb.org → Paramètres → API." : "Laisse vide pour utiliser la clé intégrée.")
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
                Task { @MainActor in await library.refresh() }
            }
            .confirmationDialog("Supprimer tous les films du téléphone ?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("Tout supprimer", role: .destructive) { downloads.deleteAll() }
            } message: {
                Text("Ils restent sur ton Google Drive.")
            }
            .confirmationDialog("Se déconnecter de Google Drive ?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Se déconnecter", role: .destructive) {
                    auth.signOut()
                    Sync.shared.reset()
                    dismiss()
                }
            } message: {
                Text("Les films déjà téléchargés restent sur le téléphone.")
            }
        }
    }
}
