import AppKit
import SwiftUI

private let graphite = Color(red: 0.075, green: 0.075, blue: 0.081)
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

struct IslandView: View {
    @ObservedObject var music: Music
    @ObservedObject var activities: Activities
    @ObservedObject var video: BrowserVideo
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabHighlight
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

    private let outline = UnevenRoundedRectangle(bottomLeadingRadius: 23, bottomTrailingRadius: 23)

    private var artworkTint: NSColor? {
        switch selected {
        case .music: music.artwork?.tint
        case .video: video.artwork?.tint
        default: nil
        }
    }

    var body: some View {
        Group {
            if activities.compact {
                CompactActivityView(activities: activities, videoTitle: video.current?.title)
            } else {
                VStack(spacing: 8) {
                    Color.clear.frame(height: notchHeight)
                    HStack(spacing: 3) {
                        ForEach(IslandTab.allCases.filter { $0 != .video || video.browser != nil }, id: \.self) { tab in
                            Button {
                                activities.selectedTab = tab
                            } label: {
                                Label(tab.rawValue, systemImage: tab.icon)
                                    .font(.system(size: 10, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background {
                                        if selected == tab {
                                            Capsule()
                                                .fill(LinearGradient(colors: [.white.opacity(0.19), .white.opacity(0.08)],
                                                                     startPoint: .top, endPoint: .bottom))
                                                .overlay {
                                                    Capsule().strokeBorder(
                                                        LinearGradient(colors: [.white.opacity(0.29), .white.opacity(0.08)],
                                                                       startPoint: .top, endPoint: .bottom)
                                                    )
                                                }
                                                .matchedGeometryEffect(id: "selection", in: tabHighlight)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(selected == tab ? .white : silver)
                            .accessibilityAddTraits(selected == tab ? .isSelected : [])
                        }
                    }
                    .padding(3)
                    .background(.black.opacity(0.22), in: Capsule())
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: selected)
                    if selected == .music {
                        if let track = music.track {
                            player(track)
                            if music.demo {
                                Button("Quitter la démo", action: quitDemo)
                                    .buttonStyle(.link)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(music.status).font(.callout).foregroundStyle(silver).lineLimit(3)
                                HStack {
                                    if music.permissionDenied {
                                        Button("Ouvrir Automatisation", action: openAutomation)
                                        Button("Réessayer", action: retrySpotify)
                                    } else {
                                        Button("Ouvrir Spotify", action: openSpotify)
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else if selected == .video {
                        videoContent
                    } else {
                        IslandActivityContent(activities: activities, tab: selected,
                                              openNotes: openNotes, readNote: readNote,
                                              openClock: openClock, authorizeClock: authorizeClock,
                                              controlStopwatch: controlStopwatch, openMessages: openMessages)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 15)
                .padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shadow(color: .black.opacity(reduceTransparency ? 0 : 0.45), radius: 1.6, x: 0, y: 0.6)
        .background { surface.accessibilityHidden(true).allowsHitTesting(false) }
        .clipShape(outline)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private var videoContent: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let current = video.current {
                HStack(spacing: 12) {
                    VideoThumbnail(image: video.artwork?.image)
                        .frame(width: 132, height: 74)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(current.title)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(2)
                        HStack(spacing: 8) {
                            Text(current.host ?? "Vidéo").font(.caption).foregroundStyle(silver).lineLimit(1)
                            Spacer(minLength: 0)
                            Button(current.playing ? "Pause" : "Lecture") { video.togglePlayback() }
                                .buttonStyle(.bordered)
                                .disabled(video.controlling)
                            iconButton("arrow.up.left.and.arrow.down.right", label: "Vidéo plein écran", action: showVideoStage)
                        }
                        if video.playbackError {
                            Text("La commande a échoué. Reviens à la vidéo dans le navigateur, puis réessaie.")
                                .font(.caption)
                                .foregroundStyle(silver)
                                .lineLimit(2)
                        }
                    }
                }
            } else if let browser = video.browser {
                Text(video.connection.message(browser: browser))
                    .font(.callout)
                    .foregroundStyle(silver)
                    .lineLimit(4)
                HStack {
                    if video.connection == .automationDenied {
                        Button("Ouvrir Automatisation", action: openAutomation)
                    } else {
                        Button("Ouvrir \(browser.name)", action: openBrowser)
                    }
                    if video.connection != .checking {
                        Button("Réessayer", action: video.retry)
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var surface: some View {
        ZStack(alignment: .top) {
            if reduceTransparency {
                graphite
            } else {
                if #unavailable(macOS 26.0) {
                    Backdrop()
                }
                LinearGradient(colors: [.black.opacity(0.18), .black.opacity(0.04), .black.opacity(0.10)],
                               startPoint: .top, endPoint: .bottom)

                if !activities.compact, let artworkTint {
                    RadialGradient(colors: [Color(nsColor: artworkTint).opacity(0.22), .clear],
                                   center: .bottomLeading, startRadius: 12, endRadius: 245)
                }

                if contrast != .increased {
                    EmptyView()
                } else if activities.compact {
                    Capsule()
                        .fill(.black.opacity(0.75))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 3)
                } else {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.black.opacity(0.82))
                        .padding(.top, notchHeight + 4)
                        .padding(.horizontal, 11)
                        .padding(.bottom, 7)
                }

                outline.strokeBorder(
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0.18),
                        .init(color: .white.opacity(0.08), location: 0.62),
                        .init(color: .white.opacity(0.22), location: 1)
                    ], startPoint: .top, endPoint: .bottom), lineWidth: 0.75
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
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: artworkTint)
    }

    private func player(_ track: Track) -> some View {
        HStack(spacing: 15) {
            Cover(image: music.artwork?.image, size: 86)
                .shadow(color: .black.opacity(0.56), radius: 8, x: 0, y: 5)
            VStack(alignment: .leading, spacing: 5) {
                Text(track.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Text(track.artist).font(.system(size: 12)).foregroundStyle(silver).lineLimit(1)
                Progress(track: track, seek: music.seek)
                HStack {
                    iconButton("arrow.up.right", label: "Ouvrir Spotify", action: openSpotify)
                    Spacer(minLength: 3)
                    Controls(music: music, track: track, size: 13)
                    Spacer(minLength: 3)
                    iconButton("arrow.up.left.and.arrow.down.right", label: "Mode musique plein écran", action: showStage)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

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

struct StageView: View {
    @ObservedObject var music: Music
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let automatic: Bool
    let close: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let coverSize = min(620, min(geometry.size.height * 0.55, geometry.size.width * 0.62))
            ZStack(alignment: .topTrailing) {
                LockBackdropView(artwork: music.artwork)
                VStack(spacing: 17) {
                    if let track = music.track {
                        Cover(image: music.artwork?.image, size: coverSize)
                            .shadow(color: .black.opacity(0.75), radius: 34, x: 0, y: 25)
                            .shadow(color: .white.opacity(0.14), radius: 30, x: 0, y: -7)
                            .padding(.bottom, 10)
                        VStack(spacing: 5) {
                            Text(track.title)
                                .font(.system(size: min(46, coverSize / 9), weight: .semibold))
                                .lineLimit(2)
                            Text(track.artist)
                                .font(.system(size: min(21, coverSize / 21), weight: .medium))
                                .foregroundStyle(silver).lineLimit(1)
                        }
                        .multilineTextAlignment(.center)
                        VStack(spacing: 8) {
                            Progress(track: track, seek: automatic ? nil : music.seek)
                            if !automatic { Controls(music: music, track: track, size: 23) }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .frame(maxWidth: min(coverSize, 440))
                        .background { transportSurface }
                    } else {
                        Image(systemName: "music.note").font(.system(size: 42)).foregroundStyle(silver)
                        Text(music.status).font(.title3).multilineTextAlignment(.center)
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if automatic {
                    Text("Bouge la souris pour revenir").font(.footnote).foregroundStyle(silver)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 20)
                } else {
                    iconButton("xmark", label: "Fermer le mode musique", action: close)
                        .keyboardShortcut(.cancelAction)
                        .padding([.top, .trailing], 26)
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var transportSurface: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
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

struct Cover: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: min(28, size * 0.17), style: .continuous)
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.26), graphite],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: size * 0.29, weight: .medium))
                        .foregroundStyle(silver)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(outline)
        .overlay {
            outline.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.06), .black.opacity(0.29)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1
            )
        }
        .accessibilityHidden(true)
    }
}

private func iconButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: icon)
            .font(.system(size: 11, weight: .semibold))
            .frame(width: 29, height: 29)
            .background(.white.opacity(0.09), in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.11)) }
    }
    .buttonStyle(.plain)
    .foregroundStyle(silver)
    .help(label)
    .accessibilityLabel(label)
}

struct Controls: View {
    @ObservedObject var music: Music
    let track: Track
    let size: CGFloat
    var acceptsSpace = false

    var body: some View {
        HStack(spacing: size * 0.55) {
            control(.previous, "backward.end.fill", "Titre précédent")
            let toggle = control(.toggle, track.playing ? "pause.fill" : "play.fill",
                                 track.playing ? "Pause" : "Lecture")
            if acceptsSpace {
                toggle.keyboardShortcut(.space, modifiers: [])
            } else {
                toggle
            }
            control(.next, "forward.end.fill", "Titre suivant")
        }
    }

    private func control(_ command: Playback, _ icon: String, _ label: String) -> some View {
        Button { music.control(command) } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .frame(width: size + 17, height: size + 17)
                .foregroundStyle(command == .toggle ? .white : silver)
                .background {
                    if command == .toggle {
                        Circle().fill(LinearGradient(colors: [.white.opacity(0.25), .white.opacity(0.08)],
                                                     startPoint: .top, endPoint: .bottom))
                            .overlay { Circle().strokeBorder(.white.opacity(0.17)) }
                    }
                }
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct Progress: View {
    let track: Track
    var seek: ((Double) -> Void)? = nil
    @State private var draggedPosition: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = draggedPosition ?? track.elapsed(at: context.date)
            VStack(spacing: 3) {
                if let seek, track.duration > 0 {
                    scrubber(elapsed: elapsed, seek: seek)
                } else {
                    ProgressView(value: elapsed, total: max(1, track.duration))
                        .tint(silver)
                        .accessibilityLabel("Progression")
                }
                HStack {
                    Text(time(elapsed))
                    Spacer()
                    Text(time(track.duration))
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(silver)
            }
        }
    }

    private func scrubber(elapsed: Double, seek: @escaping (Double) -> Void) -> some View {
        GeometryReader { bar in
            let fraction = min(1, max(0, elapsed / track.duration))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.19))
                Capsule().fill(silver).frame(width: bar.size.width * fraction)
            }
            .frame(height: 5)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    draggedPosition = position(at: gesture.location.x, width: bar.size.width)
                }
                .onEnded { gesture in
                    seek(position(at: gesture.location.x, width: bar.size.width))
                    draggedPosition = nil
                })
        }
        .frame(height: 17)
        .accessibilityLabel("Position dans le morceau")
        .accessibilityValue(time(elapsed))
        .accessibilityAdjustableAction { direction in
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

    private func time(_ seconds: Double) -> String {
        let whole = Int(max(0, seconds))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}
