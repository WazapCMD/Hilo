import SwiftUI

extension IslandTab {
    var icon: String {
        switch self {
        case .music: "music.note"
        case .video: "play.rectangle.fill"
        case .clocks: "timer"
        case .notes: "note.text"
        case .notices: "bell.fill"
        }
    }
}

// MARK: - Compact live activity

/// The slim island around the notch: one glanceable thing on each side.
struct CompactActivityView: View {
    @ObservedObject var activities: Activities
    @ObservedObject var music: Music
    @ObservedObject var video: BrowserVideo
    var hasNotch: Bool

    private enum Kind: Hashable { case notice, power, clock, music, video, idle }

    private var kind: Kind {
        if activities.notice != nil { return .notice }
        if activities.power != nil { return .power }
        if activities.clock?.running == true { return .clock }
        if activities.musicLiveActivity, music.track?.playing == true { return .music }
        if video.current?.playing == true { return .video }
        return .idle
    }

    var body: some View {
        HStack(spacing: 8) {
            leading
            if !hasNotch { middle.frame(maxWidth: .infinity) } else { Spacer(minLength: 0) }
            trailing
        }
        .padding(.horizontal, 11)
        .padding(.top, hasNotch ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(kind)
        .transition(.lift)
        .animation(Hilo.spring, value: kind)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var leading: some View {
        switch kind {
        case .notice:
            if let notice = activities.notice {
                Image(systemName: notice.kind.symbol + ".fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(noticeColor(notice))
                    .symbolEffect(.bounce, options: .repeat(2), value: notice.title)
            }
        case .power:
            if let power = activities.power {
                Image(systemName: power.kind == .pluggedIn ? "bolt.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(power.kind == .pluggedIn ? Hilo.charge : Hilo.danger)
                    .symbolEffect(.bounce, value: power.level)
            }
        case .clock:
            Image(systemName: activities.clock?.symbol ?? "timer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Hilo.warning)
                .symbolEffect(.pulse, options: .repeating)
        case .music:
            Cover(image: music.artwork?.image, size: 21)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .shadow(color: (music.artwork?.tint.map { Color(nsColor: $0) } ?? .clear).opacity(0.7), radius: 5)
        case .video:
            VideoThumbnail(image: video.artwork?.image)
                .frame(width: 30, height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder private var middle: some View {
        switch kind {
        case .music:
            if let track = music.track {
                Marquee(text: track.title, font: .system(size: 11, weight: .semibold), speed: 22)
            }
        case .video:
            if let title = video.current?.title {
                Marquee(text: title, font: .system(size: 11, weight: .semibold), speed: 22)
            }
        case .notice:
            if let notice = activities.notice {
                Text(notice.heading).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
        case .power:
            if let power = activities.power {
                Text(power.kind == .pluggedIn ? "En charge" : "Batterie faible")
                    .font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
        case .clock:
            if let clock = activities.clock {
                Text(clock.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder private var trailing: some View {
        switch kind {
        case .notice:
            if let notice = activities.notice, hasNotch {
                Text(notice.kind == .message ? "Message" : notice.kind == .call ? "Appel" : "Alerte")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(noticeColor(notice))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        case .power:
            if let power = activities.power {
                BatteryGlyph(level: power.level, charging: power.kind == .pluggedIn)
            }
        case .clock:
            if let clock = activities.clock {
                Text(clock.value)
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Hilo.warning)
                    .contentTransition(.numericText(countsDown: !clock.isStopwatch))
                    .animation(Hilo.snappy, value: clock.value)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        case .music:
            AudioBars(playing: music.track?.playing == true, color: Hilo.accent(music.artwork?.tint), height: 12)
        case .video:
            AudioBars(playing: video.current?.playing == true, color: Hilo.accent(video.artwork?.tint), count: 3, height: 11)
        case .idle:
            EmptyView()
        }
    }

    private func noticeColor(_ notice: ActivityNotice) -> Color {
        notice.kind == .message ? .cyan : notice.kind == .call ? .green : .orange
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
            if let notice = activities.notice {
                announcement(notice)
            } else {
                EmptyState(icon: "bell.slash.fill", tint: .white.opacity(0.7),
                           message: "Aucune alerte. Messages et Raccourcis peuvent en afficher ici.") { EmptyView() }
            }
        case .music, .video:
            EmptyView()
        }
    }

    // MARK: Clock

    private var clocks: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let clock = activities.clock {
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
