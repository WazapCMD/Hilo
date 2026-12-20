import AppKit
import SwiftUI

struct WelcomeView: View {
    let explore: () -> Void
    let finish: () -> Void
    @State private var appeared = false
    /// Offered on by default: a notch companion is most useful when it is always there.
    @State private var launchAtLogin = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let features: [(icon: String, color: Color, title: String, text: String)] = [
        ("music.note", .pink, "Musique vivante", "Spotify et Musique : pochette en 3D, paroles en karaoké, volume."),
        ("play.rectangle.fill", .red, "Vidéos", "YouTube et toute vidéo de Chrome ou Safari, avec lecture et pause."),
        ("hand.draw.fill", .cyan, "Gestes", "Défile pour le volume, balaie pour changer de titre ou d’onglet."),
        ("bolt.fill", .green, "Au quotidien", "Agenda, météo, AirPods, minuteurs, étagère et presse-papiers.")
    ]

    var body: some View {
        ZStack {
            WelcomeBackdrop()
            VStack(spacing: 0) {
                IslandDemo()
                    .padding(.top, 30)
                    .padding(.bottom, 18)
                    .opacity(appeared ? 1 : 0)
                    .scaleEffect(appeared ? 1 : 0.85, anchor: .top)

                VStack(spacing: 6) {
                    Text("Bienvenue dans Hilo")
                        .font(.rounded(30, .bold))
                    Text("Ton encoche devient vivante.")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(silver)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 10)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(Array(features.enumerated()), id: \.offset) { index, feature in
                        FeatureCard(icon: feature.icon, color: feature.color, title: feature.title, text: feature.text)
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 16)
                            .animation(reduceMotion ? nil : Hilo.spring.delay(0.15 + Double(index) * 0.06), value: appeared)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 24)

                Text("Survole le haut de l’écran ou clique sur l’icône Hilo dans la barre des menus.")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(silver.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.top, 18)
                    .padding(.horizontal, 30)

                Toggle("Ouvrir Hilo à l’ouverture de session", isOn: $launchAtLogin)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.top, 12)

                HStack(spacing: 10) {
                    Link(destination: URL(string: "https://github.com/WazapCMD/Hilo#utilisation")!) {
                        Label("Guide", systemImage: "book.closed")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(silver)
                    Spacer()
                    Button("Commencer") { applyLogin(); finish() }
                        .buttonStyle(GlassPillStyle())
                        .keyboardShortcut(.cancelAction)
                    Button { applyLogin(); explore() } label: {
                        Label("Essayer la démo", systemImage: "play.fill")
                    }
                    .buttonStyle(GlassPillStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 26)
                .padding(.top, 20)
                .padding(.bottom, 24)
            }
        }
        .frame(width: 560)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(reduceMotion ? nil : Hilo.spring.delay(0.1)) { appeared = true }
        }
    }

    private func applyLogin() {
        if launchAtLogin != LoginItem.enabled { LoginItem.set(launchAtLogin) }
    }
}

private struct FeatureCard: View {
    let icon: String
    let color: Color
    let title: String
    let text: String
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .symbolEffect(.bounce, value: hovering)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title)).font(.system(size: 13, weight: .semibold))
                Text(LocalizedStringKey(text))
                    .font(.system(size: 11.5))
                    .foregroundStyle(silver)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        .background(.white.opacity(hovering ? 0.09 : 0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
        }
        .scaleEffect(hovering ? 1.02 : 1)
        .onHover { inside in withAnimation(Hilo.snappy) { hovering = inside } }
    }
}

/// A miniature island that loops through its states: compact, music, charge.
private struct IslandDemo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Stage: CaseIterable { case compact, music, charge }

    var body: some View {
        if reduceMotion {
            island(.music)
        } else {
            PhaseAnimator(Stage.allCases) { stage in
                island(stage)
            } animation: { stage in
                switch stage {
                case .compact: .spring(response: 0.5, dampingFraction: 0.75).delay(1.4)
                case .music: .spring(response: 0.55, dampingFraction: 0.72).delay(0.9)
                case .charge: .spring(response: 0.5, dampingFraction: 0.75).delay(2.4)
                }
            }
        }
    }

    private func island(_ stage: Stage) -> some View {
        let size: CGSize = switch stage {
        case .compact: CGSize(width: 190, height: 34)
        case .music: CGSize(width: 340, height: 96)
        case .charge: CGSize(width: 230, height: 34)
        }
        return ZStack {
            RoundedRectangle(cornerRadius: stage == .music ? 30 : 17, style: .continuous)
                .fill(.black)
                .overlay {
                    RoundedRectangle(cornerRadius: stage == .music ? 30 : 17, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.05), .white.opacity(0.22)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                }
                .shadow(color: stage == .music ? .purple.opacity(0.45) : .black.opacity(0.4), radius: 24, x: 0, y: 12)
            Group {
                switch stage {
                case .compact:
                    HStack {
                        Cover(image: nil, size: 20).clipShape(RoundedRectangle(cornerRadius: 5))
                        Spacer()
                        AudioBars(playing: true, color: Color(red: 0.8, green: 0.62, blue: 1), height: 12)
                    }
                    .padding(.horizontal, 12)
                case .music:
                    HStack(spacing: 12) {
                        Cover(image: nil, size: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Minuit sur la corniche").font(.rounded(13, .semibold)).lineLimit(1)
                                Spacer(minLength: 4)
                                AudioBars(playing: true, color: Color(red: 0.8, green: 0.62, blue: 1), height: 11)
                            }
                            Text("Marseille après minuit").font(.system(size: 11)).foregroundStyle(silver)
                            Capsule().fill(.white.opacity(0.18)).frame(height: 4)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Color(red: 0.8, green: 0.62, blue: 1)).frame(width: 90, height: 4)
                                }
                                .padding(.top, 6)
                        }
                    }
                    .padding(.horizontal, 16)
                case .charge:
                    HStack {
                        Image(systemName: "bolt.fill").foregroundStyle(Hilo.charge)
                        Spacer()
                        BatteryGlyph(level: 76, charging: true)
                    }
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 13)
                }
            }
            .transition(.glass)
        }
        .frame(width: size.width, height: size.height)
        .frame(height: 96)
    }
}

private struct WelcomeBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { area in
                ZStack {
                    Color(red: 0.035, green: 0.035, blue: 0.05)
                    glow(.purple, area, x: 0.2 + 0.08 * sin(t / 3), y: 0.15 + 0.05 * cos(t / 4), size: 0.9)
                    glow(.blue, area, x: 0.85 + 0.06 * cos(t / 3.5), y: 0.25 + 0.06 * sin(t / 5), size: 0.8)
                    glow(.pink, area, x: 0.5 + 0.1 * sin(t / 6), y: 0.95, size: 0.7)
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, _ area: GeometryProxy, x: Double, y: Double, size: Double) -> some View {
        Circle()
            .fill(color.opacity(0.32))
            .frame(width: area.size.width * size, height: area.size.width * size)
            .blur(radius: 80)
            .position(x: area.size.width * x, y: area.size.height * y)
    }
}
