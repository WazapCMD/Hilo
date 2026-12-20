import AppKit
import SwiftUI

struct WelcomeView: View {
    let explore: () -> Void
    let finish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 13) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 60, height: 60)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bienvenue dans Hilo").font(.title2.weight(.semibold))
                    Text("Tes médias et activités, en haut de l’écran.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Label("Survole le haut de l’écran ou clique sur l’icône Hilo dans la barre des menus.",
                      systemImage: "menubar.rectangle")
                Label("Lance Spotify pour retrouver le morceau en cours dans Musique.",
                      systemImage: "music.note")
                Label("Pour YouTube, choisis Vidéos de Chrome ou Vidéos de Safari dans le menu Hilo.",
                      systemImage: "play.rectangle")
            }
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Link("Guide", destination: URL(string: "https://github.com/WazapCMD/Hilo#utilisation")!)
                Spacer()
                Button("Essayer la démo", action: explore)
                    .keyboardShortcut(.defaultAction)
                Button("Terminer", action: finish)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(23)
        .frame(width: 460)
    }
}
