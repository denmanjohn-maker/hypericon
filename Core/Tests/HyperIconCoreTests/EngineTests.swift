import ImageIO
import XCTest
@testable import HyperIconCore

final class EngineTests: TempDirTestCase {
    private var home: URL!
    private var setter: FakeIconSetter!

    private func makeEngine(iconSetter: IconSetter? = nil, system: SystemPlaces = .none, support: String = "support",
                            deviceName: String = "Mac A") -> Engine {
        let engine = Engine(paths: AppPaths(base: root.appendingPathComponent(support, isDirectory: true)),
                            themeStore: ThemeStore(directories: [Self.bundledThemes]),
                            setter: iconSetter ?? setter, home: home, system: system, deviceName: deviceName)
        home = engine.home
        return engine
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = root.appendingPathComponent("home", isDirectory: true)
        setter = FakeIconSetter()
        make([
            "Projects/api/.git/HEAD", "Projects/api/go.mod", "Projects/api/LICENSE", "Projects/api/internal/x.go",
            "Projects/notes/.git/HEAD", "Projects/notes/todo.md", "Projects/notes/Makefile",
            "Documents/Reports/a.pdf", "Documents/Reports/b.pdf",
            "Music/Album/1.mp3", "Music/Album/2.mp3",
            "Desktop/shots/a.png", "Desktop/shots/b.png", "Desktop/shots/c.txt",
            "Library/Preferences/a.plist",
        ], in: home)
    }

    private func folder(_ path: String) -> URL { home.appendingPathComponent(path, isDirectory: true) }

    private func iconFiles() -> [String] {
        let walker = FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil)
        return (walker?.allObjects as? [URL] ?? []).filter { $0.lastPathComponent == iconFileName }.map(\.path)
    }

    func testBundledThemesAreComplete() {
        let themes = ThemeStore(directories: [Self.bundledThemes]).load()
        XCTAssertGreaterThanOrEqual(themes.count, 14)
        XCTAssertTrue(themes.contains { $0.id == "pickleball" && $0.group == "Sports" })
        for color in FolderColor.allCases {
            XCTAssertEqual(themes.first?.baseFolderURL(for: color)?.lastPathComponent, "\(color.rawValue).png")
            XCTAssertTrue(themes.first?.baseFolderURL(for: color, appearance: .dark)?.path.hasSuffix("/_base/dark/\(color.rawValue).png") == true)
        }
        for theme in themes {
            XCTAssertTrue(theme.previewURL(for: .dark).path.hasSuffix("/preview-dark.png"), "\(theme.id) has no dark preview")
            for category in FolderCategory.allCases {
                XCTAssertEqual(theme.iconURL(for: category)?.lastPathComponent, "\(category.rawValue).png", "\(theme.id) is missing \(category)")
                XCTAssertTrue(theme.iconURL(for: category, appearance: .dark)?.path.hasSuffix("/\(theme.id)/dark/\(category.rawValue).png") == true,
                              "\(theme.id) is missing dark \(category)")
            }
            for place in Place.allCases {
                XCTAssertEqual(theme.placeIconURL(for: place)?.lastPathComponent, "\(place.rawValue).png", "\(theme.id) is missing \(place)")
                XCTAssertTrue(theme.placeIconURL(for: place, appearance: .dark)?.path.hasSuffix("/\(theme.id)/dark/places/\(place.rawValue).png") == true,
                              "\(theme.id) is missing dark \(place)")
                // Every bundled theme has Pickleball flair for Home and the disks; favorites keep their artwork.
                let folder = place.hasFlair ? "flair" : "places"
                for appearance in [Appearance.light, .dark] {
                    let sub = appearance == .dark ? "dark/" : ""
                    XCTAssertTrue(theme.placeIconURL(for: place, appearance: appearance, flair: true)?.path
                        .hasSuffix("/\(theme.id)/\(sub)\(folder)/\(place.rawValue).png") == true, "\(theme.id) is missing \(sub)flair for \(place)")
                }
            }
        }
    }

    func testNothingHappensUntilAThemeIsChosen() {
        let engine = makeEngine()
        engine.applyAllNow()
        XCTAssertEqual(iconFiles(), [])
        XCTAssertEqual(engine.journal.count, 0)
    }

    /// The app restarts Finder only after a scan that finished, so the result must say whether it did.
    func testApplyReportsWhetherTheScanFinished() {
        let engine = makeEngine()
        XCTAssertFalse(engine.applyAllNow(), "no theme picked: nothing is applied")
        engine.update { $0.themeID = "halloween" }
        XCTAssertTrue(engine.applyAllNow())
        engine.update { $0.paused = true }
        XCTAssertFalse(engine.applyAllNow(), "paused: nothing is applied")

        engine.update { $0.paused = false }
        let done = expectation(description: "scan finished")
        engine.applyAll { finished in
            XCTAssertTrue(finished)
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
    }

    /// Alpha (0–255) of the pixel at a fraction of the image's width and height, measured from the top left.
    private func alpha(of url: URL, x fx: Double, y fy: Double) throws -> UInt8 {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let px = Int(fx * Double(width)), py = Int(fy * Double(height))
        return pixels[(py * width + px) * 4 + 3]
    }

    func testFolderOpacityDefaultsToFullAndIsSaved() throws {
        let url = root.appendingPathComponent("settings.json")
        try Data(#"{"themeID": "halloween"}"#.utf8).write(to: url)
        XCTAssertEqual(Preferences.load(from: url).folderOpacity, 100, "older settings files keep a solid folder")

        var settings = Preferences()
        settings.folderOpacity = 25
        settings.save(to: url)
        XCTAssertEqual(Preferences.load(from: url).folderOpacity, 25)
    }

    func testFolderOpacityRedrawsFoldersSeeThroughOrWithoutTheFolder() throws {
        let engine = makeEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        let solid = iconPath(folder("Music/Album"))
        XCTAssertTrue(solid.contains("/halloween/light/blue/music.png"), solid)
        XCTAssertNil(engine.journal[folder("Music/Album").path]?.folderOpacity)
        // A point on the folder's front face that the artwork does not cover.
        XCTAssertEqual(try alpha(of: URL(fileURLWithPath: solid), x: 0.1, y: 0.6), 255)

        engine.update { $0.folderOpacity = 50 }
        engine.applyAllNow()
        let half = iconPath(folder("Music/Album"))
        XCTAssertTrue(half.contains("/halloween/light/blue/o50/music.png"), half)
        XCTAssertEqual(engine.journal[folder("Music/Album").path]?.folderOpacity, 50)
        let halfAlpha = try alpha(of: URL(fileURLWithPath: half), x: 0.1, y: 0.6)
        XCTAssertTrue((120...135).contains(halfAlpha), "folder drawn at about half opacity, got \(halfAlpha)")
        XCTAssertEqual(try alpha(of: URL(fileURLWithPath: half), x: 0.5, y: 0.5), 255, "the artwork stays solid")

        engine.update { $0.folderOpacity = 0 }
        engine.applyAllNow()
        let hidden = iconPath(folder("Music/Album"))
        XCTAssertTrue(hidden.contains("/halloween/light/blue/o0/music.png"), hidden)
        XCTAssertEqual(try alpha(of: URL(fileURLWithPath: hidden), x: 0.1, y: 0.6), 0, "no folder is drawn")
        XCTAssertEqual(try alpha(of: URL(fileURLWithPath: hidden), x: 0.5, y: 0.5), 255)

        engine.update { $0.folderOpacity = 100 }
        engine.applyAllNow()
        XCTAssertEqual(iconPath(folder("Music/Album")), solid, "back to the solid folder")
        XCTAssertNil(engine.journal[folder("Music/Album").path]?.folderOpacity)
    }

    func testRestartFinderSettingDefaultsOnAndIsSaved() throws {
        let url = root.appendingPathComponent("settings.json")
        try Data(#"{"themeID": "halloween"}"#.utf8).write(to: url)
        XCTAssertTrue(Preferences.load(from: url).restartFinderAfterThemeChange, "older settings files turn it on")

        var settings = Preferences()
        XCTAssertTrue(settings.restartFinderAfterThemeChange)
        settings.restartFinderAfterThemeChange = false
        settings.save(to: url)
        XCTAssertFalse(Preferences.load(from: url).restartFinderAfterThemeChange)
    }

    func testApplyThenRestoreLeavesNoTrace() throws {
        let engine = makeEngine()
        engine.update { $0.themeID = "scifi-hud" }
        engine.applyAllNow()

        XCTAssertEqual(setter.iconName(folder("Projects/api")), "go")
        XCTAssertEqual(setter.iconName(folder("Projects/notes")), "git")
        XCTAssertEqual(setter.iconName(folder("Projects")), "folder")
        XCTAssertEqual(setter.iconName(folder("Documents")), "documents")
        XCTAssertEqual(setter.iconName(folder("Documents/Reports")), "pdf")
        XCTAssertEqual(setter.iconName(folder("Music/Album")), "music")
        XCTAssertEqual(setter.iconName(folder("Desktop/shots")), "images")
        XCTAssertNil(setter.iconName(folder("Projects/api/internal")), "the inside of a repository is left alone")
        XCTAssertNil(setter.iconName(folder("Library")))
        XCTAssertEqual(setter.iconName(home), "home", "the home folder gets the theme's own artwork")
        XCTAssertEqual(engine.journal.count, 10)
        XCTAssertTrue(Xattr.has(appliedAttribute, on: folder("Projects/api")))

        let exclude = folder("Projects/api/.git/info/exclude")
        XCTAssertTrue(try String(contentsOf: exclude, encoding: .utf8).contains(GitExclude.pattern))

        // A second pass changes nothing.
        let before = engine.journal.all
        engine.applyAllNow()
        XCTAssertEqual(engine.journal.all, before)

        let report = engine.restoreAllNow()
        XCTAssertEqual(report.restored, 10)
        XCTAssertEqual(iconFiles(), [])
        XCTAssertEqual(engine.journal.count, 0)
        XCTAssertFalse(Xattr.has(appliedAttribute, on: folder("Projects/api")))
        XCTAssertFalse(try String(contentsOf: exclude, encoding: .utf8).contains("Icon"))
        XCTAssertNil(engine.settings.themeID)

        // Restoring pauses theming until the user picks a theme again.
        engine.applyAllNow()
        XCTAssertEqual(iconFiles(), [])
    }

    func testSwitchingThemeReplacesIcons() throws {
        let engine = makeEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        engine.update { $0.themeID = "aqua-gloss" }
        engine.applyAllNow()
        let icon = try String(contentsOf: folder("Music/Album").appendingPathComponent(iconFileName), encoding: .utf8)
        XCTAssertTrue(icon.contains("aqua-gloss/light/blue/music.png"), icon)
        XCTAssertEqual(Set(engine.journal.all.map(\.themeID)), ["aqua-gloss"])
    }

    func testUserIconsAreKeptUnlessOverrideIsOnAndComeBackOnRestore() throws {
        let custom = folder("Music/Album").appendingPathComponent(iconFileName)
        try Data("mine".utf8).write(to: custom)

        let engine = makeEngine()
        engine.update { $0.themeID = "harvest" }
        engine.applyAllNow()
        XCTAssertEqual(try String(contentsOf: custom, encoding: .utf8), "mine")
        XCTAssertNil(engine.journal[folder("Music/Album").path])

        engine.update { $0.overrideCustomIcons = true }
        engine.applyAllNow()
        XCTAssertEqual(setter.iconName(folder("Music/Album")), "music")
        XCTAssertNotNil(engine.journal[folder("Music/Album").path]?.backup)

        engine.restoreAllNow()
        XCTAssertTrue(FileManager.default.fileExists(atPath: custom.path), "the user's own icon is put back")
        XCTAssertEqual(iconFiles(), [custom.path])
    }

    func testFoldersThatLeaveScopeAreRestoredAndDeepRestoreFindsOrphans() {
        var engine = makeEngine()
        engine.update { $0.themeID = "neon-arcade" }
        engine.applyAllNow()
        engine.update { $0.excludedPaths = [self.folder("Desktop").path] }
        engine.applyAllNow()
        XCTAssertNil(setter.iconName(folder("Desktop/shots")))
        XCTAssertNotNil(setter.iconName(folder("Music")))

        // Lose the journal, then make sure a deep restore still cleans up.
        try? FileManager.default.removeItem(at: engine.paths.journal)
        engine = makeEngine()
        XCTAssertEqual(engine.journal.count, 0)
        let report = engine.restoreAllNow(deep: true)
        XCTAssertGreaterThan(report.restored, 0)
        XCTAssertEqual(iconFiles(), [])
    }

    func testWatcherChangesReclassifyFolders() {
        let engine = makeEngine()
        engine.update { $0.themeID = "valentine" }
        engine.applyAllNow()
        XCTAssertEqual(setter.iconName(folder("Projects")), "folder")

        make(["Projects/site/package.json", "Desktop/shots/d.mp4", "Desktop/shots/e.mp4", "Desktop/shots/f.mp4", "Desktop/shots/g.mp4"], in: home)
        let done = expectation(description: "status update")
        engine.onStatus = { _ in done.fulfill() }
        done.assertForOverFulfill = false
        engine.handleChanges(in: [folder("Projects").path, folder("Desktop/shots").path])
        wait(for: [done], timeout: 10)
        XCTAssertEqual(setter.iconName(folder("Projects/site")), "node")
        XCTAssertEqual(setter.iconName(folder("Desktop/shots")), "video")
    }

    private func iconPath(_ folder: URL) -> String {
        (try? String(contentsOf: folder.appendingPathComponent(iconFileName), encoding: .utf8)) ?? ""
    }

    private func tag(_ folder: URL, label: Int) throws {
        var url = folder
        var values = URLResourceValues()
        values.labelNumber = label
        try url.setResourceValues(values)
    }

    func testFoldersAreDrawnInTheirTagColour() throws {
        try tag(folder("Music/Album"), label: 3)      // purple
        let engine = makeEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()

        let purple = iconPath(folder("Music/Album"))
        XCTAssertTrue(purple.contains("/halloween/light/purple/music.png"), purple)
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/halloween/light/blue/go.png"), "untagged folders are blue")
        XCTAssertTrue(FileManager.default.fileExists(atPath: purple), "the finished icon is written to the cache")
        XCTAssertEqual(engine.journal[folder("Music/Album").path]?.color, .purple)

        // Re-tagging the folder is picked up by the watcher path.
        try tag(folder("Music/Album"), label: 6)      // red
        let done = expectation(description: "status update")
        done.assertForOverFulfill = false
        engine.onStatus = { _ in done.fulfill() }
        engine.handleChanges(in: [folder("Music/Album").path])
        wait(for: [done], timeout: 10)
        XCTAssertTrue(iconPath(folder("Music/Album")).contains("/halloween/light/red/music.png"))

        // With tag colours turned off, everything is blue.
        engine.update { $0.matchTagColor = false }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(folder("Music/Album")).contains("/halloween/light/blue/music.png"))

        // Restoring removes the icon but leaves the user's tag alone.
        engine.restoreAllNow()
        XCTAssertEqual(iconFiles(), [])
        XCTAssertEqual(FolderColor.of(folder("Music/Album")), .red)
    }

    func testLabelNumbersMapToColours() {
        XCTAssertEqual(FolderColor(labelNumber: 0), .blue)
        XCTAssertEqual(FolderColor(labelNumber: 1), .gray)
        XCTAssertEqual(FolderColor(labelNumber: 2), .green)
        XCTAssertEqual(FolderColor(labelNumber: 3), .purple)
        XCTAssertEqual(FolderColor(labelNumber: 4), .blue)
        XCTAssertEqual(FolderColor(labelNumber: 5), .yellow)
        XCTAssertEqual(FolderColor(labelNumber: 6), .red)
        XCTAssertEqual(FolderColor(labelNumber: 7), .orange)
    }

    // MARK: places

    func testFavoritesAndHomeGetTheirOwnArtwork() {
        let engine = makeEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()

        XCTAssertTrue(iconPath(folder("Documents")).hasSuffix("/halloween/places/documents.png"), iconPath(folder("Documents")))
        XCTAssertTrue(iconPath(folder("Desktop")).hasSuffix("/halloween/places/desktop.png"))
        XCTAssertTrue(iconPath(home).hasSuffix("/halloween/places/home.png"))
        XCTAssertEqual(engine.journal[folder("Music").path]?.place, .music)
        XCTAssertNil(engine.journal[folder("Music").path]?.color, "place artwork is not tag-coloured")
        XCTAssertTrue(iconPath(folder("Documents/Reports")).contains("/halloween/light/blue/pdf.png"), "folders inside favorites keep content icons")

        // Turned off, favorites go back to content icons and the home folder is restored.
        engine.update {
            $0.themeFavorites = false
            $0.themeHome = false
        }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(folder("Documents")).contains("/halloween/light/blue/documents.png"))
        XCTAssertNil(engine.journal[folder("Documents").path]?.place)
        XCTAssertNil(setter.iconName(home))
        XCTAssertNil(engine.journal[home.path])
    }

    func testAppearanceSwitchRedrawsIconsInTheOtherVersion() {
        let engine = makeEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/halloween/light/blue/go.png"))
        XCTAssertEqual(engine.journal[folder("Projects/api").path]?.appearance, .light)

        XCTAssertTrue(engine.setSystemAppearance(.dark))
        XCTAssertEqual(engine.appearance, .dark)
        engine.applyAllNow()
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/halloween/dark/blue/go.png"), iconPath(folder("Projects/api")))
        XCTAssertTrue(iconPath(folder("Documents")).hasSuffix("/halloween/dark/places/documents.png"), iconPath(folder("Documents")))
        XCTAssertTrue(iconPath(home).hasSuffix("/halloween/dark/places/home.png"))
        XCTAssertEqual(engine.journal[folder("Projects/api").path]?.appearance, .dark)

        // Nothing changes on a rescan in the same appearance.
        let before = setter.setCounts
        engine.applyAllNow()
        XCTAssertEqual(setter.setCounts, before)

        // Pinning light wins over the system, and a later system switch then changes nothing.
        engine.update { $0.appearance = .light }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/halloween/light/blue/go.png"))
        XCTAssertFalse(engine.setSystemAppearance(.light))
        XCTAssertFalse(engine.setSystemAppearance(.dark))
        XCTAssertEqual(engine.appearance, .light)
    }

    func testFoldersThemedWithOlderArtworkAreRedrawnOnce() throws {
        let engine = makeEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        let api = folder("Projects/api")
        XCTAssertEqual(engine.journal[api.path]?.artworkRevision, Engine.artworkRevision)
        XCTAssertNil(engine.journal[home.path]?.artworkRevision)

        // A journal written by a version with older artwork has no revision.
        var old = try XCTUnwrap(engine.journal[api.path])
        old.artworkRevision = nil
        engine.journal.record(old)
        let before = setter.setCounts
        engine.applyAllNow()
        XCTAssertEqual(setter.setCounts[api], (before[api] ?? 0) + 1)
        XCTAssertEqual(setter.setCounts[home], before[home])
        XCTAssertEqual(engine.journal[api.path]?.artworkRevision, Engine.artworkRevision)

        // Up to date now, so nothing changes.
        let after = setter.setCounts
        engine.applyAllNow()
        XCTAssertEqual(setter.setCounts, after)
    }

    func testThemesWithoutDarkArtworkUseTheirLightArtworkOnDarkFolders() throws {
        let custom = root.appendingPathComponent("custom/plain", isDirectory: true)
        try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.bundledThemes.appendingPathComponent("aqua-gloss/folder.png"),
                                         to: custom.appendingPathComponent("folder.png"))
        try Data(#"{"id": "plain", "name": "Plain"}"#.utf8).write(to: custom.appendingPathComponent("theme.json"))
        let store = ThemeStore(directories: [Self.bundledThemes, custom.deletingLastPathComponent()])
        let theme = try XCTUnwrap(store.load().first { $0.id == "plain" })
        let art = try XCTUnwrap(theme.iconURL(for: .git, appearance: .dark))
        XCTAssertEqual(art.lastPathComponent, "folder.png")
        XCTAssertFalse(art.path.contains("/dark/"))
        XCTAssertNil(theme.placeIconURL(for: .home, appearance: .dark))
        XCTAssertNil(theme.placeIconURL(for: .home, appearance: .dark, flair: true), "no flair and no place artwork: Home is left alone")
        XCTAssertTrue(theme.previewURL(for: .dark).path.hasSuffix("/plain/preview.png"))
        // Its folder has no `_base`, so the plain folders come from the bundled themes.
        XCTAssertTrue(theme.baseFolderURL(for: .blue)?.path.hasSuffix("/Themes/_base/blue.png") == true)
        XCTAssertTrue(theme.baseFolderURL(for: .blue, appearance: .dark)?.path.hasSuffix("/Themes/_base/dark/blue.png") == true)

        let engine = Engine(paths: AppPaths(base: root.appendingPathComponent("support", isDirectory: true)),
                            themeStore: store, setter: setter, home: home)
        engine.setSystemAppearance(.dark)
        engine.update { $0.themeID = "plain" }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/plain/dark/blue/folder.png"), iconPath(folder("Projects/api")))
    }

    func testThemesWithoutFlairUseTheirPlaceArtwork() throws {
        let custom = root.appendingPathComponent("custom/noflair", isDirectory: true)
        try FileManager.default.createDirectory(at: custom.appendingPathComponent("places"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.bundledThemes.appendingPathComponent("harvest/places/home.png"),
                                         to: custom.appendingPathComponent("places/home.png"))
        try FileManager.default.copyItem(at: Self.bundledThemes.appendingPathComponent("harvest/folder.png"),
                                         to: custom.appendingPathComponent("folder.png"))
        try Data(#"{"id": "noflair", "name": "No Flair"}"#.utf8).write(to: custom.appendingPathComponent("theme.json"))
        let theme = try XCTUnwrap(ThemeStore(directories: [custom.deletingLastPathComponent()]).load().first { $0.id == "noflair" })
        XCTAssertTrue(theme.placeIconURL(for: .home, flair: true)?.path.hasSuffix("/noflair/places/home.png") == true)
        XCTAssertTrue(theme.placeIconURL(for: .home, appearance: .dark, flair: true)?.path.hasSuffix("/noflair/places/home.png") == true)
    }

    func testThemesWithoutPlacesLeavePlacesAlone() throws {
        let custom = root.appendingPathComponent("custom/plain", isDirectory: true)
        try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.bundledThemes.appendingPathComponent("aqua-gloss/folder.png"),
                                         to: custom.appendingPathComponent("folder.png"))
        try Data(#"{"id": "plain", "name": "Plain"}"#.utf8).write(to: custom.appendingPathComponent("theme.json"))
        let engine = Engine(paths: AppPaths(base: root.appendingPathComponent("support", isDirectory: true)),
                            themeStore: ThemeStore(directories: [Self.bundledThemes, custom.deletingLastPathComponent()]),
                            setter: setter, home: home)
        engine.update { $0.themeID = "plain" }
        engine.applyAllNow()
        XCTAssertNil(setter.iconName(home))
        XCTAssertEqual(setter.iconName(folder("Documents")), "folder", "falls back to the theme's folder artwork")
    }

    func testApplicationsFolderIsThemedAndRestored() {
        let applications = root.appendingPathComponent("Applications", isDirectory: true)
        make(["Applications/Editor.app/Contents/Info.plist"], in: root)
        let engine = makeEngine(system: SystemPlaces(applications: applications))
        engine.update { $0.themeID = "aqua-gloss" }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(applications).hasSuffix("/aqua-gloss/places/applications.png"))
        XCTAssertNil(setter.iconName(applications.appendingPathComponent("Editor.app")), "apps inside are left alone")

        engine.restoreAllNow()
        XCTAssertNil(setter.iconName(applications))
        XCTAssertEqual(engine.journal.count, 0)
    }

    func testDisksAreThemedAndRestoredEvenAfterBeingUnplugged() {
        make(["Volumes/USB/", "Volumes/Share/"], in: root)
        let usb = MountedVolume(url: root.appendingPathComponent("Volumes/USB", isDirectory: true), uuid: "U1", place: .externalDisk)
        let share = MountedVolume(url: root.appendingPathComponent("Volumes/Share", isDirectory: true), uuid: "N1", place: .networkDisk)
        let volumes = FakeVolumes()
        volumes.volumes = [usb, share]
        let engine = makeEngine(system: SystemPlaces(volumes: volumes))
        engine.update { $0.themeID = "synthwave-84" }
        engine.applyAllNow()

        XCTAssertTrue(iconPath(usb.url).hasSuffix("/synthwave-84/places/external-disk.png"))
        XCTAssertNil(setter.iconName(share.url), "network shares are off by default")
        XCTAssertEqual(engine.journal["volume:U1"]?.mountPath, usb.url.path)

        engine.update { $0.themeNetworkDisks = true }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(share.url).hasSuffix("/synthwave-84/places/network-disk.png"))

        // Unplugging is not deleting: the entry survives a rescan.
        volumes.volumes = [share]
        engine.applyAllNow()
        XCTAssertNotNil(engine.journal["volume:U1"])

        // Restoring while it is unplugged finishes when it comes back.
        let report = engine.restoreAllNow()
        XCTAssertEqual(report.pending, 1)
        XCTAssertNil(setter.iconName(share.url))
        XCTAssertEqual(engine.journal["volume:U1"]?.pendingRestore, true)
        XCTAssertNotNil(setter.iconName(usb.url))

        volumes.volumes = [usb, share]
        engine.applyAllNow()
        XCTAssertNil(setter.iconName(usb.url))
        XCTAssertEqual(engine.journal.count, 0)
    }

    func testPickleballFlairSwapsHomeAndDisksAndBack() {
        make(["Volumes/USB/"], in: root)
        let usb = MountedVolume(url: root.appendingPathComponent("Volumes/USB", isDirectory: true), uuid: "U1", place: .externalDisk)
        let volumes = FakeVolumes()
        volumes.volumes = [usb]
        let boot = FakeBootDisk()
        let engine = makeEngine(system: SystemPlaces(volumes: volumes, bootDisk: boot))
        engine.update {
            $0.themeID = "halloween"
            $0.themeBootDisk = true
        }
        engine.applyAllNow()
        XCTAssertFalse(engine.settings.pickleballFlair, "flair is off by default")
        XCTAssertTrue(iconPath(home).hasSuffix("/halloween/places/home.png"))
        XCTAssertTrue(iconPath(usb.url).hasSuffix("/halloween/places/external-disk.png"))
        XCTAssertNil(engine.journal[home.path]?.flair)
        XCTAssertEqual(boot.calls.count, 1)

        engine.update { $0.pickleballFlair = true }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(home).hasSuffix("/halloween/flair/home.png"), iconPath(home))
        XCTAssertTrue(iconPath(usb.url).hasSuffix("/halloween/flair/external-disk.png"), iconPath(usb.url))
        XCTAssertTrue(iconPath(folder("Documents")).hasSuffix("/halloween/places/documents.png"), "favorites keep the theme's artwork")
        XCTAssertEqual(engine.journal[home.path]?.flair, true)
        XCTAssertEqual(boot.calls.count, 1, "the startup disk is not changed, so no password is asked for")

        // Nothing changes on a rescan with the same settings.
        let before = setter.setCounts
        engine.applyAllNow()
        XCTAssertEqual(setter.setCounts, before)

        // The startup disk picks up flair with the next theme.
        engine.update { $0.themeID = "aqua-gloss" }
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 2)
        XCTAssertTrue(boot.calls[1]?.path.hasSuffix("/aqua-gloss/flair/boot-disk.png") == true, boot.calls[1]?.path ?? "")
        XCTAssertTrue(iconPath(home).hasSuffix("/aqua-gloss/flair/home.png"))

        // Turned off, Home and the drive go back to the theme's own artwork.
        engine.update { $0.pickleballFlair = false }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(home).hasSuffix("/aqua-gloss/places/home.png"))
        XCTAssertTrue(iconPath(usb.url).hasSuffix("/aqua-gloss/places/external-disk.png"))
        XCTAssertNil(engine.journal[home.path]?.flair)
    }

    func testDisksAreNotLookedAtUnlessThemed() {
        make(["Volumes/USB/", "Volumes/Share/"], in: root)
        let volumes = FakeVolumes()
        volumes.volumes = [
            MountedVolume(url: root.appendingPathComponent("Volumes/USB", isDirectory: true), uuid: "U1", place: .externalDisk),
            MountedVolume(url: root.appendingPathComponent("Volumes/Share", isDirectory: true), uuid: "N1", place: .networkDisk),
        ]
        let engine = makeEngine(system: SystemPlaces(volumes: volumes))
        engine.update {
            $0.themeID = "harvest"
            $0.themeExternalDisks = false
        }
        engine.applyAllNow()
        engine.restoreAllNow(deep: true)
        engine.applyAllNow()
        XCTAssertEqual(volumes.requests, [], "no disk kinds are themed, so no disk is opened")

        engine.update {
            $0.themeID = "harvest"
            $0.paused = false
            $0.themeExternalDisks = true
        }
        engine.applyAllNow()
        XCTAssertFalse(volumes.requests.isEmpty)
        XCTAssertTrue(volumes.requests.allSatisfy { !$0.contains(.networkDisk) }, "network shares are off, so they are never opened")
    }

    func testAFailingDiskIsNotRetriedOnEveryScan() {
        make(["Volumes/Share/"], in: root)
        let share = MountedVolume(url: root.appendingPathComponent("Volumes/Share", isDirectory: true), uuid: "N1", place: .networkDisk)
        let volumes = FakeVolumes()
        volumes.volumes = [share]
        setter.failing = [share.url]
        let engine = makeEngine(system: SystemPlaces(volumes: volumes))
        engine.update {
            $0.themeID = "harvest"
            $0.themeNetworkDisks = true
        }
        engine.applyAllNow()
        engine.applyAllNow()
        engine.applyAllNow()
        XCTAssertEqual(setter.setCounts[share.url], 1)
        XCTAssertNil(engine.journal["volume:N1"])

        // A settings change gives it another try.
        engine.update { $0.maxDepth = 3 }
        engine.applyAllNow()
        XCTAssertEqual(setter.setCounts[share.url], 2)
    }

    func testBootDiskOnlyChangesWhenAskedAndDoesNotRepeatACancelledPrompt() {
        let boot = FakeBootDisk()
        var engine = makeEngine(system: SystemPlaces(bootDisk: boot))
        engine.update { $0.themeID = "harvest" }
        engine.applyAllNow()
        XCTAssertEqual(boot.calls, [], "off by default")

        engine.update { $0.themeBootDisk = true }
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 1)
        XCTAssertTrue(boot.calls[0]?.path.hasSuffix("/harvest/places/boot-disk.png") == true)
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 1, "no new prompt when nothing changed")

        // A cancelled prompt for a new theme is not repeated on rescans, unrelated settings changes or relaunches.
        boot.succeeds = false
        engine.update { $0.themeID = "valentine" }
        engine.applyAllNow()
        engine.applyAllNow()
        engine.update { $0.maxDepth = 3 }
        engine.applyAllNow()
        engine = makeEngine(system: SystemPlaces(bootDisk: boot))
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 2)
        XCTAssertEqual(engine.journal["volume:boot"]?.themeID, "harvest")
        XCTAssertEqual(engine.settings.declinedBootDiskChange, "valentine")

        // Choosing again (the app clears the marker when a theme is picked) asks again.
        boot.succeeds = true
        engine.update {
            $0.themeID = "valentine"
            $0.declinedBootDiskChange = nil
        }
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 3)
        XCTAssertEqual(engine.journal["volume:boot"]?.themeID, "valentine")

        let report = engine.restoreAllNow()
        XCTAssertEqual(report.pending, 0)
        XCTAssertNil(boot.calls.last!)
        XCTAssertNil(engine.journal["volume:boot"])
    }

    func testAFailedRedrawIsRetried() {
        let engine = makeEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        let album = folder("Music/Album")
        XCTAssertEqual(engine.journal[album.path]?.appearance, .light)

        // Setting the dark icon fails: the light icon is still there, and the journal says so.
        setter.failing = [album]
        engine.setSystemAppearance(.dark)
        engine.applyAllNow()
        XCTAssertEqual(engine.journal[album.path]?.appearance, .light)
        XCTAssertTrue(iconPath(album).contains("/halloween/light/"))

        // The next scan tries again.
        setter.failing = []
        engine.applyAllNow()
        XCTAssertEqual(engine.journal[album.path]?.appearance, .dark)
        XCTAssertTrue(iconPath(album).contains("/halloween/dark/"), iconPath(album))
    }

    func testAStartupDiskIconLostOutsideHyperIconIsPutBackOnTheNextScan() {
        let boot = FakeBootDisk()
        let engine = makeEngine(system: SystemPlaces(bootDisk: boot))
        engine.update {
            $0.themeID = "harvest"
            $0.themeBootDisk = true
        }
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 1)

        // A macOS update drops the icon; the journal still says harvest is applied.
        boot.current = nil
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 2)
        XCTAssertTrue(boot.hasCustomIcon())
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 2, "no new prompt once it is back")
    }

    func testAScanOvertakenByAnAppearanceSwitchLeavesTheStartupDiskAlone() {
        let boot = FakeBootDisk()
        let volumes = FakeVolumes()
        let engine = makeEngine(system: SystemPlaces(volumes: volumes, bootDisk: boot))
        engine.update {
            $0.themeID = "pickleball"
            $0.themeBootDisk = true
        }
        // macOS switches to dark while the scan is finishing up.
        volumes.onMounted = { [weak engine] in
            engine?.setSystemAppearance(.dark)
            volumes.onMounted = nil
        }
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 0, "the stale light scan must not set the startup disk")

        // The scan queued by the switch sets it, in dark.
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 1)
        XCTAssertTrue(boot.calls[0]?.path.hasSuffix("/pickleball/dark/places/boot-disk.png") == true, boot.calls.first??.path ?? "")
    }

    func testBootDiskKeepsItsVersionWhenTheAppearanceChanges() {
        let boot = FakeBootDisk()
        let engine = makeEngine(system: SystemPlaces(bootDisk: boot))
        engine.update {
            $0.themeID = "harvest"
            $0.themeBootDisk = true
        }
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 1)
        XCTAssertTrue(boot.calls[0]?.path.hasSuffix("/harvest/places/boot-disk.png") == true)

        // Switching to dark redraws folders but never asks for the password.
        engine.setSystemAppearance(.dark)
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 1)
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/harvest/dark/"))

        // A new theme is applied in the current appearance.
        engine.update { $0.themeID = "pickleball" }
        engine.applyAllNow()
        XCTAssertEqual(boot.calls.count, 2)
        XCTAssertTrue(boot.calls[1]?.path.hasSuffix("/pickleball/dark/places/boot-disk.png") == true, boot.calls[1]?.path ?? "")
        XCTAssertEqual(engine.journal["volume:boot"]?.appearance, .dark)
    }

    func testOlderJournalAndSettingsStillLoad() throws {
        let support = root.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let line = #"{"set":{"path":"/tmp/x","category":"git","themeID":"halloween","gitExclude":false,"color":"red","date":0}}"#
        try Data((line + "\n").utf8).write(to: support.appendingPathComponent("journal.jsonl"))
        try Data(#"{"themeID":"halloween","paused":false}"#.utf8).write(to: support.appendingPathComponent("settings.json"))
        let engine = makeEngine()
        XCTAssertEqual(engine.journal["/tmp/x"]?.category, .git)
        XCTAssertNil(engine.journal["/tmp/x"]?.place)
        XCTAssertTrue(engine.settings.themeFavorites)
        XCTAssertFalse(engine.settings.themeBootDisk)
        XCTAssertNil(engine.journal["/tmp/x"]?.appearance)
        XCTAssertEqual(engine.settings.appearance, .system)
        XCTAssertFalse(engine.settings.pickleballFlair)
        XCTAssertNil(engine.journal["/tmp/x"]?.flair)
        XCTAssertEqual(engine.settings.iCloudFolders, .thisMac)
        XCTAssertEqual(engine.settings.iCloudAppearance, .light)
        XCTAssertNil(engine.journal["/tmp/x"]?.synced)
        XCTAssertNotNil(engine.settings.deviceID)
    }

    // MARK: iCloud folders

    /// Desktop and Documents are synced by iCloud in these tests; everything else is local.
    private func makeSyncedEngine(support: String = "support", deviceName: String = "Mac A") -> Engine {
        let synced = FakeSyncedFolders()
        let engine = makeEngine(system: SystemPlaces(synced: synced), support: support, deviceName: deviceName)
        synced.roots = [folder("Desktop"), folder("Documents")]
        return engine
    }

    private func owner(_ folder: URL) -> SyncOwner? { SyncOwner.read(from: folder) }

    func testSyncOwnerMarkersRoundTripAndTheNewestClaimWins() {
        let owner = SyncOwner(deviceID: "B", claim: 200, deviceName: "Mac | B")
        XCTAssertEqual(SyncOwner(value: owner.value), owner)
        XCTAssertNil(SyncOwner(value: "garbage"))
        XCTAssertTrue(owner.outranks(deviceID: "A", claim: 100))
        XCTAssertTrue(owner.outranks(deviceID: "A", claim: nil))
        XCTAssertFalse(owner.outranks(deviceID: "A", claim: 300))
        XCTAssertFalse(owner.outranks(deviceID: "B", claim: nil))
        // A tie goes to the smaller device ID, so two Macs that start at once agree.
        XCTAssertTrue(owner.outranks(deviceID: "C", claim: 200))
        XCTAssertFalse(owner.outranks(deviceID: "A", claim: 200))
    }

    func testICloudFoldersKeepOneVersionAndCarryThisMacsMarker() {
        let engine = makeSyncedEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        let shots = folder("Desktop/shots")
        XCTAssertTrue(iconPath(shots).contains("/halloween/light/"), iconPath(shots))
        XCTAssertEqual(owner(shots)?.deviceID, engine.settings.deviceID)
        XCTAssertEqual(owner(shots)?.deviceName, "Mac A")
        XCTAssertEqual(owner(folder("Desktop"))?.deviceID, engine.settings.deviceID)
        XCTAssertNil(owner(folder("Projects/api")))
        XCTAssertEqual(engine.journal[shots.path]?.synced, true)
        XCTAssertNil(engine.journal[folder("Projects/api").path]?.synced)
        XCTAssertNotNil(engine.settings.iCloudClaim)

        // Dark mode redraws local folders only: synced ones would be uploaded to every Mac on every switch.
        XCTAssertTrue(engine.setSystemAppearance(.dark))
        engine.applyAllNow()
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/halloween/dark/"))
        XCTAssertTrue(iconPath(shots).contains("/halloween/light/"), iconPath(shots))
        XCTAssertTrue(iconPath(folder("Desktop")).hasSuffix("/halloween/places/desktop.png"), iconPath(folder("Desktop")))
        XCTAssertEqual(setter.setCounts[shots], 1)

        // The version for iCloud folders is its own setting.
        engine.update { $0.iCloudAppearance = .dark }
        engine.applyAllNow()
        XCTAssertTrue(iconPath(shots).contains("/halloween/dark/"), iconPath(shots))

        // Restoring removes the marker too.
        engine.restoreAllNow(deep: true)
        XCTAssertNil(owner(shots))
        XCTAssertEqual(iconFiles(), [])
    }

    func testAnIconStillComingDownFromICloudIsNotWrittenAgain() throws {
        let engine = makeSyncedEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        let shots = folder("Desktop/shots")
        try FileManager.default.removeItem(at: shots.appendingPathComponent(iconFileName))
        engine.applyAllNow()
        XCTAssertEqual(setter.setCounts[shots], 1)
        // A local folder that lost its icon gets it back as before.
        let api = folder("Projects/api")
        try FileManager.default.removeItem(at: api.appendingPathComponent(iconFileName))
        engine.applyAllNow()
        XCTAssertEqual(setter.setCounts[api], 2)
    }

    func testASecondMacLeavesICloudFoldersToTheFirst() {
        let macA = makeSyncedEngine()
        macA.update { $0.themeID = "halloween" }
        macA.applyAllNow()
        let shots = folder("Desktop/shots")
        let markerA = owner(shots)

        let macB = makeSyncedEngine(support: "support-b", deviceName: "Mac B")
        XCTAssertNotEqual(macB.settings.deviceID, macA.settings.deviceID)
        macB.update { $0.themeID = "synthwave-84" }
        macB.applyAllNow()
        XCTAssertEqual(macB.settings.iCloudFolders, .otherMac)
        XCTAssertEqual(macB.settings.iCloudOwnerName, "Mac A")
        XCTAssertTrue(iconPath(shots).contains("/halloween/"), iconPath(shots))
        XCTAssertTrue(iconPath(folder("Desktop")).contains("/halloween/"))
        XCTAssertEqual(owner(shots), markerA)
        XCTAssertEqual(setter.setCounts[shots], 1)
        XCTAssertNil(macB.journal[shots.path])
        // Its local folders are still themed.
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/synthwave-84/"))

        // Changes reported by the watcher (such as iCloud bringing down Mac A's icons) don't make it write either.
        macB.handleChanges(in: [shots.path, folder("Desktop").path])
        let done = expectation(description: "queued scan")
        // Runs on the engine's queue after the watcher's changes.
        macB.applyAll { _ in done.fulfill() }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(setter.setCounts[shots], 1)

        // Restoring on Mac B leaves Mac A's icons on the synced folders.
        macB.restoreAllNow(deep: true)
        XCTAssertTrue(iconPath(shots).contains("/halloween/"))
        XCTAssertEqual(owner(shots), markerA)
    }

    func testTakingOverMovesICloudFoldersToThisMac() {
        let macA = makeSyncedEngine()
        macA.update {
            $0.themeID = "halloween"
            $0.iCloudClaim = 1000
        }
        macA.applyAllNow()
        let macB = makeSyncedEngine(support: "support-b", deviceName: "Mac B")
        macB.update { $0.themeID = "synthwave-84" }
        macB.applyAllNow()
        XCTAssertEqual(macB.settings.iCloudFolders, .otherMac)

        macB.takeOverICloudFolders()
        macB.applyAllNow()
        let shots = folder("Desktop/shots")
        XCTAssertEqual(macB.settings.iCloudFolders, .thisMac)
        XCTAssertTrue(iconPath(shots).contains("/synthwave-84/"), iconPath(shots))
        XCTAssertEqual(owner(shots)?.deviceName, "Mac B")
        XCTAssertEqual(macB.journal[shots.path]?.synced, true)

        // Mac A sees the newer claim, hands over and forgets its own entries without touching Mac B's icons.
        macA.applyAllNow()
        XCTAssertEqual(macA.settings.iCloudFolders, .otherMac)
        XCTAssertEqual(macA.settings.iCloudOwnerName, "Mac B")
        XCTAssertNil(macA.journal[shots.path])
        XCTAssertTrue(iconPath(shots).contains("/synthwave-84/"))
        XCTAssertEqual(owner(shots)?.deviceName, "Mac B")
    }

    func testFoldersThemedBeforeTheyWereSyncedGetAMarkerWithoutBeingRedrawn() {
        let synced = FakeSyncedFolders()
        let engine = makeEngine(system: SystemPlaces(synced: synced))
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        let shots = folder("Desktop/shots")
        XCTAssertNil(owner(shots))
        XCTAssertNil(engine.journal[shots.path]?.synced)

        // iCloud Desktop & Documents is turned on (or HyperIcon is updated to a version with markers).
        synced.roots = [folder("Desktop"), folder("Documents")]
        engine.applyAllNow()
        XCTAssertEqual(owner(shots)?.deviceID, engine.settings.deviceID)
        XCTAssertEqual(owner(folder("Desktop"))?.deviceID, engine.settings.deviceID)
        XCTAssertEqual(engine.journal[shots.path]?.synced, true)
        XCTAssertEqual(setter.setCounts[shots], 1)
    }

    func testTakingOverBeatsAClaimFromAMacWhoseClockRunsAhead() {
        let macA = makeSyncedEngine()
        let future = Date().timeIntervalSince1970 + 86_400 * 365
        macA.update {
            $0.themeID = "halloween"
            $0.iCloudClaim = future
        }
        macA.applyAllNow()
        let macB = makeSyncedEngine(support: "support-b", deviceName: "Mac B")
        macB.update { $0.themeID = "synthwave-84" }
        macB.applyAllNow()
        XCTAssertEqual(macB.settings.iCloudFolders, .otherMac)

        macB.takeOverICloudFolders()
        XCTAssertGreaterThan(macB.settings.iCloudClaim ?? 0, future)
        macB.applyAllNow()
        let shots = folder("Desktop/shots")
        XCTAssertEqual(macB.settings.iCloudFolders, .thisMac)
        XCTAssertEqual(owner(shots)?.deviceName, "Mac B")
        XCTAssertTrue(iconPath(shots).contains("/synthwave-84/"), iconPath(shots))
    }

    func testTheOwnerNameFollowsAThirdMacThatTakesOver() {
        let macA = makeSyncedEngine()
        macA.update {
            $0.themeID = "halloween"
            $0.iCloudClaim = 1000
        }
        macA.applyAllNow()
        let macB = makeSyncedEngine(support: "support-b", deviceName: "Mac B")
        macB.update { $0.themeID = "halloween" }
        macB.applyAllNow()
        XCTAssertEqual(macB.settings.iCloudOwnerName, "Mac A")

        let macC = makeSyncedEngine(support: "support-c", deviceName: "Mac C")
        macC.update { $0.themeID = "valentine" }
        macC.takeOverICloudFolders()
        macC.applyAllNow()
        XCTAssertEqual(owner(folder("Desktop/shots"))?.deviceName, "Mac C")

        macB.applyAllNow()
        XCTAssertEqual(macB.settings.iCloudFolders, .otherMac)
        XCTAssertEqual(macB.settings.iCloudOwnerName, "Mac C")
        XCTAssertEqual(owner(folder("Desktop/shots"))?.deviceName, "Mac C")
    }

    func testRestoreLeavesAnotherMacsIconEvenOnAnOlderJournalEntry() {
        let engine = makeEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        let shots = folder("Desktop/shots")
        XCTAssertNil(engine.journal[shots.path]?.synced)
        // Another Mac has since themed it through iCloud.
        let other = SyncOwner(deviceID: "other-mac", claim: 5, deviceName: "Mac Z")
        Xattr.set(ownerAttribute, value: other.value, on: shots)
        engine.restoreAllNow(deep: true)
        XCTAssertNotEqual(iconPath(shots), "")
        XCTAssertEqual(owner(shots), other)
        XCTAssertNil(engine.journal[shots.path])
        XCTAssertEqual(iconPath(folder("Projects/api")), "")
    }

    func testTurningICloudFoldersOffRestoresThemAndKeepsLocalOnes() {
        let engine = makeSyncedEngine()
        engine.update { $0.themeID = "halloween" }
        engine.applyAllNow()
        engine.update { $0.iCloudFolders = .off }
        engine.applyAllNow()
        let shots = folder("Desktop/shots")
        XCTAssertEqual(iconPath(shots), "")
        XCTAssertNil(owner(shots))
        XCTAssertEqual(iconPath(folder("Desktop")), "")
        XCTAssertNil(engine.journal[shots.path])
        XCTAssertTrue(iconPath(folder("Projects/api")).contains("/halloween/"))
    }

    /// Exercises the real Finder icon API. Skipped where the machine cannot set icons (some headless CI hosts).
    func testRealFinderIconRoundTrip() throws {
        let engine = makeEngine(iconSetter: WorkspaceIconSetter())
        engine.update { $0.themeID = "synthwave-84" }
        engine.applyAllNow()
        let icon = folder("Projects/api").appendingPathComponent(iconFileName)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: icon.path), "NSWorkspace could not set icons on this host")
        XCTAssertGreaterThan(engine.journal.count, 0)
        engine.restoreAllNow()
        XCTAssertEqual(iconFiles(), [])
        XCTAssertEqual(engine.journal.count, 0)
    }
}
