import SwiftUI

extension IslandTab {
    var icon: String {
        switch self {
        case .music: "music.note"
        case .video: "play.rectangle"
        case .clocks: "timer"
        case .notes: "note.text"
        case .notices: "bell"
        }
    }
}

struct CompactActivityView: View {
    @ObservedObject var activities: Activities
    var videoTitle: String?

    var body: some View {
        let clock = activities.clock
        let notice = activities.notice
        HStack {
            Image(systemName: notice?.kind.symbol ?? (clock?.running == true ? clock?.symbol : nil) ?? "play.rectangle")
            Spacer()
            Text(notice?.kind.label ?? (clock?.running == true ? clock?.value : nil) ?? videoTitle ?? "")
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .monospacedDigit()
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 12)
        .foregroundStyle(notice != nil ? Color.cyan : .white)
        .accessibilityElement(children: .combine)
    }
}

struct IslandActivityContent: View {
    @ObservedObject var activities: Activities
    let tab: IslandTab
    let openNotes: () -> Void
    let readNote: () -> Void
    let openClock: () -> Void
    let authorizeClock: () -> Void
    let controlStopwatch: (AppleClockActivity.StopwatchCommand) -> Void
    let openMessages: () -> Void

    var body: some View {
        switch tab {
        case .clocks:
            VStack(alignment: .leading, spacing: 9) {
                if let clock = activities.clock {
                    Label("\(clock.title) · \(clock.value)", systemImage: clock.symbol)
                        .font(.callout.monospacedDigit())
                        .lineLimit(1)
                } else {
                    Text(activities.clockAuthorized
                         ? "Ouvre Minuteurs ou Chronomètre dans Horloge."
                         : "Autorise l’accès pour afficher l’activité d’Horloge.")
                        .font(.callout)
                        .foregroundStyle(silver)
                }
                HStack {
                    if let clock = activities.clock, clock.isStopwatch, activities.clockAuthorized {
                        Button(clock.running ? "Arrêter" : clock.canReset ? "Reprendre" : "Démarrer") {
                            controlStopwatch(clock.running ? .stop : .start)
                        }
                        .disabled(activities.clockCommandPending)

                        if !clock.running {
                            Button("Remettre à zéro") { controlStopwatch(.reset) }
                                .disabled(!clock.canReset || activities.clockCommandPending)
                        }
                    }
                    Button("Ouvrir Horloge", action: openClock)
                    if !activities.clockAuthorized {
                        Button("Autoriser l’accès", action: authorizeClock)
                    }
                }
                .buttonStyle(.bordered)
                if activities.clockCommandFailed {
                    Text("Commande indisponible. Garde l’onglet Chronomètre ouvert dans Horloge.")
                        .font(.caption)
                        .foregroundStyle(silver)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .notes:
            VStack(alignment: .leading, spacing: 9) {
                Text(activities.notePreview.isEmpty
                     ? "Sélectionne une note dans Notes, puis affiche son aperçu ici."
                     : activities.notePreview)
                    .font(.callout)
                    .foregroundStyle(activities.notePreview.isEmpty ? silver : .white)
                    .lineLimit(3)
                HStack {
                    Button("Ouvrir Notes", action: openNotes)
                    Button("Afficher la sélection", action: readNote)
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .notices:
            if let notice = activities.notice {
                announcement(notice)
            } else {
                Label("Aucune alerte", systemImage: "bell")
                    .font(.callout)
                    .foregroundStyle(silver)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .music, .video:
            EmptyView()
        }
    }

    private func announcement(_ notice: ActivityNotice) -> some View {
        let color: Color = notice.kind == .message ? .cyan : notice.kind == .call ? .green : .orange
        return HStack(alignment: .top, spacing: 11) {
            Image(systemName: notice.kind.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(notice.heading)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(notice.title)
                    .font(.callout)
                    .foregroundStyle(silver)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 5) {
                if notice.sender != nil {
                    alertButton("arrow.up.right", label: "Ouvrir Messages", action: openMessages)
                }
                alertButton("xmark", label: "Effacer l’alerte", action: activities.clearNotice)
            }
        }
        .padding(10)
        .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(color.opacity(0.19))
                .allowsHitTesting(false)
        }
    }

    private func alertButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(.white.opacity(0.09), in: Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

}
