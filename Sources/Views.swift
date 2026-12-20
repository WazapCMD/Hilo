import AppKit
import SwiftUI

let graphite = Color(red: 0.075, green: 0.075, blue: 0.081)
let silver = Color(white: 0.82)

private struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct BlurFade: ViewModifier {
    let radius: CGFloat
    let opacity: Double
    func body(content: Content) -> some View { content.blur(radius: radius).opacity(opacity) }
}

extension AnyTransition {
    /// Content dissolves through a blur while gently scaling from the top, like a morphing island.
    static var glass: AnyTransition {
        .modifier(active: BlurFade(radius: 10, opacity: 0), identity: BlurFade(radius: 0, opacity: 1))
            .combined(with: .scale(scale: 0.94, anchor: .top))
    }

    static var lift: AnyTransition {
        .modifier(active: BlurFade(radius: 6, opacity: 0), identity: BlurFade(radius: 0, opacity: 1))
            .combined(with: .offset(y: 6))
    }
}

// MARK: - Island

struct IslandView: View {
    @ObservedObject var music: Music
    @ObservedObject var activities: Activities
    @ObservedObject var video: BrowserVideo
    @ObservedObject var devices: Devices
    @ObservedObject var shelf: Shelf
    @ObservedObject var agenda: Agenda
    @ObservedObject var weather: Weather
    @ObservedObject var updater: Updater
    @ObservedObject var prefs: Preferences
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabHighlight
    @State private var pointer: CGPoint?
    var notchHeight: CGFloat
    var hasNotch: Bool
    var openNotes: () -> Void
    var readNote: () -> Void
    var openClock: () -> Void
    var authorizeClock: () -> Void
    var controlStopwatch: (AppleClockActivity.StopwatchCommand) -> Void
    var openMessages: () -> Void
    private var selected: IslandTab { activities.selectedTab }
    var openSpotify: () -> Void
    var retrySpotify: () -> Void
    var quitDemo: () -> Void
    var openAutomation: () -> Void
    var openBrowser: () -> Void
    var showStage: () -> Void
    var showVideoStage: () -> Void
    var openSettings: () -> Void
    var acceptsDrops = true

    static func visibleTabs(video: BrowserVideo) -> [IslandTab] {
        IslandTab.allCases.filter { $0 != .video || video.browser != nil }
    }

    /// Closed on a notched Mac: the camera housing's outline. Open: the usual rounded panel.
    private var outline: AnyShape {
        if activities.compact && hasNotch { return AnyShape(NotchShape()) }
        if #available(macOS 26.0, *) { return AnyShape(RoundedRectangle(cornerRadius: 26, style: .continuous)) }
        return AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26, style: .continuous))
    }

    private var artworkTint: NSColor? {
        switch selected {
        case .music: music.artwork?.tint
        case .video: video.artwork?.tint
        default: nil
        }
    }

    private var accent: Color { Hilo.accent(artworkTint) }
    private var motion: Animation? { reduceMotion ? nil : Hilo.spring }

    var body: some View {
        ZStack(alignment: .top) {
            if activities.compact {
                CompactActivityView(activities: activities, music: music, video: video, devices: devices, agenda: agenda,
                                    weather: weather, updater: updater, prefs: prefs, hasNotch: hasNotch)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            } else {
                expanded
                    .transition(.glass)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { surface.accessibilityHidden(true).allowsHitTesting(false) }
        .clipShape(outline)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .modifier(ShelfDrop(shelf: shelf, enabled: acceptsDrops))
        .onContinuousHover { phase in
            switch phase {
            case .active(let location): pointer = location
            case .ended: withAnimation(.easeOut(duration: 0.3)) { pointer = nil }
            }
        }
        .animation(motion, value: activities.compact)
        .sensoryFeedback(.alignment, trigger: activities.compact) { _, compact in !compact }
        .sensoryFeedback(.levelChange, trigger: selected)
    }

    // MARK: Expanded

    private var expanded: some View {
        VStack(spacing: 10) {
            Color.clear.frame(height: notchHeight)
            HStack(spacing: 8) {
                tabBar
                if music.demo, selected == .music, !Showcase.active {
                    Button(action: quitDemo) {
                        Label("Démo", systemImage: "xmark")
                            .labelStyle(.titleAndIcon)
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(GlassPillStyle())
                    .help("Quitter la démo")
                    .transition(.lift)
                }
            }
            ZStack(alignment: .topLeading) {
                content
                    .id(selected)
                    .transition(.lift)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .animation(motion, value: selected)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
        .legible(reduceTransparency ? 0 : 0.42)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(Self.visibleTabs(video: video), id: \.self) { tab in
                TabButton(tab: tab, selected: selected == tab, namespace: tabHighlight, badge: badge(for: tab)) {
                    withAnimation(motion) { activities.selectedTab = tab }
                }
            }
        }
        .padding(3)
        .background(.black.opacity(0.18), in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(0.07), lineWidth: 0.75) }
    }

    private func badge(for tab: IslandTab) -> Color? {
        switch tab {
        case .music: music.track?.playing == true ? accent : nil
        case .video: video.current?.playing == true ? .red : nil
        case .clocks: activities.clock?.running == true ? Hilo.warning : nil
        case .notices: updater.available != nil ? .yellow : activities.notice != nil ? .cyan : nil
        case .today: agenda.imminent() != nil ? .blue : nil
        case .shelf: shelf.items.isEmpty ? nil : .white
        case .notes: nil
        }
    }

    @ViewBuilder private var content: some View {
        switch selected {
        case .music:
            if let track = music.track {
                player(track)
            } else {
                EmptyState(icon: "music.note", tint: .green, message: music.status) {
                    if music.permissionDenied {
                        Button("Ouvrir Automatisation", action: openAutomation).buttonStyle(GlassPillStyle(prominent: true))
                        Button("Réessayer", action: retrySpotify).buttonStyle(GlassPillStyle())
                    } else {
                        Button("Ouvrir Spotify", action: openSpotify).buttonStyle(GlassPillStyle(prominent: true))
                    }
                }
            }
        case .video:
            videoContent
        case .today:
            TodayContent(agenda: agenda, weather: weather, openSettings: openSettings)
        case .shelf:
            ShelfContent(shelf: shelf)
        default:
            IslandActivityContent(activities: activities, updater: updater, tab: selected,
                                  openNotes: openNotes, readNote: readNote,
                                  openClock: openClock, authorizeClock: authorizeClock,
                                  controlStopwatch: controlStopwatch, openMessages: openMessages)
        }
    }

    // MARK: Music

    private func player(_ track: Track) -> some View {
        HStack(alignment: .center, spacing: 15) {
            Cover(image: music.artwork?.image, size: 88)
                .tilt3D(maxAngle: 16, cornerRadius: 15)
                .shadow(color: (artworkTint.map { Color(nsColor: $0) } ?? .black).opacity(0.55), radius: 16, x: 0, y: 8)
                .scaleEffect(track.playing ? 1 : 0.9)
                .saturation(track.playing ? 1 : 0.6)
                .animation(motion, value: track.playing)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .center, spacing: 10) {
                    Marquee(text: track.title, font: .rounded(15.5, .semibold))
                        .id(track.title)
                        .transition(.lift)
                    AudioBars(playing: track.playing, color: accent, height: 13)
                }
                Text(track.artist)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(silver)
                    .lineLimit(1)
                detailLine(track)
                    .padding(.top, 1)
                Progress(track: track, seek: music.seek, accent: accent)
                    .padding(.top, 2)
                HStack(spacing: 0) {
                    GlassIconButton(icon: "arrow.up.right", label: "Ouvrir Spotify", size: 26, action: openSpotify)
                    Spacer(minLength: 4)
                    Controls(music: music, track: track, size: 14)
                    Spacer(minLength: 4)
                    GlassIconButton(icon: "arrow.up.left.and.arrow.down.right", label: "Mode musique plein écran",
                                    size: 26, action: showStage)
                }
            }
            .animation(motion, value: track.title)
        }
    }

    /// One line under the artist: the volume meter while scrolling, else the live lyric, else the album.
    @ViewBuilder private func detailLine(_ track: Track) -> some View {
        ZStack(alignment: .leading) {
            if music.volumeVisible, let volume = music.volume {
                VolumeMeter(level: volume / 100, accent: accent)
                    .transition(.lift)
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let lyric = music.lyric(at: context.date)
                    let line = lyric ?? track.album
                    Text(line)
                        .font(.system(size: 11.5, weight: lyric == nil ? .regular : .semibold))
                        .foregroundStyle(lyric == nil ? AnyShapeStyle(silver.opacity(0.7)) : AnyShapeStyle(accent))
                        .lineLimit(1)
                        .id(line)
                        .transition(.lift)
                        .animation(motion, value: line)
                }
                .transition(.lift)
            }
        }
        .frame(height: 15, alignment: .leading)
        .animation(motion, value: music.volumeVisible)
    }

    // MARK: Video

    private var videoContent: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let current = video.current {
                HStack(spacing: 14) {
                    VideoThumbnail(image: video.artwork?.image)
                        .frame(width: 136, height: 77)
                        .tilt3D(maxAngle: 12, cornerRadius: 14)
                        .shadow(color: (artworkTint.map { Color(nsColor: $0) } ?? .black).opacity(0.5), radius: 14, x: 0, y: 7)
                        .scaleEffect(current.playing ? 1 : 0.93)
                        .animation(motion, value: current.playing)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(current.title)
                            .font(.rounded(14, .semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Image(systemName: "globe").font(.system(size: 10, weight: .semibold))
                            Text(current.host ?? "Vidéo").lineLimit(1)
                            AudioBars(playing: current.playing, color: accent, count: 3, height: 9)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(silver)
                        HStack(spacing: 8) {
                            Button { video.togglePlayback() } label: {
                                Image(systemName: current.playing ? "pause.fill" : "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .contentTransition(.symbolEffect(.replace))
                                    .frame(width: 34, height: 34)
                                    .foregroundStyle(.black)
                                    .background(.white, in: Circle())
                            }
                            .buttonStyle(PressableStyle())
                            .disabled(video.controlling)
                            .help(current.playing ? "Pause" : "Lecture")
                            GlassIconButton(icon: "arrow.up.left.and.arrow.down.right", label: "Vidéo plein écran",
                                            size: 28, action: showVideoStage)
                        }
                    }
                }
                if video.playbackError {
                    Label("La commande a échoué. Reviens à la vidéo dans le navigateur, puis réessaie.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Hilo.warning)
                        .lineLimit(2)
                        .transition(.lift)
                }
            } else if let browser = video.browser {
                EmptyState(icon: video.connection == .automationDenied ? "lock.fill" : "play.rectangle.fill",
                           tint: video.connection == .automationDenied ? Hilo.warning : .red,
                           message: video.connection.message(browser: browser)) {
                    if video.connection == .automationDenied {
                        Button("Ouvrir Automatisation", action: openAutomation).buttonStyle(GlassPillStyle(prominent: true))
                    } else {
                        Button("Ouvrir \(browser.name)", action: openBrowser).buttonStyle(GlassPillStyle(prominent: true))
                    }
                    if video.connection != .checking {
                        Button("Réessayer", action: video.retry).buttonStyle(GlassPillStyle())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(motion, value: video.playbackError)
    }

    // MARK: Surface

    private var surface: some View {
        ZStack(alignment: .top) {
            if activities.compact && hasNotch {
                // Pure black, to merge with the camera housing.
                Color.black
            } else if reduceTransparency {
                graphite
            } else {
                if #available(macOS 26.0, *) {
                    Color.clear.glassEffect(.clear.tint(.black.opacity(0.22)),
                                            in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
                if #unavailable(macOS 26.0) {
                    Backdrop()
                }
                switch prefs.theme {
                case .glass:
                    let d = prefs.depth
                    LinearGradient(colors: [.black.opacity(0.08 + d * 0.6), .black.opacity(d * 0.5), .black.opacity(0.04 + d * 0.55)],
                                   startPoint: .top, endPoint: .bottom)
                case .black:
                    Color.black.opacity(0.9 + prefs.depth * 0.1)
                case .tinted:
                    LinearGradient(colors: [Color(nsColor: prefs.tint).opacity(0.3 + prefs.depth * 0.5),
                                            Color(nsColor: prefs.tint).opacity(0.15 + prefs.depth * 0.45)],
                                   startPoint: .top, endPoint: .bottom)
                    Color.black.opacity(0.1)
                }

                if !activities.compact, let artworkTint {
                    RadialGradient(colors: [Color(nsColor: artworkTint).opacity(0.30), .clear],
                                   center: .bottomLeading, startRadius: 10, endRadius: 280)
                    RadialGradient(colors: [Color(nsColor: artworkTint).opacity(0.12), .clear],
                                   center: .topTrailing, startRadius: 10, endRadius: 220)
                }

                if !activities.compact {
                    Spotlight(point: pointer)
                }

                if contrast == .increased {
                    if activities.compact {
                        Capsule().fill(.black.opacity(0.75)).padding(.horizontal, 4).padding(.vertical, 3)
                    } else {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(.black.opacity(0.82))
                            .padding(.top, notchHeight + 4)
                            .padding(.horizontal, 11)
                            .padding(.bottom, 7)
                    }
                }

                // Specular rim: brighter at the bottom, where light catches the glass edge.
                outline.stroke(
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0.15),
                        .init(color: .white.opacity(0.07), location: 0.6),
                        .init(color: .white.opacity(0.28), location: 1)
                    ], startPoint: .top, endPoint: .bottom), lineWidth: 0.8
                )
            }

            if hasNotch {
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black.opacity(0.89), location: 0.55),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
                .frame(height: notchHeight + 10)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: artworkTint)
        .animation(.easeInOut(duration: 0.3), value: prefs.theme)
    }
}

// MARK: - Tabs

private struct TabButton: View {
    let tab: IslandTab
    let selected: Bool
    let namespace: Namespace.ID
    let badge: Color?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: tab.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .symbolEffect(.bounce, value: selected)
                if selected {
                    Text(LocalizedStringKey(tab.rawValue))
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }
            .padding(.horizontal, selected ? 12 : 0)
            .frame(width: selected ? nil : 32, height: 24)
            .overlay(alignment: .topTrailing) {
                if let badge, !selected {
                    Circle().fill(badge).frame(width: 5, height: 5)
                        .shadow(color: badge, radius: 3)
                        .offset(x: -5, y: 4)
                        .transition(.scale)
                }
            }
            .background {
                if selected {
                    Capsule()
                        .fill(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.09)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay {
                            Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)],
                                                                  startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                        }
                        .shadow(color: .black.opacity(0.25), radius: 4, x: 0, y: 2)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                } else if hovering {
                    Capsule().fill(.white.opacity(0.07))
                }
            }
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .foregroundStyle(selected ? .white : hovering ? .white.opacity(0.9) : silver.opacity(0.85))
        .onHover { inside in withAnimation(Hilo.snappy) { hovering = inside } }
        .help(tab.rawValue)
        .accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Shared pieces

struct EmptyState<Actions: View>: View {
    let icon: String
    let tint: Color
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .symbolEffect(.pulse, options: .repeating.speed(0.5))
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.25), lineWidth: 0.75) }
            VStack(alignment: .leading, spacing: 8) {
                Text(LocalizedStringKey(message))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) { actions }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct VolumeMeter: View {
    let level: Double
    let accent: Color

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: level <= 0.001 ? "speaker.slash.fill" : "speaker.wave.\(level < 0.34 ? 1 : level < 0.67 ? 2 : 3).fill",
                  variableValue: level)
                .font(.system(size: 10, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 16)
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule().fill(accent).frame(width: max(5, bar.size.width * level))
                        .shadow(color: accent.opacity(0.6), radius: 4)
                }
            }
            .frame(height: 5)
            Text("\(Int(level * 100))")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText(value: level))
                .frame(width: 24, alignment: .trailing)
        }
        .foregroundStyle(silver)
        .animation(Hilo.snappy, value: level)
        .accessibilityElement()
        .accessibilityLabel("Volume \(Int(level * 100)) %")
    }
}

// MARK: - Karaoke lyrics

/// The current lyric line fills with colour as it is sung, with the next line waiting underneath.
struct KaraokeLines: View {
    let lines: [LyricLine]
    let track: Track
    let accent: Color
    let size: CGFloat
    var animated = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !track.playing)) { context in
            if let position = SyncedLyrics.karaoke(in: lines, at: track.elapsed(at: context.date)) {
                let current = text(position.index)
                let next = (position.index + 1 < lines.count) ? text(position.index + 1) : ""
                VStack(spacing: 8) {
                    ZStack {
                        Text(current).foregroundStyle(.white.opacity(0.32))
                        Text(current)
                            .foregroundStyle(LinearGradient(colors: [accent, .white], startPoint: .leading, endPoint: .trailing))
                            .mask(alignment: .leading) {
                                GeometryReader { box in
                                    Rectangle().frame(width: box.size.width * position.progress)
                                }
                            }
                            .shadow(color: accent.opacity(0.55), radius: 10)
                    }
                    .font(.rounded(size, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    if !next.isEmpty {
                        Text(next)
                            .font(.rounded(size * 0.68, .semibold))
                            .foregroundStyle(.white.opacity(0.38))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .id(position.index)
                .transition(.lift)
                .animation(animated ? Hilo.spring : nil, value: position.index)
            }
        }
    }

    private func text(_ index: Int) -> String {
        let value = lines[index].text.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? "♪" : value
    }
}

// MARK: - Full-screen music

struct StageView: View {
    @ObservedObject var music: Music
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let automatic: Bool
    let close: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let coverSize = min(520, min(geometry.size.height * (music.lyricLines.isEmpty ? 0.46 : 0.38), geometry.size.width * 0.5))
            let accent = Hilo.accent(music.artwork?.tint)
            ZStack(alignment: .topTrailing) {
                AmbientBackdrop(image: music.artwork?.backdrop ?? music.artwork?.image,
                                tint: music.artwork?.tint ?? (music.demo ? NSColor(srgbRed: 0.10, green: 0.62, blue: 0.74, alpha: 1) : nil))
                VStack(spacing: 0) {
                    TimelineView(.everyMinute) { context in
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: min(84, geometry.size.height * 0.085), weight: .thin, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.9))
                            .contentTransition(.numericText())
                    }
                    .padding(.top, geometry.size.height * 0.05)
                    Spacer(minLength: 16)
                    if let track = music.track {
                        Cover(image: music.artwork?.image, size: coverSize)
                            .reflection(opacity: 0.18, fraction: 0.22, spacing: 8)
                            .tilt3D(maxAngle: 9, cornerRadius: min(28, coverSize * 0.17))
                            .shadow(color: (music.artwork?.tint.map { Color(nsColor: $0) } ?? Color(red: 0.16, green: 0.78, blue: 0.86)).opacity(0.45),
                                    radius: 50, x: 0, y: 24)
                            .scaleEffect(track.playing ? 1 : 0.92)
                            .animation(reduceMotion ? nil : Hilo.spring, value: track.playing)
                            .id(music.artwork.map { ObjectIdentifier($0.image) })
                            .transition(.glass)
                        Spacer(minLength: 28)
                        VStack(spacing: 6) {
                            Text(track.title)
                                .font(.rounded(min(40, coverSize / 11), .bold))
                                .lineLimit(2)
                            Text(track.artist)
                                .font(.system(size: min(20, coverSize / 24), weight: .medium))
                                .foregroundStyle(silver)
                                .lineLimit(1)
                            if !music.lyricLines.isEmpty {
                                KaraokeLines(lines: music.lyricLines, track: track, accent: accent,
                                             size: min(34, max(22, coverSize / 11)), animated: !reduceMotion)
                                    .padding(.top, 8)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .legible(0.35)
                        .padding(.horizontal, 40)
                        VStack(spacing: 10) {
                            Progress(track: track, seek: automatic ? nil : music.seek, accent: accent)
                            if !automatic { Controls(music: music, track: track, size: 22) }
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .frame(maxWidth: min(coverSize, 460))
                        .background { transportSurface }
                        .padding(.top, 18)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 42)).foregroundStyle(silver)
                        Text(music.status).font(.title3).multilineTextAlignment(.center)
                    }
                    Spacer(minLength: 24)
                }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(reduceMotion ? nil : Hilo.spring, value: music.artwork.map { ObjectIdentifier($0.image) })
                if automatic {
                    Label("Bouge la souris pour revenir", systemImage: "cursorarrow.motionlines")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(silver)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 20)
                } else {
                    GlassIconButton(icon: "xmark", label: "Fermer le mode musique", size: 34, action: close)
                        .keyboardShortcut(.cancelAction)
                        .padding([.top, .trailing], 26)
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var transportSurface: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        if reduceTransparency {
            shape.fill(graphite)
        } else if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.clear, in: shape)
        } else {
            shape.fill(.white.opacity(0.09))
                .overlay { shape.strokeBorder(.white.opacity(0.15)) }
        }
    }
}

// MARK: - Lock backdrop (lock screen keeps a still, low-power background)

struct LockBackdropView: View {
    let artwork: Artwork?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { layout in
            ZStack {
                graphite
                if let image = artwork?.backdrop {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: layout.size.width, height: layout.size.height)
                        .clipped()
                        .saturation(0.71)
                        .opacity(0.56)
                        .id(artwork?.backdrop)
                        .transition(.opacity)
                }
                LinearGradient(colors: [.black.opacity(0.70), .black.opacity(0.34), .black.opacity(0.80)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.42), value: artwork?.backdrop)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Cover

struct Cover: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: min(28, size * 0.17), style: .continuous)
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.12, green: 0.66, blue: 0.76), Color(red: 0.05, green: 0.20, blue: 0.40)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: size * 0.32, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(outline)
        .overlay {
            outline.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.06), .black.opacity(0.25)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1
            )
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Transport

struct Controls: View {
    @ObservedObject var music: Music
    let track: Track
    let size: CGFloat
    var acceptsSpace = false
    @State private var skipped = 0
    @State private var rewound = 0

    var body: some View {
        HStack(spacing: size * 0.7) {
            Button {
                rewound += 1
                music.control(.previous)
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: size, weight: .semibold))
                    .symbolEffect(.bounce.down, value: rewound)
                    .frame(width: size + 16, height: size + 16)
            }
            .buttonStyle(PressableStyle())
            .foregroundStyle(silver)
            .help("Titre précédent")
            .accessibilityLabel("Titre précédent")

            let toggle = Button { music.control(.toggle) } label: {
                Image(systemName: track.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 1.05, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.black)
                    .frame(width: size * 2.35, height: size * 2.35)
                    .background(.white, in: Circle())
                    .shadow(color: .white.opacity(0.25), radius: 8)
            }
            .buttonStyle(PressableStyle(scale: 0.86))
            .help(track.playing ? "Pause" : "Lecture")
            .accessibilityLabel(track.playing ? "Pause" : "Lecture")
            if acceptsSpace {
                toggle.keyboardShortcut(.space, modifiers: [])
            } else {
                toggle
            }

            Button {
                skipped += 1
                music.control(.next)
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: size, weight: .semibold))
                    .symbolEffect(.bounce.down, value: skipped)
                    .frame(width: size + 16, height: size + 16)
            }
            .buttonStyle(PressableStyle())
            .foregroundStyle(silver)
            .help("Titre suivant")
            .accessibilityLabel("Titre suivant")
        }
    }
}

struct Progress: View {
    let track: Track
    var seek: ((Double) -> Void)? = nil
    var accent: Color = silver
    @State private var draggedPosition: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let elapsed = draggedPosition ?? track.elapsed(at: context.date)
            VStack(spacing: 2) {
                bar(elapsed: elapsed)
                HStack {
                    Text(Hilo.time(elapsed))
                    Spacer()
                    Text("-" + Hilo.time(max(0, track.duration - elapsed)))
                }
                .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(silver.opacity(0.85))
            }
        }
    }

    private func bar(elapsed: Double) -> some View {
        GeometryReader { bar in
            let fraction = track.duration > 0 ? min(1, max(0, elapsed / track.duration)) : 0
            let thick: CGFloat = hovering || draggedPosition != nil ? 7 : 4
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.17))
                Capsule()
                    .fill(LinearGradient(colors: [accent.opacity(0.85), accent], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(thick, bar.size.width * fraction))
                    .shadow(color: accent.opacity(0.55), radius: hovering ? 5 : 2)
            }
            .frame(height: thick)
            .frame(maxHeight: .infinity)
            .animation(.linear(duration: draggedPosition == nil ? 0.5 : 0), value: fraction)
            .animation(Hilo.snappy, value: thick)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    draggedPosition = position(at: gesture.location.x, width: bar.size.width)
                }
                .onEnded { gesture in
                    seek?(position(at: gesture.location.x, width: bar.size.width))
                    draggedPosition = nil
                }, including: seek == nil || track.duration <= 0 ? .none : .all)
        }
        .frame(height: 13)
        .onHover { inside in hovering = inside && seek != nil }
        .accessibilityElement()
        .accessibilityLabel("Position dans le morceau")
        .accessibilityValue(Hilo.time(elapsed))
        .accessibilityAdjustableAction { direction in
            guard let seek else { return }
            switch direction {
            case .increment: seek(min(track.duration, elapsed + 10))
            case .decrement: seek(max(0, elapsed - 10))
            @unknown default: break
            }
        }
    }

    private func position(at x: CGFloat, width: CGFloat) -> Double {
        min(1, max(0, x / max(1, width))) * track.duration
    }
}
