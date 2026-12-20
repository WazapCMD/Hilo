// Monte la vidéo de présentation de Hilo à partir du film du mode vitrine.
// Usage : swiftc -O Scripts/promo.swift -o /tmp/promo && /tmp/promo <dossier-images> <icone.png> <sortie.mp4>
// <dossier-images> contient mock/%04d.jpg (encoche, 30 i/s) et kara/%04d.jpg (plein écran, 30 i/s).
import AppKit
import SwiftUI

let W: CGFloat = 1920, H: CGFloat = 1080, FPS = 30.0
let nuit = Color(red: 0.043, green: 0.122, blue: 0.212)
let doux = Color(red: 0.36, green: 0.43, blue: 0.51)
let lagon = Color(red: 0.07, green: 0.64, blue: 0.71)

// Courbes
func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
func prog(_ t: Double, _ a: Double, _ d: Double) -> Double { clamp((t - a) / d) }
func outCubic(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
func inOutCubic(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
func outBack(_ x: Double) -> Double { let c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2) }
func spring(_ x: Double) -> Double { x >= 1 ? 1 : 1 - exp(-6 * x) * cos(9 * x) }
func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }

// Scènes (secondes de la vidéo)
struct Feature { let n: String; let label: String; let title: String; let sub: String; let start: Double; let end: Double }
let features = [
    Feature(n: "01", label: "Musique", title: "Ta musique,\nsous l’encoche.", sub: "Pochette, paroles et commandes,\nau bout du pointeur.", start: 3.0, end: 11.3),
    Feature(n: "02", label: "Minuteurs", title: "Un minuteur\nen un clic.", sub: "1, 5, 10 ou 25 minutes, visibles\nmême encoche fermée.", start: 11.3, end: 15.8),
    Feature(n: "03", label: "Étagère", title: "Tes fichiers,\ntoujours à portée.", sub: "Glisse, reprends plus tard\nou envoie par AirDrop.", start: 15.8, end: 20.3),
    Feature(n: "04", label: "Presse-papiers", title: "Tes dix derniers\ncopiés-collés.", sub: "Un clic pour recopier.\nLes mots de passe sont ignorés.", start: 20.3, end: 24.6),
]
let mockStart = 3.0          // instant vidéo où démarre le film de l'encoche
let karaStart = 24.6, outroStart = 34.6, total = 40.0

final class Frames {
    let dir: URL; var cache: [Int: NSImage] = [:]; let count: Int
    init(_ dir: URL) { self.dir = dir; count = (try? FileManager.default.contentsOfDirectory(atPath: dir.path).count) ?? 0 }
    func at(_ seconds: Double) -> NSImage {
        let i = max(1, min(count, Int((seconds * FPS).rounded()) + 1))
        if let img = cache[i] { return img }
        cache = cache.filter { abs($0.key - i) < 3 }
        let img = NSImage(contentsOf: dir.appendingPathComponent(String(format: "%04d.jpg", i)))!
        cache[i] = img
        return img
    }
}

struct Lines: View {
    let text: String; let size: CGFloat; let weight: Font.Weight; let color: Color
    let t: Double; let start: Double; let end: Double; let delay: Double
    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.08) {
            ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { i, line in
                let pIn = outCubic(prog(t, start + delay + Double(i) * 0.09, 0.7))
                let pOut = inOutCubic(prog(t, end - 0.45 + Double(i) * 0.04, 0.4))
                Text(String(line))
                    .font(.system(size: size, weight: weight, design: .rounded))
                    .tracking(-size * 0.025)
                    .foregroundStyle(color)
                    .offset(y: (1 - pIn) * size * 0.9 - pOut * size * 0.7)
                    .opacity(pIn * (1 - pOut))
            }
        }
    }
}

struct MacMock: View {
    let screen: NSImage
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Color(white: 0.07))
                Image(nsImage: screen).resizable().interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 1012, height: 569).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .frame(width: 1040, height: 597)
            ZStack(alignment: .top) {
                UnevenRoundedRectangle(bottomLeadingRadius: 18, bottomTrailingRadius: 18)
                    .fill(Color(white: 0.84)).frame(width: 1180, height: 22)
                UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8)
                    .fill(Color(white: 0.72)).frame(width: 170, height: 8)
            }
        }
        .shadow(color: nuit.opacity(0.18), radius: 40, y: 30)
    }
}

struct Frame: View {
    let t: Double; let mock: Frames; let kara: Frames; let icon: NSImage

    var body: some View {
        ZStack {
            Color.white
            intro
            features_
            karaoke
            outro
        }
        .frame(width: W, height: H)
    }

    // Intro : l'icône rebondit, le nom et la promesse arrivent.
    var intro: some View {
        let pop = spring(prog(t, 0.15, 1.1))
        let out = inOutCubic(prog(t, 2.55, 0.6))
        return VStack(spacing: 26) {
            Image(nsImage: icon).resizable().frame(width: 220, height: 220)
                .scaleEffect(0.3 + 0.7 * pop).rotationEffect(.degrees((1 - pop) * -14))
                .opacity(prog(t, 0.15, 0.25))
            Lines(text: "Hilo", size: 120, weight: .heavy, color: nuit, t: t, start: 0.55, end: 99, delay: 0)
            HStack(spacing: 14) {
                Lines(text: "Ton encoche,", size: 52, weight: .bold, color: doux, t: t, start: 0.85, end: 99, delay: 0)
                Lines(text: "vivante.", size: 52, weight: .bold, color: lagon, t: t, start: 1.0, end: 99, delay: 0)
            }
        }
        .scaleEffect(1 - 0.08 * out).offset(y: -120 * out).opacity(1 - out)
    }

    var features_: some View {
        let enter = outCubic(prog(t, 2.7, 0.9))
        let leave = inOutCubic(prog(t, karaStart - 0.2, 0.6))
        let zoom = mix(1.0, 1.06, inOutCubic(prog(t, mockStart, karaStart - mockStart)))
        let active = features.lastIndex { t >= $0.start - 0.2 } ?? 0
        return ZStack(alignment: .topLeading) {
            // Texte de chaque fonction
            ForEach(Array(features.enumerated()), id: \.offset) { i, f in
                if t > f.start - 0.3 && t < f.end + 0.1 {
                    let last = i == features.count - 1
                    VStack(alignment: .leading, spacing: 0) {
                        Lines(text: "\(f.n) · \(f.label)", size: 30, weight: .bold, color: lagon, t: t, start: f.start, end: last ? f.end + 0.4 : f.end, delay: 0)
                        Spacer().frame(height: 26)
                        Lines(text: f.title, size: 78, weight: .heavy, color: nuit, t: t, start: f.start, end: last ? f.end + 0.4 : f.end, delay: 0.08)
                        Spacer().frame(height: 30)
                        Lines(text: f.sub, size: 32, weight: .medium, color: doux, t: t, start: f.start, end: last ? f.end + 0.4 : f.end, delay: 0.22)
                    }
                    .frame(width: 720, alignment: .leading)
                    .offset(x: 130, y: 330)
                }
            }
            // Points de progression
            HStack(spacing: 12) {
                ForEach(0..<features.count, id: \.self) { i in
                    Capsule().fill(i == active ? lagon : nuit.opacity(0.14))
                        .frame(width: i == active ? 44 : 12, height: 12)
                }
            }
            .offset(x: 130, y: 860)
            .opacity(prog(t, 3.2, 0.5) * (1 - leave))
            // Mac
            MacMock(screen: mock.at(max(0, t - mockStart)))
                .scaleEffect(0.86 * zoom, anchor: .top)
                .offset(x: 760 + (1 - enter) * 260, y: 215)
                .opacity(enter)
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .scaleEffect(1 + leave * 0.6, anchor: UnitPoint(x: 0.69, y: 0.2))
        .opacity(1 - leave)
    }

    // Plein écran : le film arrive en zoom, légende en surimpression.
    var karaoke: some View {
        let inP = inOutCubic(prog(t, karaStart, 0.7))
        let outP = inOutCubic(prog(t, outroStart - 0.5, 0.6))
        let local = t - karaStart
        return ZStack(alignment: .leading) {
            Image(nsImage: kara.at(max(0, local))).resizable().frame(width: W, height: H)
                .scaleEffect(mix(1.18, 1.0, inP) + 0.05 * prog(t, karaStart, outroStart - karaStart))
            LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.45, y: 0.5))
                .opacity(prog(t, karaStart + 1.0, 0.8))
            VStack(alignment: .leading, spacing: 10) {
                Lines(text: "05 · Plein écran", size: 30, weight: .bold, color: Color(red: 0.45, green: 0.86, blue: 0.9), t: t, start: karaStart + 1.1, end: outroStart - 0.3, delay: 0)
                Lines(text: "Les paroles,\nen karaoké.", size: 72, weight: .heavy, color: .white, t: t, start: karaStart + 1.1, end: outroStart - 0.3, delay: 0.08)
            }
            .padding(.leading, 130)
        }
        .frame(width: W, height: H).clipped()
        .opacity(t < karaStart ? 0 : inP * (1 - outP))
    }

    var outro: some View {
        let pop = spring(prog(t, outroStart + 0.1, 1.1))
        let pill = outBack(prog(t, outroStart + 0.9, 0.6))
        return VStack(spacing: 24) {
            Image(nsImage: icon).resizable().frame(width: 180, height: 180)
                .scaleEffect(0.4 + 0.6 * pop).opacity(prog(t, outroStart + 0.1, 0.25))
            Lines(text: "Hilo", size: 110, weight: .heavy, color: nuit, t: t, start: outroStart + 0.35, end: 99, delay: 0)
            Lines(text: "Gratuit pour Mac · macOS 14 et plus", size: 38, weight: .semibold, color: doux, t: t, start: outroStart + 0.55, end: 99, delay: 0)
            Text("wazapcmd.github.io/Hilo")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 34).padding(.vertical, 18)
                .background(Capsule().fill(lagon))
                .scaleEffect(0.6 + 0.4 * pill).opacity(prog(t, outroStart + 0.9, 0.2))
                .padding(.top, 14)
        }
        .opacity(t < outroStart ? 0 : 1)
    }
}

@main
struct Promo {
    @MainActor static func main() throws {
        let args = CommandLine.arguments
        let base = URL(fileURLWithPath: args[1])
        let icon = NSImage(contentsOfFile: args[2])!
        let out = args[3]
        let mock = Frames(base.appendingPathComponent("mock")), kara = Frames(base.appendingPathComponent("kara"))

        let ff = Process()
        ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ff.arguments = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "\(Int(W))x\(Int(H))", "-r", "30", "-i", "-",
                        "-c:v", "libx264", "-preset", "slow", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out]
        let pipe = Pipe(); ff.standardInput = pipe
        try ff.run()

        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let frames = Int(total * FPS)
        for i in 0..<frames {
            let t = Double(i) / FPS
            let renderer = ImageRenderer(content: Frame(t: t, mock: mock, kara: kara, icon: icon))
            renderer.scale = 1
            guard let cg = renderer.cgImage else { fatalError("rendu impossible à \(t)") }
            let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: Int(W) * 4,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
            pipe.fileHandleForWriting.write(Data(bytes: ctx.data!, count: Int(W * H * 4)))
            if i % 150 == 0 { FileHandle.standardError.write("\(i)/\(frames)\n".data(using: .utf8)!) }
        }
        try pipe.fileHandleForWriting.close()
        ff.waitUntilExit()
    }
}
