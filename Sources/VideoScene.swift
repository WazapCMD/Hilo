import AppKit
import SwiftUI

struct VideoThumbnail: View {
    let image: NSImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        GeometryReader { area in
            ZStack {
                shape.fill(.white.opacity(0.08))
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: area.size.width, height: area.size.height)
                } else {
                    Image(systemName: "play.rectangle")
                        .font(.system(size: min(60, area.size.height * 0.4), weight: .light))
                        .foregroundStyle(silver)
                }
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.18)) }
        .accessibilityHidden(true)
    }
}

struct VideoTransport: View {
    @ObservedObject var video: BrowserVideo
    let url: String

    var body: some View {
        if let current = video.current, current.url == url {
            Button {
                video.togglePlayback(pinnedTo: url)
            } label: {
                Label(current.playing ? "Pause" : "Lecture", systemImage: current.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(.black.opacity(0.64), in: Capsule())
                    .overlay { Capsule().strokeBorder(.white.opacity(0.2)) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(video.controlling)
        }
    }
}

struct VideoScene: View {
    @ObservedObject var video: BrowserVideo
    let url: String
    let automatic: Bool
    var previewLock = false
    var close: (() -> Void)? = nil

    var body: some View {
        GeometryReader { area in
            let size = area.size
            let width = min(size.width * 0.68, size.height * 0.72, 850)
            let current = video.current.flatMap { $0.url == url ? $0 : nil }
            ZStack(alignment: .topTrailing) {
                LockBackdropView(artwork: current == nil ? nil : video.artwork)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(spacing: 3) {
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.callout.weight(.medium))
                            .foregroundStyle(silver)
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: min(53, size.height * 0.058), weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                }
                .position(x: size.width / 2, y: size.height * 0.122)

                if let current {
                    VStack(spacing: 12) {
                        VideoThumbnail(image: video.artwork?.image)
                            .frame(width: width, height: width * 9 / 16)
                            .shadow(color: .black.opacity(0.52), radius: 25, y: 12)
                        Text(current.title)
                            .font(.system(size: min(30, size.width * 0.023), weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        Text(current.host ?? "Vidéo").font(.callout).foregroundStyle(silver)
                    }
                    .frame(width: width)
                    .position(x: size.width / 2, y: size.height * 0.445)
                }

                if let close {
                    if previewLock {
                        let footer = LockScene.signInSize(for: size)
                        LockSignInLink(reveal: close)
                            .frame(width: footer.width, height: footer.height)
                            .position(x: size.width / 2, y: size.height * LockScene.signInY)
                    }
                    if automatic {
                        Text("Bouge la souris pour revenir")
                            .font(.footnote)
                            .foregroundStyle(silver)
                            .position(x: size.width / 2, y: size.height * 0.93)
                    } else {
                        VideoTransport(video: video, url: url)
                            .position(x: size.width / 2, y: size.height * LockScene.transportY)
                        Button(action: close) {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(.black.opacity(0.44), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Fermer le plein écran")
                        .keyboardShortcut(.cancelAction)
                        .padding(.top, 53)
                        .padding(.trailing, 22)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }
}
