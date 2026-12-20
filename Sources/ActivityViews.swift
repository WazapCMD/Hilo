import SwiftUI

extension IslandTab {
    var icon: String {
        switch self {
        case .music: "music.note"
        case .video: "play.rectangle.fill"
        case .clocks: "timer"
        case .notes: "note.text"
        case .notices: "bell.fill"
        case .today: "calendar"
        case .shelf: "tray.full.fill"
        }
    }
}

/// A tiny battery that fills to the current level, with a charge glow.
struct BatteryGlyph: View {
    let level: Int
    let charging: Bool
    @State private var shown: Double = 0

    var body: some View {
        let color = charging ? Hilo.charge : level <= PowerEvent.lowThreshold ? Hilo.danger : .white
        HStack(spacing: 5) {
            Text("\(level) %")
                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
                .fixedSize()
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(.white.opacity(0.45), lineWidth: 1)
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(color)
                        .frame(width: max(2, 19 * shown))
                        .padding(2)
                        .shadow(color: color.opacity(0.8), radius: charging ? 3 : 0)
                }
                .frame(width: 23, height: 11)
                Capsule().fill(.white.opacity(0.45)).frame(width: 1.5, height: 4)
            }
        }
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.1)) { shown = Double(level) / 100 } }
        .onChange(of: level) { _, new in withAnimation(Hilo.spring) { shown = Double(new) / 100 } }
        .accessibilityElement()
        .accessibilityLabel(charging ? "En charge, \(level) %" : "Batterie \(level) %")
    }
}

// MARK: - Expanded tabs

struct IslandActivityContent: View {
    @ObservedObject var activities: Activities
    @ObservedObject var updater: Updater
    let tab: IslandTab
    let openNotes: () -> Void
    let readNote: () -> Void
    let openClock: () -> Void
    let authorizeClock: () -> Void
    let controlStopwatch: (AppleClockActivity.StopwatchCommand) -> Void
    let openMessages: () -> Void

    var body: some View {
        switch tab {
        case .clocks: clocks
        case .notes: notes
        case .notices:
            if updater.available != nil || updater.busy || isFailure(updater.state) {
                UpdateCard(updater: updater)
            } else if let notice = activities.notice {
                announcement(notice)
            } else {
                EmptyState(icon: "bell.slash.fill", tint: .white.opacity(0.7),
                           message: "Aucune alerte. Messages et Raccourcis peuvent en afficher ici.") { EmptyView() }
            }
        case .music, .video, .today, .shelf:
            EmptyView()
        }
    }

    private func isFailure(_ state: Updater.State) -> Bool {
        if case .failed = state { return true }
        return false
    }

    // MARK: Clock

    private var clocks: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let timer = activities.quickTimer {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = timer.remaining(at: context.date)
                    HStack(alignment: .center, spacing: 14) {
                        TimerRing(progress: 1 - remaining / timer.total, color: Hilo.warning)
                            .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Label("Minuteur · \(timer.label)", systemImage: "timer")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Hilo.warning)
                            Text(Hilo.time(remaining.rounded(.up)))
                                .font(.system(size: 34, weight: .light, design: .rounded).monospacedDigit())
                                .contentTransition(.numericText(countsDown: true))
                                .animation(Hilo.snappy, value: Int(remaining))
                        }
                        Spacer(minLength: 0)
                        roundButton("xmark", label: "Annuler le minuteur", tint: .white, filled: false) {
                            activities.cancelQuickTimer()
                        }
                    }
                }
            } else if let clock = activities.clock {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 1) {
                        Label(clock.title, systemImage: clock.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Hilo.warning)
                        Text(clock.value)
                            .font(.system(size: 34, weight: .light, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(countsDown: !clock.isStopwatch))
                            .animation(Hilo.snappy, value: clock.value)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    Spacer(minLength: 0)
                    if clock.isStopwatch, activities.clockAuthorized {
                        if !clock.running {
                            roundButton(clock.canReset ? "arrow.counterclockwise" : "flag.fill",
                                        label: "Remettre à zéro", tint: .white, filled: false) {
                                controlStopwatch(.reset)
                            }
                            .disabled(!clock.canReset || activities.clockCommandPending)
                        }
                        roundButton(clock.running ? "pause.fill" : "play.fill",
                                    label: clock.running ? "Arrêter" : clock.canReset ? "Reprendre" : "Démarrer",
                                    tint: clock.running ? Hilo.warning : Hilo.charge, filled: true) {
                            controlStopwatch(clock.running ? .stop : .start)
                        }
                        .disabled(activities.clockCommandPending)
                    }
                    GlassIconButton(icon: "arrow.up.right", label: "Ouvrir Horloge", size: 30, action: openClock)
                }
            } else {
                quickTimers
                EmptyState(icon: activities.clockAuthorized ? "timer" : "lock.fill",
                           tint: Hilo.warning,
                           message: activities.clockAuthorized
                               ? "Lance un minuteur ou le chronomètre dans Horloge."
                               : "Autorise l’accès pour afficher l’activité d’Horloge.") {
                    Button("Ouvrir Horloge", action: openClock).buttonStyle(GlassPillStyle(prominent: activities.clockAuthorized))
                    if !activities.clockAuthorized {
                        Button("Autoriser l’accès", action: authorizeClock).buttonStyle(GlassPillStyle(prominent: true))
                    }
                }
            }
            if activities.clockCommandFailed {
                Label("Commande indisponible. Garde l’onglet Chronomètre ouvert dans Horloge.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Hilo.warning)
                    .transition(.lift)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Hilo.spring, value: activities.clock?.running)
    }

    private var quickTimers: some View {
        HStack(spacing: 6) {
            Image(systemName: "timer").font(.system(size: 11, weight: .semibold)).foregroundStyle(Hilo.warning)
            Text("Minuteur rapide").font(.system(size: 11.5, weight: .semibold))
            Spacer(minLength: 4)
            ForEach([1, 5, 10, 25], id: \.self) { minutes in
                Button("\(minutes) min") { withAnimation(Hilo.spring) { activities.startQuickTimer(minutes: minutes) } }
                    .buttonStyle(GlassPillStyle())
            }
        }
    }

    private func roundButton(_ icon: String, label: String, tint: Color, filled: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(filled ? tint : .white)
                .frame(width: 42, height: 42)
                .background(filled ? tint.opacity(0.22) : .white.opacity(0.12), in: Circle())
                .overlay { Circle().strokeBorder(filled ? tint.opacity(0.45) : .white.opacity(0.15), lineWidth: 0.75) }
        }
        .buttonStyle(PressableStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    // MARK: Notes

    private var notes: some View {
        let empty = activities.notePreview.isEmpty
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "note.text")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.yellow)
                .frame(width: 36, height: 36)
                .background(.yellow.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                Text(empty ? "Sélectionne une note dans Notes, puis affiche son aperçu ici." : activities.notePreview)
                    .font(.system(size: 12.5, weight: empty ? .medium : .regular))
                    .foregroundStyle(empty ? .white.opacity(0.8) : .white)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(activities.notePreview)
                    .transition(.lift)
                HStack(spacing: 6) {
                    Button("Afficher la sélection", action: readNote).buttonStyle(GlassPillStyle(prominent: true))
                    Button("Ouvrir Notes", action: openNotes).buttonStyle(GlassPillStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Hilo.spring, value: activities.notePreview)
    }

    // MARK: Alerts

    private func announcement(_ notice: ActivityNotice) -> some View {
        let color: Color = notice.kind == .message ? .cyan : notice.kind == .call ? .green : .orange
        return HStack(alignment: .top, spacing: 11) {
            Image(systemName: notice.kind.symbol + ".fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .symbolEffect(.bounce, options: .repeat(2), value: notice.title)
                .frame(width: 38, height: 38)
                .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(notice.heading)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(notice.title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 5) {
                if notice.sender != nil {
                    GlassIconButton(icon: "arrow.up.right", label: "Ouvrir Messages", size: 26, action: openMessages)
                }
                GlassIconButton(icon: "xmark", label: "Effacer l’alerte", size: 26, action: activities.clearNotice)
            }
        }
        .padding(11)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(LinearGradient(colors: [color.opacity(0.4), color.opacity(0.08)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }
}
