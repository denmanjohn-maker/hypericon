import Foundation

public struct Theme: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let group: String
    public let summary: String
    public let accent: String
    public let directory: URL
    /// Theme folders (the bundled one and the user's) whose `_base` holds the plain folders drawn under the
    /// artwork. A theme in the user's folder uses the bundled `_base`.
    public internal(set) var baseDirectories: [URL] = []

    /// The first of `names` (paths relative to `root`) that exists, looking in the `dark/` subfolder first for
    /// the dark appearance. A theme without dark artwork, or missing one file of it, uses its light file instead.
    private static func find(_ names: [String], in root: URL, appearance: Appearance) -> URL? {
        let fm = FileManager.default
        let roots = appearance == .dark ? [root.appendingPathComponent("dark", isDirectory: true), root] : [root]
        for name in names {
            for base in roots {
                let url = base.appendingPathComponent(name)
                if fm.fileExists(atPath: url.path) { return url }
            }
        }
        return nil
    }

    /// The icon for `category`, falling back to the theme's generic folder.
    public func iconURL(for category: FolderCategory, appearance: Appearance = .light) -> URL? {
        Self.find(["\(category.rawValue).png", "\(FolderCategory.folder.rawValue).png"], in: directory, appearance: appearance)
    }

    /// Standalone artwork for a favorite folder, the home folder or a disk, from the theme's `places/` folder.
    /// Unlike folder artwork it is used as the whole icon, and there is no fallback to folder artwork: a theme
    /// without it leaves that place alone.
    ///
    /// With `flair`, the home folder and disks use the theme's Pickleball flair from its `flair/` folder instead,
    /// when the theme has it, and its usual place artwork otherwise.
    public func placeIconURL(for place: Place, appearance: Appearance = .light, flair: Bool = false) -> URL? {
        if flair, place.hasFlair, let url = Self.find(["flair/\(place.rawValue).png"], in: directory, appearance: appearance) {
            return url
        }
        return Self.find(["places/\(place.rawValue).png"], in: directory, appearance: appearance)
    }

    public var previewURL: URL { previewURL(for: .light) }

    public func previewURL(for appearance: Appearance) -> URL {
        let dark = directory.appendingPathComponent("preview-dark.png")
        if appearance == .dark, FileManager.default.fileExists(atPath: dark.path) { return dark }
        return directory.appendingPathComponent("preview.png")
    }

    /// The plain folder drawn under every theme's artwork, from the `_base` directory next to the themes.
    public func baseFolderURL(for color: FolderColor, appearance: Appearance = .light) -> URL? {
        let roots = [directory.deletingLastPathComponent()] + baseDirectories
        for root in roots {
            let base = root.appendingPathComponent("_base", isDirectory: true)
            guard FileManager.default.fileExists(atPath: base.path) else { continue }
            if let url = Self.find(["\(color.rawValue).png", "\(FolderColor.blue.rawValue).png"], in: base, appearance: appearance) {
                return url
            }
        }
        return nil
    }
}

public struct ThemeStore: Sendable {
    public static let groupOrder = ["Holidays", "Sci-Fi", "80s", "Computer Retro", "OS Classics", "Sports"]

    public let directories: [URL]

    public init(directories: [URL]) {
        self.directories = directories
    }

    private struct Manifest: Decodable {
        let id: String
        let name: String
        let group: String?
        let description: String?
        let accent: String?
    }

    /// Every valid theme found, grouped in a stable order. Later directories override earlier ones by id.
    public func load() -> [Theme] {
        let fm = FileManager.default
        var byID: [String: Theme] = [:]
        for root in directories {
            let children = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            for dir in children {
                guard let data = try? Data(contentsOf: dir.appendingPathComponent("theme.json")),
                      let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
                      fm.fileExists(atPath: dir.appendingPathComponent("folder.png").path) else { continue }
                byID[manifest.id] = Theme(id: manifest.id, name: manifest.name, group: manifest.group ?? "Custom",
                                          summary: manifest.description ?? "", accent: manifest.accent ?? "#888888", directory: dir,
                                          baseDirectories: directories)
            }
        }
        func rank(_ group: String) -> Int { Self.groupOrder.firstIndex(of: group) ?? Self.groupOrder.count }
        return byID.values.sorted { (rank($0.group), $0.group, $0.name) < (rank($1.group), $1.group, $1.name) }
    }
}
