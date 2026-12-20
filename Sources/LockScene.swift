import AppKit
import SwiftUI

struct LockScene: View {
    @ObservedObject var music: Music
    var close: (() -> Void)? = nil

    static func transportSize(for size: CGSize) -> CGSize {
        CGSize(width: min(size.width * 0.48, 340), height: min(size.height * 0.15, 126))
    }

    static let transportY: CGFloat = 0.755
    static let signInY: CGFloat = 0.92

    static func signInSize(for size: CGSize) -> CGSize {
        CGSize(width: min(size.width * 0.8, 226), height: min(size.height * 0.075, 49))
    }

    var body: some View {
        GeometryReader { scene in
            let size = scene.size
            let cover = min(size.width * 0.30, size.height * 0.43, 510)
            let gap = min(size.width * 0.052, 79)
            let detailWidth = min(size.width * 0.31, 470)
            let transport = Self.transportSize(for: size)
            let signIn = Self.signInSize(for: size)
            ZStack(alignment: .topTrailing) {
                LockBackdropView(artwork: music.artwork)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(spacing: 3) {
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.system(size: min(17, size.width * 0.018), weight: .medium, design: .rounded))
                            .tracking(0.65)
                            .foregroundStyle(.white.opacity(0.79))
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: min(53, size.height * 0.058), weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.82)],
                                                           startPoint: .top, endPoint: .bottom))
                    }
                    .shadow(color: .black.opacity(0.23), radius: 5, y: 3)
                }
                .position(x: size.width / 2, y: size.height * 0.122)

                if let track = music.track {
                    HStack(spacing: gap) {
                        raisedArtwork(size: cover)
                        Group {
                            if !music.lyricLines.isEmpty {
                                LyricColumn(lines: music.lyricLines, track: track)
                            } else {
                                VStack(alignment: .leading, spacing: 9) {
                                    Text(track.title)
                                        .font(.system(size: min(38, detailWidth * 0.093), weight: .semibold))
                                        .lineLimit(3)
                                    Text(track.artist).font(.title3).foregroundStyle(silver).lineLimit(1)
                                    if !track.album.isEmpty, track.album != track.title {
                                        Text(track.album).font(.callout).foregroundStyle(silver).lineLimit(2)
                                    }
                                }
                            }
                        }
                        .frame(width: detailWidth, height: cover, alignment: .leading)
                    }
                    .position(x: size.width / 2, y: size.height * 0.435)
                }

                if let close {
                    LockTransportView(music: music, acceptsSpace: true)
                        .frame(width: transport.width, height: transport.height)
                        .position(x: size.width / 2, y: size.height * Self.transportY)
                    LockSignInLink(reveal: close)
                        .frame(width: signIn.width, height: signIn.height)
                        .position(x: size.width / 2, y: size.height * Self.signInY)
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fermer l’aperçu")
                    .keyboardShortcut(.cancelAction)
                    .padding(.top, 53)
                    .padding(.trailing, 22)
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private func raisedArtwork(size: CGFloat) -> some View {
        let edge = RoundedRectangle(cornerRadius: min(28, size * 0.17), style: .continuous)
        return Cover(image: music.artwork?.image, size: size)
            .background {
                edge.fill(Color(white: 0.045))
                    .overlay { edge.strokeBorder(.white.opacity(0.11)) }
                    .offset(y: 3)
            }
            .overlay {
                edge.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .clear, .black.opacity(0.30)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.44), radius: 9, y: 7)
            .shadow(color: .black.opacity(0.54), radius: 29, y: 18)
            .accessibilityHidden(true)
    }

}

struct LyricColumn: View {
    let lines: [LyricLine]
    let track: Track

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.3)) { context in
            let current = lines.lastIndex { $0.time <= track.elapsed(at: context.date) } ?? 0
            let first = max(0, current - 1)
            let last = min(lines.count, current + 3)
            VStack(alignment: .leading, spacing: 17) {
                ForEach(first..<last, id: \.self) { index in
                    let line = lines[index]
                    if !line.text.isEmpty {
                        Text(line.text)
                            .font(.system(size: index == current ? 24 : 18,
                                          weight: index == current ? .semibold : .medium))
                            .foregroundStyle(.white.opacity(index == current ? 1 : 0.47))
                            .lineLimit(3)
                    }
                }
            }
        }
    }
}

struct LockSignInLink: View {
    let reveal: () -> Void

    var body: some View {
        Button(action: reveal) {
            HStack(spacing: 8) {
                Image(systemName: "touchid")
                    .font(.system(size: 15, weight: .medium))
                (
                    Text("Touch ID").fontWeight(.semibold)
                    + Text(" ou mot de passe").foregroundColor(.white.opacity(0.72))
                )
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .tracking(0.22)
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .foregroundStyle(.white.opacity(0.94))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0.055)],
                                       startPoint: .top, endPoint: .bottom), in: Capsule())
            .overlay {
                Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.21), .white.opacity(0.08)],
                                                      startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Afficher la connexion macOS")
        .help("Affiche l’écran de connexion du Mac")
        .preferredColorScheme(.dark)
    }
}

struct LockTransportView: View {
    @ObservedObject var music: Music
    var acceptsSpace = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let track = music.track {
                Text(track.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(track.artist).font(.system(size: 10, weight: .medium)).foregroundStyle(silver).lineLimit(1)
                Progress(track: track, seek: music.seek)
                Controls(music: music, track: track, size: 15, acceptsSpace: acceptsSpace)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
            shape.fill(.black.opacity(0.82))
                .overlay {
                    LinearGradient(colors: [.white.opacity(0.11), .clear],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .clipShape(shape)
                }
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.23), .white.opacity(0.06)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .shadow(color: .black.opacity(0.28), radius: 11, y: 7)
                .allowsHitTesting(false)
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }
}
