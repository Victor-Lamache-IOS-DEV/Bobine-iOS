import SwiftUI

struct FilmDetailView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @Environment(\.dismiss) private var dismiss
    let film: Film
    let onPlay: (Film) -> Void

    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Poster(film: film, wide: true)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                Text(library.title(film)).font(.title.bold())
                Text(facts).font(.subheadline).foregroundStyle(Theme.secondary)

                actions

                if let overview = library.meta[film.id]?.overview, !overview.isEmpty {
                    Text(overview).font(.body).foregroundStyle(Color(white: 0.85))
                }

                Text(film.file.name).font(.caption2).foregroundStyle(Color(white: 0.4)).textSelection(.enabled)
            }
            .padding(20)
        }
        .background(Color.black)
        .presentationDragIndicator(.visible)
        .confirmationDialog("Supprimer du téléphone ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer (\(Format.size(film.file.bytes)))", role: .destructive) { downloads.delete(film.id) }
        } message: {
            Text("Le film reste sur ton Google Drive, tu pourras le retélécharger.")
        }
    }

    private var facts: String {
        var parts: [String] = []
        if let y = film.year { parts.append(String(y)) }
        if let d = film.duration { parts.append(Format.duration(d)) }
        if let q = film.quality { parts.append(q) }
        if film.file.bytes > 0 { parts.append(Format.size(film.file.bytes)) }
        if let r = library.meta[film.id]?.rating, r > 0 { parts.append(String(format: "★ %.1f", r)) }
        if watch.entry(film.id).watched { parts.append("Vu") }
        return parts.joined(separator: "  ·  ")
    }

    @ViewBuilder private var actions: some View {
        if downloads.isLocal(film.id) {
            VStack(spacing: 10) {
                Button { onPlay(film) } label: {
                    Label(resumeLabel, systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(BigButton(primary: true))
                Button { confirmDelete = true } label: {
                    Label("Supprimer du téléphone", systemImage: "trash").frame(maxWidth: .infinity)
                }
                .buttonStyle(BigButton(primary: false))
            }
        } else if let job = downloads.jobs[film.id] {
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: job.fraction).tint(Theme.red)
                if let failed = job.failed {
                    Text(failed).font(.footnote).foregroundStyle(.orange)
                    HStack {
                        Button { downloads.start(film) } label: {
                            Label("Réessayer", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton(primary: true))
                        Button { downloads.cancel(film.id) } label: { Text("Annuler").frame(maxWidth: .infinity) }
                            .buttonStyle(BigButton(primary: false))
                    }
                } else {
                    HStack {
                        Text("\(Format.size(job.received)) / \(Format.size(job.total))")
                        Spacer()
                        if job.speed > 0 {
                            Text("\(Format.size(Int64(job.speed)))/s")
                            if job.total > job.received {
                                Text("· \(Format.clock(Double(job.total - job.received) / job.speed))")
                            }
                        }
                    }
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.secondary)
                    Button { downloads.cancel(film.id) } label: {
                        Label("Annuler le téléchargement", systemImage: "xmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(BigButton(primary: false))
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Button { downloads.start(film) } label: {
                    Label("Télécharger" + (film.file.bytes > 0 ? " (\(Format.size(film.file.bytes)))" : ""),
                          systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(BigButton(primary: true))
                Text("Espace libre : \(Format.size(AppPaths.freeSpace))")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
        }
    }

    private var resumeLabel: String {
        let pos = watch.resumePosition(film.id)
        return pos > 0 ? "Reprendre à \(Format.clock(pos))" : "Lecture"
    }
}

struct BigButton: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 14)
            .foregroundStyle(primary ? Color.black : Color.white)
            .background(primary ? Color.white : Color(white: 0.18), in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
