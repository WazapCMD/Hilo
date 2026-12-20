import AppKit
import Combine
import CryptoKit

/// Checks GitHub Releases for a newer Hilo and installs it in one click.
final class Updater: NSObject, ObservableObject, URLSessionDownloadDelegate {
    struct Release: Equatable {
        let version: String
        let notes: String
        let dmg: URL
        let checksums: URL?
    }

    enum State: Equatable {
        case idle, checking, upToDate
        case available(Release)
        case downloading(Double)
        case installing
        case failed(String)
    }

    static let repository = "WazapCMD/Hilo"
    @Published private(set) var state: State = .idle {
        didSet {
            if case .downloading = state { return }
            NSLog("Hilo update: %@", String(describing: state))
        }
    }
    /// Briefly true after a new version is found, so the island can announce it.
    @Published private(set) var announcing = false

    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private var session: URLSession?
    private var pending: Release?
    private var lastCheck = Date.distantPast

    var available: Release? {
        if case .available(let release) = state { return release }
        return nil
    }

    var busy: Bool {
        switch state {
        case .downloading, .installing, .checking: true
        default: false
        }
    }

    // MARK: Check

    func checkIfDue(interval: TimeInterval = 6 * 3600) {
        guard Date().timeIntervalSince(lastCheck) > interval else { return }
        check(announce: true)
    }

    func check(announce: Bool = false) {
        guard !busy else { return }
        lastCheck = Date()
        state = .checking
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Hilo-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            let release = data.flatMap(Self.parse)
            DispatchQueue.main.async {
                guard let self else { return }
                guard let release else {
                    self.state = .failed("Impossible de vérifier les mises à jour. Vérifie ta connexion.")
                    return
                }
                if Self.isNewer(release.version, than: self.currentVersion) {
                    self.state = .available(release)
                    if announce { self.announce() }
                } else {
                    self.state = .upToDate
                }
            }
        }.resume()
    }

    private func announce() {
        announcing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.announcing = false }
    }

    static func parse(_ data: Data) -> Release? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = root["tag_name"] as? String,
              root["draft"] as? Bool != true, root["prerelease"] as? Bool != true,
              let assets = root["assets"] as? [[String: Any]] else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        func asset(_ name: String) -> URL? {
            assets.first { $0["name"] as? String == name }
                .flatMap { $0["browser_download_url"] as? String }
                .flatMap(URL.init(string:))
                .flatMap { $0.scheme == "https" && $0.host == "github.com" ? $0 : nil }
        }
        guard let dmg = asset("Hilo-\(version)-macOS.dmg") ?? asset("Hilo-macOS.dmg") else { return nil }
        let notes = (root["body"] as? String ?? "")
            .components(separatedBy: "\n")
            .filter { $0.hasPrefix("- ") }
            .prefix(4)
            .map { String($0.dropFirst(2)) }
            .joined(separator: "\n")
        return Release(version: version, notes: notes, dmg: dmg, checksums: asset("Hilo-\(version)-SHA256.txt"))
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Install

    func install() {
        guard let release = available else { return }
        pending = release
        state = .downloading(0)
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)
        self.session = session
        session.downloadTask(with: release.dmg).resume()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        state = .downloading(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let release = pending else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hilo-update-" + UUID().uuidString)
        let dmg = folder.appendingPathComponent("Hilo.dmg")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: dmg)
        } catch {
            fail("Le téléchargement n’a pas pu être enregistré.")
            return
        }
        state = .installing
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.verifyAndInstall(release: release, dmg: dmg, folder: folder)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error != nil { fail("Le téléchargement a échoué. Réessaie plus tard.") }
        session.finishTasksAndInvalidate()
    }

    private func verifyAndInstall(release: Release, dmg: URL, folder: URL) {
        // 1. Checksum published with the release.
        if let checksums = release.checksums {
            guard let list = try? String(contentsOf: checksums, encoding: .utf8),
                  let data = try? Data(contentsOf: dmg) else { return fail("Impossible de vérifier le fichier téléchargé.") }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let expected = list.split(separator: "\n").first { $0.hasSuffix("Hilo-\(release.version)-macOS.dmg") }
                .map { String($0.prefix(64)) }
            guard expected == digest else { return fail("Le fichier téléchargé ne correspond pas à la publication.") }
        }
        // 2. Mount and check the bundle.
        let mount = folder.appendingPathComponent("volume")
        guard Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path]) else {
            return fail("Impossible d’ouvrir l’image disque.")
        }
        let source = mount.appendingPathComponent("Hilo.app")
        let info = NSDictionary(contentsOf: source.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info?["CFBundleShortVersionString"] as? String == release.version,
              Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", source.path]) else {
            _ = Self.run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"])
            return fail("Cette mise à jour n’a pas passé les vérifications.")
        }
        // 3. When this copy is signed with a real certificate, the update must come from the same signer.
        if let requirement = Self.designatedRequirement(Bundle.main.bundlePath), requirement.contains("certificate"),
           !Self.run("/usr/bin/codesign", ["--verify", "-R=" + requirement, source.path]) {
            _ = Self.run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"])
            return fail("La signature de la mise à jour ne correspond pas.")
        }
        // 4. Replace the app once Hilo has quit, then relaunch it.
        let destination = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path) else {
            DispatchQueue.main.async { NSWorkspace.shared.open(dmg) }
            return fail("Hilo ne peut pas se remplacer ici. Glisse la nouvelle version dans Applications.")
        }
        let script = folder.appendingPathComponent("install.sh")
        let body = """
            #!/bin/sh
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            /usr/bin/ditto "$2" "$3.new" || exit 1
            /usr/bin/hdiutil detach "$4" -quiet
            rm -rf "$3.old"
            if mv "$3" "$3.old" && mv "$3.new" "$3"; then rm -rf "$3.old"; else mv "$3.old" "$3"; fi
            /usr/bin/xattr -dr com.apple.quarantine "$3" 2>/dev/null
            /usr/bin/open "$3"
            rm -rf "$5"
            """
        do {
            try body.write(to: script, atomically: true, encoding: .utf8)
        } catch {
            return fail("Impossible de préparer l’installation.")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier), source.path,
                             destination.path, mount.path, folder.path]
        guard (try? process.run()) != nil else { return fail("Impossible de lancer l’installation.") }
        UserDefaults.standard.set(currentVersion, forKey: "hiloUpdatedFrom")
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    private func fail(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.state = .failed(message)
            if let release = self.pending {
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                    if case .failed = self.state { self.state = .available(release) }
                }
            }
        }
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    private static func designatedRequirement(_ path: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-d", "-r-", path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        guard (try? process.run()) != nil else { return nil }
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        return output.components(separatedBy: "\n")
            .first { $0.hasPrefix("designated => ") }
            .map { String($0.dropFirst("designated => ".count)) }
    }

    /// Set once after a successful update, then cleared.
    static func consumeUpdateNote() -> String? {
        guard let previous = UserDefaults.standard.string(forKey: "hiloUpdatedFrom") else { return nil }
        UserDefaults.standard.removeObject(forKey: "hiloUpdatedFrom")
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return previous == current ? nil : current
    }
}
