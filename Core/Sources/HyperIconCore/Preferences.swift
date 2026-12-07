import Foundation

/// Where HyperIcon keeps its state. Nothing is stored outside this directory except the icons themselves.
public struct AppPaths: Sendable {
    public let base: URL

    public init(base: URL? = nil) {
        self.base = base ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HyperIcon", isDirectory: true)
    }

    public var journal: URL { base.appendingPathComponent("journal.jsonl") }
    public var backups: URL { base.appendingPathComponent("Backups", isDirectory: true) }
    public var settings: URL { base.appendingPathComponent("settings.json") }
    public var rules: URL { base.appendingPathComponent("rules.json") }
    public var userThemes: URL { base.appendingPathComponent("Themes", isDirectory: true) }
    /// Finished icons (folder plus artwork), rebuilt on demand.
    public var cache: URL { base.appendingPathComponent("Cache", isDirectory: true) }

    public func ensure() {
        for dir in [base, backups, userThemes] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}

public struct Preferences: Codable, Equatable, Sendable {
    /// The active theme, or nil until the user picks one. Nothing is changed before that.
    public var themeID: String?
    public var paused = false
    /// How many folder levels below the home folder are themed.
    public var maxDepth = 4
    /// Replace icons the user set by hand (they are backed up and put back on restore).
    public var overrideCustomIcons = false
    public var preferGit = false
    /// Draw each folder in the colour of its Finder tag. When off, every folder is blue.
    public var matchTagColor = true
    /// Absolute paths that are never themed, along with everything inside them.
    public var excludedPaths: [String] = []
    /// Give Desktop, Documents, Downloads, Pictures, Music, Movies and Applications the theme's own artwork.
    public var themeFavorites = true
    /// Give the home folder the theme's own artwork.
    public var themeHome = true
    /// Theme external, USB and other non-startup disks.
    public var themeExternalDisks = true
    /// Theme network shares. Off by default: the icon is saved on the server, where others may see it.
    public var themeNetworkDisks = false
    /// Theme the startup disk. Off by default: it asks for an administrator password.
    public var themeBootDisk = false
    /// The startup-disk change ("off" or a theme ID) whose password prompt was cancelled. It is not asked
    /// again, even after a relaunch, until the user picks another theme or turns the setting back on.
    public var declinedBootDiskChange: String?
    /// Which version of the theme's artwork to use. `.system` follows macOS light and dark mode.
    public var appearance: AppearancePreference = .system
    /// Pickleball flair: the home folder and disks get a heart-shaped pickleball, a court, crossed paddles and a
    /// flaming ball, drawn in the current theme's style.
    public var pickleballFlair = false
    /// Restart Finder once a newly picked theme has been applied, so Finder stops showing the old, cached icons.
    public var restartFinderAfterThemeChange = true
    /// How opaque the plain folder drawn under each theme's artwork is, in percent. 0 hides it and shows only
    /// the artwork; 100 is a solid folder.
    public var folderOpacity = 100
    /// Which Mac themes folders that iCloud syncs (Desktop and Documents with iCloud's "Desktop & Documents
    /// Folders"). Only one Mac does, so two Macs never fight over the same folders.
    public var iCloudFolders: ICloudFolderMode = .thisMac
    /// The Mac that themes iCloud folders, when it is another one.
    public var iCloudOwnerName: String?
    /// When this Mac started theming iCloud folders (seconds since 1970), or nil if it has not. The newest claim
    /// wins, which is how "Take over" works.
    public var iCloudClaim: Double?
    /// The version iCloud folders are drawn in. A synced folder holds one icon for every Mac, so it does not
    /// follow light and dark mode; that would upload every folder twice a day.
    public var iCloudAppearance: Appearance = .light
    /// A random ID for this Mac, made on first launch. Marks the iCloud folders this Mac themed.
    public var deviceID: String?

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        themeID = try c.decodeIfPresent(String.self, forKey: .themeID)
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        maxDepth = try c.decodeIfPresent(Int.self, forKey: .maxDepth) ?? 4
        overrideCustomIcons = try c.decodeIfPresent(Bool.self, forKey: .overrideCustomIcons) ?? false
        preferGit = try c.decodeIfPresent(Bool.self, forKey: .preferGit) ?? false
        matchTagColor = try c.decodeIfPresent(Bool.self, forKey: .matchTagColor) ?? true
        excludedPaths = try c.decodeIfPresent([String].self, forKey: .excludedPaths) ?? []
        themeFavorites = try c.decodeIfPresent(Bool.self, forKey: .themeFavorites) ?? true
        themeHome = try c.decodeIfPresent(Bool.self, forKey: .themeHome) ?? true
        themeExternalDisks = try c.decodeIfPresent(Bool.self, forKey: .themeExternalDisks) ?? true
        themeNetworkDisks = try c.decodeIfPresent(Bool.self, forKey: .themeNetworkDisks) ?? false
        themeBootDisk = try c.decodeIfPresent(Bool.self, forKey: .themeBootDisk) ?? false
        declinedBootDiskChange = try c.decodeIfPresent(String.self, forKey: .declinedBootDiskChange)
        appearance = (try? c.decodeIfPresent(AppearancePreference.self, forKey: .appearance)) ?? .system
        pickleballFlair = try c.decodeIfPresent(Bool.self, forKey: .pickleballFlair) ?? false
        restartFinderAfterThemeChange = try c.decodeIfPresent(Bool.self, forKey: .restartFinderAfterThemeChange) ?? true
        folderOpacity = min(100, max(0, try c.decodeIfPresent(Int.self, forKey: .folderOpacity) ?? 100))
        iCloudFolders = (try? c.decodeIfPresent(ICloudFolderMode.self, forKey: .iCloudFolders)) ?? .thisMac
        iCloudOwnerName = try c.decodeIfPresent(String.self, forKey: .iCloudOwnerName)
        iCloudClaim = try c.decodeIfPresent(Double.self, forKey: .iCloudClaim)
        iCloudAppearance = (try? c.decodeIfPresent(Appearance.self, forKey: .iCloudAppearance)) ?? .light
        deviceID = try c.decodeIfPresent(String.self, forKey: .deviceID)
    }

    public static func load(from url: URL) -> Preferences {
        guard let data = try? Data(contentsOf: url), let settings = try? JSONDecoder().decode(Preferences.self, from: data) else {
            return Preferences()
        }
        return settings
    }

    public func save(to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
