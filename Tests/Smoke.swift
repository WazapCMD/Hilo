import AppKit
import SQLite3

@main
struct Smoke {
    static func main() {
        let lyrics = SyncedLyrics.parse("[offset:250]\n[00:02.30][00:14.00] Premier vers\n[00:18.00]\n[ar:Exemple]")
        precondition(lyrics.count == 3)
        precondition(abs(lyrics[0].time - 2.55) < 0.0001)
        precondition(lyrics[1].time == 14.25 && lyrics[1].text == "Premier vers")
        precondition(lyrics[2].time == 18.25 && lyrics[2].text.isEmpty)
        precondition(SyncedLyrics.normalize("Θ. Macarena") == SyncedLyrics.normalize("Macarena"))

        let internalScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let internalPanel = IslandLayout(screen: internalScreen, visible: internalScreen.insetBy(dx: 0, dy: 38),
                                         notch: 38, housingWidth: 212)
        precondition(internalPanel.hasNotch && internalPanel.band == 38)
        precondition(internalPanel.expanded(depth: 179).maxY == internalScreen.maxY)
        precondition(internalPanel.compact.midX == internalScreen.midX)
        precondition(internalPanel.trigger.contains(CGPoint(x: internalScreen.midX, y: 981)))
        precondition(internalPanel.compact(extra: 84).width == internalPanel.compact.width + 84)
        precondition(internalPanel.compact(extra: 84).midX == internalScreen.midX)
        precondition(internalPanel.compact(extra: 0) == internalPanel.compact)
        // Menus far from the notch: symmetric. Menus reaching it (Chrome): slid right, nothing covered.
        let notchLeft = internalScreen.midX - 106
        precondition(!internalPanel.compact(extra: 56, menusEnd: notchLeft - 200).shifted)
        let slid = internalPanel.compact(extra: 56, menusEnd: notchLeft - 35)
        precondition(slid.shifted && slid.frame.minX >= notchLeft - 35 + 6 && slid.frame.width == internalPanel.compact(extra: 56).width)
        precondition(!internalPanel.compact(extra: 56, menusEnd: nil).shifted)

        let externalScreen = CGRect(x: -1920, y: 240, width: 1920, height: 1080)
        let externalVisible = CGRect(x: -1920, y: 240, width: 1920, height: 1055)
        let externalPanel = IslandLayout(screen: externalScreen, visible: externalVisible, notch: 0, housingWidth: 0)
        precondition(!externalPanel.hasNotch && externalPanel.band == 29)
        precondition(externalPanel.compact.midX == externalScreen.midX)
        precondition(externalPanel.expanded(depth: 146).maxY == externalVisible.maxY)
        precondition(externalPanel.trigger.contains(CGPoint(x: -960, y: 1294)))
        precondition(!externalPanel.trigger.contains(CGPoint(x: -960, y: 1319)))

        precondition(BrowserVideo.Connection.fromError(-1743, message: nil) == .automationDenied)
        precondition(BrowserVideo.Connection.fromError(-1712, message: nil) == .timedOut)
        precondition(BrowserVideo.Connection.fromError(-600, message: nil) == .browserClosed)
        precondition(BrowserVideo.Connection.fromError(-2700, message: "JavaScript via Apple Events is disabled") == .javaScriptDisabled)
        precondition(BrowserVideo.Connection.fromError(-2700, message: "JavaScript interdit dans les événements AppleScript") == .javaScriptDisabled)
        precondition(BrowserVideo.Connection.fromError(-2700, message: "Unknown application error") == .failed)

        let now = Date()
        var track = Track.demo
        track.measured = now.addingTimeInterval(-2)
        precondition(DisplayWake.hasRecentPlayback(track, now: now))
        track.playing = false
        precondition(!DisplayWake.hasRecentPlayback(track, now: now))
        track.playing = true
        track.measured = now.addingTimeInterval(-11)
        precondition(!DisplayWake.hasRecentPlayback(track, now: now))

        let suite = "fr.nael.ilot.test." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { exit(1) }
        defer { defaults.removePersistentDomain(forName: suite) }
        let activities = Activities(defaults: defaults)
        precondition(AppleClockActivity.isTimeValue("15:00"))
        precondition(AppleClockActivity.isTimeValue("1:02:03"))
        precondition(!AppleClockActivity.isTimeValue("1:60"))
        precondition(!AppleClockActivity.isTimeValue("14:33 "))
        let message = URL(string: "ilot://activity?kind=message&title=Essai")!
        activities.accept(message, now: now)
        precondition(activities.notice == nil)
        activities.externalNoticesEnabled = true
        activities.accept(message, now: now)
        precondition(activities.notice?.kind == .message)
        precondition(ActivityNotice.parse(URL(string: "ilot://activity?title=a&title=b")!, now: now) == nil)

        try! checkMessages(now: now)
        checkPower(activities: activities, now: now)
        checkVolume()
        checkHub(activities: activities, now: now)
        checkExtras(now: now)

        let red = artwork(red: 200, green: 40, blue: 30)
        precondition(red.backdrop?.size.width == 16)
        precondition(red.tint?.redComponent ?? 0 > red.tint?.greenComponent ?? 1)
        precondition(artwork(red: 100, green: 100, blue: 100).tint == nil)
        print("Paroles, veille, activités, Messages, batterie, volume, mises à jour, météo, AirPods, minuteur, presse-papiers, statistiques, karaoké, géométrie des écrans et diagnostics vidéo vérifiés.")
    }

    private static func checkPower(activities: Activities, now: Date) {
        let battery = PowerState(level: 55, pluggedIn: false, charging: false)
        let plugged = PowerState(level: 55, pluggedIn: true, charging: true)
        precondition(PowerEvent.transition(from: nil, to: plugged, now: now) == nil)
        precondition(PowerEvent.transition(from: battery, to: plugged, now: now)?.kind == .pluggedIn)
        precondition(PowerEvent.transition(from: plugged, to: battery, now: now) == nil)
        precondition(PowerEvent.transition(from: battery, to: PowerState(level: 20, pluggedIn: false, charging: false), now: now)?.kind == .low)
        precondition(PowerEvent.transition(from: PowerState(level: 19, pluggedIn: false, charging: false),
                                           to: PowerState(level: 18, pluggedIn: false, charging: false), now: now) == nil)
        precondition(activities.powerAlertsEnabled)
        activities.clearNotice()
        activities.updatePower(battery, now: now)
        precondition(activities.power == nil)
        precondition(activities.updatePower(plugged, now: now))
        precondition(activities.power?.kind == .pluggedIn && activities.showsCompact)
        activities.checkDeadlines(now: now.addingTimeInterval(4))
        precondition(activities.power == nil)
        activities.powerAlertsEnabled = false
        activities.updatePower(battery, now: now)
        precondition(!activities.updatePower(plugged, now: now))
        precondition(activities.musicLiveActivity)
    }

    private static func checkHub(activities: Activities, now: Date) {
        precondition(Updater.isNewer("1.3.0", than: "1.2.0"))
        precondition(Updater.isNewer("1.10", than: "1.9.9"))
        precondition(!Updater.isNewer("1.2.0", than: "1.2.0"))
        precondition(!Updater.isNewer("1.1.9", than: "1.2"))
        let release = #"{"tag_name":"v1.3.0","draft":false,"prerelease":false,"body":"Nouveautés\n- Mise à jour auto\n- Météo","assets":[{"name":"Hilo-1.3.0-macOS.dmg","browser_download_url":"https://github.com/WazapCMD/Hilo/releases/download/v1.3.0/Hilo-1.3.0-macOS.dmg"},{"name":"Hilo-1.3.0-SHA256.txt","browser_download_url":"https://github.com/WazapCMD/Hilo/releases/download/v1.3.0/Hilo-1.3.0-SHA256.txt"}]}"#
        let parsed = Updater.parse(Data(release.utf8))
        precondition(parsed?.version == "1.3.0" && parsed?.checksums != nil && parsed?.notes == "Mise à jour auto\nMétéo")
        let foreign = release.replacingOccurrences(of: "https://github.com", with: "https://example.com")
        precondition(Updater.parse(Data(foreign.utf8)) == nil)

        let forecast = #"{"current":{"temperature_2m":12.6,"weather_code":2,"is_day":1},"daily":{"temperature_2m_max":[15.2],"temperature_2m_min":[7.8]}}"#
        let report = Weather.parse(Data(forecast.utf8), place: "Marseille")
        precondition(report?.temperature == 13 && report?.high == 15 && report?.low == 8 && report?.symbol == "cloud.sun.fill")

        let bluetooth = #"{"SPBluetoothDataType":[{"device_connected":[{"AirPods Pro de Léa":{"device_batteryLevelLeft":"80%","device_batteryLevelRight":"75 %","device_batteryLevelCase":"40%"}}]}]}"#
        let levels = Devices.batteryLevels(in: Data(bluetooth.utf8), device: "AirPods Pro de Léa")
        precondition(levels.map(\.level) == [80, 75, 40])
        let accessory = Devices.Accessory(name: "AirPods Pro de Léa", battery: levels, expires: now)
        precondition(accessory.icon == "airpodspro" && accessory.lowestBattery == 75)

        activities.startQuickTimer(minutes: 5, now: now)
        precondition(activities.showsCompact && !activities.finishQuickTimerIfDue(now: now.addingTimeInterval(60)))
        precondition(activities.finishQuickTimerIfDue(now: now.addingTimeInterval(301)))
        precondition(activities.quickTimer == nil && activities.notice?.title.contains("5 min") == true)
    }

    private static func checkExtras(now: Date) {
        let defaults = UserDefaults(suiteName: "hilo.smoke.extras.\(UUID().uuidString)")!
        let pasteboard = NSPasteboard(name: .init("hilo.smoke.\(UUID().uuidString)"))
        let shelf = Shelf(defaults: defaults, pasteboard: pasteboard)
        precondition(shelf.clipboardEnabled && shelf.clips.isEmpty)
        pasteboard.clearContents()
        pasteboard.setString("  bonjour  ", forType: .string)
        shelf.pollClipboard(pasteboard)
        precondition(shelf.clips.map(\.text) == ["bonjour"])
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, .init("org.nspasteboard.ConcealedType")], owner: nil)
        pasteboard.setString("motdepasse", forType: .string)
        shelf.pollClipboard(pasteboard)
        precondition(shelf.clips.count == 1, "concealed text must be ignored")
        for index in 0..<12 { shelf.ingest("texte \(index)") }
        shelf.ingest("texte 3")
        precondition(shelf.clips.count == Shelf.clipLimit && shelf.clips.first?.text == "texte 3")
        precondition(shelf.clips.filter { $0.text == "texte 3" }.count == 1)
        shelf.copy(shelf.clips[4], to: pasteboard)
        shelf.pollClipboard(pasteboard)
        precondition(pasteboard.string(forType: .string) == shelf.clips.first?.text && shelf.clips.count == Shelf.clipLimit)
        shelf.clipboardEnabled = false
        precondition(shelf.clips.isEmpty)

        let stats = ListeningStats(defaults: defaults)
        var track = Track(title: "Morceau", artist: "Artiste", album: "", artwork: nil, duration: 200, position: 0, playing: true)
        for step in 0...40 { stats.observe(track, now: now.addingTimeInterval(Double(step))) }
        // A long gap (sleep) must not count as listening.
        stats.observe(track, now: now.addingTimeInterval(4000))
        track = Track(title: "Court", artist: "Artiste", album: "", artwork: nil, duration: 200, position: 0, playing: true)
        for step in 0...10 { stats.observe(track, now: now.addingTimeInterval(4001 + Double(step))) }
        stats.observe(nil, now: now.addingTimeInterval(4020))
        precondition(stats.plays.count == 1 && stats.plays[0].title == "Morceau")
        precondition(stats.plays[0].seconds >= 30 && stats.plays[0].seconds < 45)
        let week = stats.summary(now: now.addingTimeInterval(5000))
        precondition(week.plays == 1 && week.artists.first?.name == "Artiste" && week.days.count == 7)
        precondition(ListeningStats(defaults: defaults).plays.count == 1, "plays must persist")
        stats.reset()
        precondition(ListeningStats(defaults: defaults).plays.isEmpty)

        let lines = [LyricLine(time: 10, text: "Un"), LyricLine(time: 14, text: "Deux")]
        precondition(SyncedLyrics.karaoke(in: lines, at: 5) == nil)
        let middle = SyncedLyrics.karaoke(in: lines, at: 11.7)
        precondition(middle?.index == 0 && abs((middle?.progress ?? 0) - 0.5) < 0.01)
        precondition(SyncedLyrics.karaoke(in: lines, at: 13.7)?.progress == 1)
        precondition(SyncedLyrics.karaoke(in: lines, at: 15)?.index == 1)

        let report = BugReport.url(version: "9.9.9").absoluteString
        precondition(report.hasPrefix("https://github.com/WazapCMD/Hilo/issues/new?") && report.contains("9.9.9"))
    }

    private static func checkVolume() {
        let music = Music()
        music.setDemo(true)
        precondition(music.volume == 64)
        music.adjustVolume(by: 50)
        precondition(music.volume == 100 && music.volumeVisible)
        music.adjustVolume(by: -150)
        precondition(music.volume == 0)
        precondition(music.lyric(at: Date()) != nil)
    }

    private static func checkMessages(now: Date) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("chat.db")
        var db: OpaquePointer?
        precondition(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }

        let timestamp = Int64((now.timeIntervalSince1970 - 978_307_200) * 1_000_000_000)
        let old = timestamp - 300_000_000_000
        precondition(sqlite3_exec(db, """
            CREATE TABLE handle (id TEXT);
            INSERT INTO handle VALUES ('Contact de test');
            CREATE TABLE message (text TEXT, attributedBody BLOB, handle_id INTEGER,
                is_from_me INTEGER, item_type INTEGER, associated_message_type INTEGER, date INTEGER);
            INSERT INTO message VALUES ('Historique ignoré', NULL, 1, 0, 0, 0, \(old));
            """, nil, nil, nil) == SQLITE_OK)
        let baseline = try MessagesInbox.scan(database: url, after: nil, now: now)
        precondition(baseline.checkpoint == 1 && baseline.latest == nil)

        let body = Data([4, 11]) + Data("streamtyped".utf8) + Data("NSString".utf8)
            + Data([0x84, 0x01, 0x2B, 0x81, 4, 0]) + Data("Ciel".utf8)
        let hex = body.map { String(format: "%02x", $0) }.joined()
        precondition(sqlite3_exec(db, """
            INSERT INTO message VALUES (NULL, x'\(hex)', 1, 0, 0, 0, \(timestamp));
            INSERT INTO message VALUES ('Sortant ignoré', NULL, 1, 1, 0, 0, \(timestamp));
            INSERT INTO message VALUES ('Réaction ignorée', NULL, 1, 0, 0, 2000, \(timestamp));
            """, nil, nil, nil) == SQLITE_OK)
        let incoming = try MessagesInbox.scan(database: url, after: baseline.checkpoint, now: now)
        precondition(incoming.checkpoint == 4)
        precondition(incoming.latest == IncomingMessage(sender: "Contact de test", preview: "Ciel"))
        let idle = try MessagesInbox.scan(database: url, after: incoming.checkpoint, now: now)
        precondition(idle.latest == nil)
        precondition(MessagesInbox.decodeAttributedBody(body.dropLast()) == nil)
    }

    private static func artwork(red: UInt8, green: UInt8, blue: UInt8) -> Artwork {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                           isPlanar: false, colorSpaceName: .deviceRGB,
                                           bytesPerRow: 64, bitsPerPixel: 32),
              let pixels = bitmap.bitmapData else { fatalError("Image de test indisponible") }
        for index in stride(from: 0, to: 1024, by: 4) {
            pixels[index] = red
            pixels[index + 1] = green
            pixels[index + 2] = blue
            pixels[index + 3] = 255
        }
        guard let png = bitmap.representation(using: .png, properties: [:]),
              let artwork = Artwork(data: png) else { fatalError("Décodage de la pochette impossible") }
        return artwork
    }
}
