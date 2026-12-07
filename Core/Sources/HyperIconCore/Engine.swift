import Foundation

public struct EngineStatus: Equatable, Sendable {
    public enum Activity: String, Sendable { case idle, scanning, restoring }
    public var activity: Activity = .idle
    public var themedFolders = 0
    public var lastScan: Date?
}

public struct RestoreReport: Equatable, Sendable {
    public var restored = 0
    public var missing = 0
    /// Disks that could not be put back yet: unplugged (they are restored when connected again), or the
    /// startup disk when the password prompt was cancelled.
    public var pending = 0
}

/// Applies the active theme to eligible folders, favorites, the home folder and disks, and can undo
/// everything it has done.
/// All work happens on one serial queue; public methods are safe to call from any thread.
public final class Engine {
    public let paths: AppPaths
    public let home: URL
    public let journal: Journal
    public var onStatus: ((EngineStatus) -> Void)?

    private let themeStore: ThemeStore
    private let setter: IconSetter
    private let system: SystemPlaces
    /// Disks whose icon could not be set (for example a read-only network share), by UUID, with the settings
    /// generation they failed in. They are not tried again until settings change or a disk is mounted.
    private var failedVolumes: [String: Int] = [:]
    private let queue = DispatchQueue(label: "com.hypericon.engine", qos: .utility)
    private let stateLock = NSLock()
    private var _settings: Preferences
    private var _status = EngineStatus()
    private var _systemAppearance: Appearance = .light
    private var generation = 0
    /// This Mac's name, written on the iCloud folders it themes so other Macs can say who themes them.
    private let deviceName: String

    /// Home-level folders whose purpose is fixed regardless of what is in them.
    private static let wellKnown: [String: FolderCategory] = [
        "Documents": .documents, "Pictures": .images, "Music": .music, "Movies": .video,
    ]

    public init(paths: AppPaths = AppPaths(), themeStore: ThemeStore, setter: IconSetter = WorkspaceIconSetter(),
                home: URL = FileManager.default.homeDirectoryForCurrentUser, system: SystemPlaces = .none,
                deviceName: String? = nil) {
        self.paths = paths
        self.home = home.canonicalFolder
        self.themeStore = themeStore
        self.setter = setter
        self.system = system
        self.deviceName = deviceName ?? Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        paths.ensure()
        journal = Journal(url: paths.journal)
        // Finished icons are cheap to rebuild; start clean so edited themes are picked up.
        try? FileManager.default.removeItem(at: paths.cache)
        _settings = Preferences.load(from: paths.settings)
        _status.themedFolders = journal.count
        if _settings.deviceID == nil {
            _settings.deviceID = UUID().uuidString
            _settings.save(to: paths.settings)
        }
    }

    // MARK: state

    public var settings: Preferences {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _settings
    }

    public var status: EngineStatus {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _status
    }

    public var themes: [Theme] { themeStore.load() }

    /// Saves new settings. Call `applyAll()` afterwards if they change what should be themed.
    public func update(_ change: (inout Preferences) -> Void) {
        stateLock.lock()
        change(&_settings)
        let snapshot = _settings
        generation += 1
        stateLock.unlock()
        snapshot.save(to: paths.settings)
    }

    /// Saves a change HyperIcon makes on its own, without counting as a settings change (which would stop a
    /// scan in progress and retry disks that failed).
    private func record(_ change: (inout Preferences) -> Void) {
        stateLock.lock()
        change(&_settings)
        let snapshot = _settings
        stateLock.unlock()
        snapshot.save(to: paths.settings)
    }

    private func setStatus(_ change: (inout EngineStatus) -> Void) {
        stateLock.lock()
        change(&_status)
        _status.themedFolders = journal.count
        let snapshot = _status
        stateLock.unlock()
        onStatus?(snapshot)
    }

    /// Whether macOS is in light or dark mode. Set by the app; the engine itself does not look.
    public var systemAppearance: Appearance {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _systemAppearance
    }

    /// The appearance icons are drawn in right now: the user's choice, or macOS's when they follow the system.
    public var appearance: Appearance {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _settings.appearance.resolve(system: _systemAppearance)
    }

    /// Tells the engine macOS switched between light and dark mode. Returns true if that changes the icons'
    /// appearance, in which case call `applyAll()` to redraw them. Like a settings change, it stops a scan in
    /// progress so it does not finish in the old appearance.
    @discardableResult
    public func setSystemAppearance(_ value: Appearance) -> Bool {
        stateLock.lock()
        let before = _settings.appearance.resolve(system: _systemAppearance)
        _systemAppearance = value
        let changed = _settings.appearance.resolve(system: value) != before
        if changed { generation += 1 }
        stateLock.unlock()
        return changed
    }

    private var currentGeneration: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return generation
    }

    private struct Context {
        let settings: Preferences
        let theme: Theme
        let appearance: Appearance
        /// The settings generation this context was made in. Work for an older generation is stale: settings or the
        /// appearance changed since, and a newer scan is queued.
        let generation: Int
        let classifier: Classifier
        let scanner: FolderScanner

        /// False once settings or the appearance changed after this context was made.
        func isCurrent(_ engine: Engine) -> Bool { engine.currentGeneration == generation }
    }

    private func makeContext() -> Context? {
        // Settings, appearance and generation are read together, so a switch that lands while the context is being
        // made can't give old settings a new generation (which would stop the switch from cancelling this work).
        stateLock.lock()
        let settings = _settings
        let appearance = settings.appearance.resolve(system: _systemAppearance)
        let generation = self.generation
        stateLock.unlock()
        guard !settings.paused, let id = settings.themeID, let theme = themes.first(where: { $0.id == id }) else { return nil }
        let rules = RuleSet.load(overridesAt: paths.rules)
        return Context(settings: settings, theme: theme, appearance: appearance, generation: generation,
                       classifier: Classifier(rules: rules, preferGit: settings.preferGit),
                       scanner: FolderScanner(home: home, maxDepth: settings.maxDepth, skipNames: Set(rules.skipNames),
                                        excludedPaths: settings.excludedPaths))
    }

    // MARK: applying

    /// Scans the home folder and themes every eligible folder. Returns immediately; work continues in the background.
    public func applyAll() {
        queue.async { self.applyAllNow() }
    }

    /// Like `applyAll()`, then calls `completion` on the engine's queue with whether the scan finished. It is false
    /// when nothing is themed (paused or no theme) or when a newer settings change stopped the scan.
    public func applyAll(then completion: @escaping (Bool) -> Void) {
        queue.async { completion(self.applyAllNow()) }
    }

    /// Synchronous variant of `applyAll()`, used by the command line and tests. Returns whether the scan finished
    /// (see `applyAll(then:)`).
    @discardableResult
    public func applyAllNow() -> Bool {
        guard let context = makeContext() else {
            // Paused or no theme: nothing is themed, but unplugged disks waiting to be restored still are.
            syncDisks(context: nil, includeBootDisk: false)
            return false
        }
        let started = context.generation
        setStatus { $0.activity = .scanning }
        system.synced?.refresh()
        checkICloudOwner()
        var seen = Set<String>()
        var processed = 0
        context.scanner.walk { folder in
            self.apply(to: folder, context: context)
            // A synced folder this Mac leaves alone is out of scope, so its icon is not kept up by this Mac.
            if !self.isSynced(folder) || self.themesICloudFolders { seen.insert(folder.path) }
            processed += 1
            if processed % 50 == 0 { self.setStatus { _ in } }
            return self.currentGeneration == started
        }
        applyFixedPlaces(context: context, seen: &seen)
        let finished = currentGeneration == started
        if finished {
            // Folders that were deleted or moved no longer need an entry; folders that fell out of scope get their icon back.
            // Disks are handled by `syncDisks`, because an unplugged disk is not gone.
            let iCloudFoldersElsewhere = settings.iCloudFolders == .otherMac
            for entry in journal.all where entry.volumeUUID == nil && entry.place != .bootDisk {
                if iCloudFoldersElsewhere, entry.synced == true || isSynced(URL(fileURLWithPath: entry.path, isDirectory: true)) {
                    // Another Mac themes iCloud folders now; the icon there is its icon, so only forget ours.
                    journal.remove(entry.path)
                } else if !seen.contains(entry.path) {
                    restore(entry)
                }
            }
            syncDisks(context: context, includeBootDisk: true)
        }
        setStatus {
            $0.activity = .idle
            $0.lastScan = Date()
        }
        return finished
    }

    /// Themes disks that were just connected and restores ones that were waiting to be. Call when a disk is mounted.
    public func handleVolumesChanged() {
        queue.async {
            // A disk that was just plugged in (or plugged in again) gets a fresh try.
            self.failedVolumes.removeAll()
            self.syncDisks(context: self.makeContext(), includeBootDisk: false)
            self.setStatus { _ in }
        }
    }

    /// Re-evaluates folders reported by the file-system watcher, plus any new subfolders inside them.
    public func handleChanges(in changedPaths: [String]) {
        queue.async {
            guard let context = self.makeContext() else { return }
            var candidates = Set<String>()
            for path in changedPaths {
                let url = URL(fileURLWithPath: path, isDirectory: true).canonicalFolder
                // The changed item itself (a folder whose tag colour changed) and the folder it is in
                // (whose contents changed).
                candidates.insert(url.path)
                candidates.insert(url.deletingLastPathComponent().path)
                let children = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                for child in children.prefix(500) where self.journal[child.path] == nil {
                    candidates.insert(child.path)
                }
            }
            var changed = false
            for path in candidates.sorted() {
                let url = URL(fileURLWithPath: path, isDirectory: true)
                guard context.scanner.isEligible(url) else { continue }
                if self.apply(to: url, context: context) { changed = true }
            }
            if changed { self.setStatus { _ in } }
        }
    }

    private func resolveCategory(for folder: URL, context: Context) -> FolderCategory {
        if folder.deletingLastPathComponent().path == home.path, let fixed = Self.wellKnown[folder.lastPathComponent] {
            return fixed
        }
        return context.classifier.classify(folder)
    }

    /// A favorite folder directly in the home folder, when favorites are themed.
    private func favoritePlace(for folder: URL, context: Context) -> Place? {
        guard context.settings.themeFavorites, folder.deletingLastPathComponent().path == home.path else { return nil }
        return Place.homeFolders[folder.lastPathComponent]
    }

    /// Returns true if the folder's icon was changed.
    @discardableResult
    private func apply(to folder: URL, context: Context) -> Bool {
        let synced = isSynced(folder)
        if synced {
            // Only one Mac themes folders iCloud syncs, so two Macs never write the same folder.
            guard themesICloudFolders, !yieldICloudFolders(to: SyncOwner.read(from: folder)) else { return false }
        }
        // A synced folder holds one icon for every Mac, so it keeps one version instead of following light and dark.
        let appearance = synced ? context.settings.iCloudAppearance : context.appearance
        if let place = favoritePlace(for: folder, context: context),
           let icon = context.theme.placeIconURL(for: place, appearance: appearance, flair: context.settings.pickleballFlair) {
            return set({ icon }, on: .folder(folder), category: .folder, place: place, color: nil, context: context,
                       appearance: appearance, synced: synced)
        }
        let category = resolveCategory(for: folder, context: context)
        let color = context.settings.matchTagColor ? FolderColor.of(folder) : .blue
        let opacity = context.settings.folderOpacity
        return set({ self.finishedIcon(for: category, color: color, theme: context.theme, appearance: appearance,
                                       folderOpacity: opacity) }, on: .folder(folder),
                   category: category, place: nil, color: color, context: context, appearance: appearance, synced: synced)
    }

    // MARK: iCloud folders

    private func isSynced(_ folder: URL) -> Bool { system.synced?.isSynced(folder) ?? false }

    /// Whether this Mac themes folders iCloud syncs. Read live, so a hand-over found mid-scan applies at once.
    private var themesICloudFolders: Bool { settings.iCloudFolders == .thisMac }

    private var deviceID: String { settings.deviceID ?? "" }

    /// Leaves iCloud folders to `owner` when it is another Mac with a newer claim. Returns true if this Mac now
    /// leaves them alone. The choice sticks: if that Mac later restores its icons, this one does not take over.
    @discardableResult
    private func yieldICloudFolders(to owner: SyncOwner?) -> Bool {
        let current = settings
        guard current.iCloudFolders == .thisMac, let owner,
              owner.outranks(deviceID: deviceID, claim: current.iCloudClaim) else { return false }
        record {
            $0.iCloudFolders = .otherMac
            $0.iCloudOwnerName = owner.deviceName
            $0.iCloudClaim = nil
        }
        // Lets Settings show the hand-over even when no icon changes (for example during a watcher pass).
        setStatus { _ in }
        return true
    }

    /// The markers on the synced folders in the home folder and the folders directly inside them.
    private func syncedMarkers() -> [SyncOwner] {
        guard let synced = system.synced else { return [] }
        let fm = FileManager.default
        var markers: [SyncOwner] = []
        let top = (try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        for folder in top where synced.isSynced(folder) {
            let inside = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            markers += ([folder] + inside).compactMap(SyncOwner.read(from:))
        }
        return markers
    }

    /// Before a scan, looks at the markers on synced folders: a Mac that joins later yields before it writes
    /// anything, and a Mac that already leaves them to another one keeps the owner's name current.
    private func checkICloudOwner() {
        let current = settings
        switch current.iCloudFolders {
        case .thisMac:
            // The newest claim first, so the name shown is the Mac that themes them now.
            for owner in syncedMarkers().sorted(by: { $0.claim > $1.claim }) where yieldICloudFolders(to: owner) {
                return
            }
        case .otherMac:
            guard let newest = syncedMarkers().filter({ $0.deviceID != deviceID }).max(by: { $0.claim < $1.claim }),
                  newest.deviceName != current.iCloudOwnerName else { return }
            record { $0.iCloudOwnerName = newest.deviceName }
            setStatus { _ in }
        case .off:
            return
        }
    }

    /// Makes this Mac the one that themes iCloud folders, replacing another Mac's icons on them. Call
    /// `applyAll()` afterwards.
    public func takeOverICloudFolders() {
        // Newer than every claim on the folders, even one from a Mac whose clock runs ahead.
        let highest = syncedMarkers().map(\.claim).max() ?? 0
        let claim = max(Date().timeIntervalSince1970.rounded(), highest + 1)
        update {
            $0.iCloudFolders = .thisMac
            $0.iCloudOwnerName = nil
            $0.iCloudClaim = claim
        }
    }

    /// Something that gets an icon: a folder (keyed by its path) or a disk (keyed by its UUID).
    private struct Target {
        let url: URL
        let key: String
        let volumeUUID: String?

        static func folder(_ url: URL) -> Target { Target(url: url, key: url.path, volumeUUID: nil) }
        static func volume(_ volume: MountedVolume) -> Target { Target(url: volume.url, key: volume.journalKey, volumeUUID: volume.uuid) }
    }

    /// Gives `target` an icon, journaling it first. `makeIcon` is only called when the icon needs to change.
    /// Returns true if the icon was changed.
    @discardableResult
    private func set(_ makeIcon: () -> URL?, on target: Target, category: FolderCategory, place: Place?, color: FolderColor?,
                     context: Context, appearance: Appearance? = nil, synced: Bool = false) -> Bool {
        let appearance = appearance ?? context.appearance
        let existing = journal[target.key]
        let wantsFlair = context.settings.pickleballFlair && place?.hasFlair == true
        let hasIcon = setter.hasCustomIcon(target.url)
        let mountPath = target.volumeUUID == nil ? nil : target.url.path
        // On a synced folder, the Mac whose marker is on it (if any). Another Mac's marker means its icon is there now.
        let owner = synced ? SyncOwner.read(from: target.url) : nil
        if let existing, existing.themeID == context.theme.id, existing.category == category, existing.place == place,
           existing.color == color, existing.mountPath == mountPath, existing.pendingRestore != true,
           (existing.appearance ?? .light) == appearance, (existing.flair ?? false) == wantsFlair,
           place != nil || existing.artworkRevision == Self.artworkRevision,
           place != nil || (existing.folderOpacity ?? 100) == context.settings.folderOpacity,
           owner == nil || owner?.deviceID == deviceID {
            // Up to date. A synced folder with this Mac's marker but no icon file is most likely still coming down
            // from iCloud; writing it again would only upload it again.
            if synced, hasIcon, owner == nil || existing.synced != true {
                // Themed before this folder was known to be synced (or before an update added markers): add the
                // marker so other Macs see who themes it, without drawing the icon again.
                var updated = existing
                updated.synced = true
                journal.record(updated)
                markAsThisMacs(target.url)
                return false
            }
            if hasIcon || owner != nil { return false }
        }
        if let uuid = target.volumeUUID {
            if failedVolumes[uuid] == currentGeneration { return false }
            guard FileManager.default.isWritableFile(atPath: target.url.path) else {
                failedVolumes[uuid] = currentGeneration
                return false
            }
        }
        guard let icon = makeIcon() else { return false }

        var entry = existing ?? JournalEntry(path: target.key, category: category, themeID: context.theme.id)
        entry.category = category
        entry.themeID = context.theme.id
        entry.color = color
        entry.place = place
        entry.volumeUUID = target.volumeUUID
        entry.mountPath = mountPath
        entry.pendingRestore = nil
        entry.appearance = appearance
        entry.synced = synced ? true : nil
        entry.artworkRevision = place == nil ? Self.artworkRevision : nil
        entry.flair = wantsFlair ? true : nil
        entry.folderOpacity = place == nil && context.settings.folderOpacity != 100 ? context.settings.folderOpacity : nil
        entry.date = Date()

        if existing == nil, hasIcon, owner == nil, !Xattr.has(appliedAttribute, on: target.url) {
            // The user gave this folder or disk its own icon.
            guard context.settings.overrideCustomIcons else { return false }
            let name = UUID().uuidString + ".tiff"
            guard setter.backUpIcon(of: target.url, to: paths.backups.appendingPathComponent(name)) else { return false }
            entry.backup = name
        }
        if target.volumeUUID == nil, FolderScanner.isGitRepository(target.url), !entry.gitExclude {
            entry.gitExclude = GitExclude.add(to: target.url)
        }

        journal.record(entry)
        guard setter.setIcon(icon, for: target.url) else {
            if var previous = existing {
                // The old icon is still there, so the journal must say so; otherwise later scans would think this
                // target is up to date and never retry. Keep any Git exclude that was just added.
                previous.gitExclude = entry.gitExclude
                journal.record(previous)
            } else {
                undoBookkeeping(entry)
            }
            if let uuid = target.volumeUUID { failedVolumes[uuid] = currentGeneration }
            return false
        }
        Xattr.set(appliedAttribute, value: "\(context.theme.id)/\(place?.rawValue ?? category.rawValue)", on: target.url)
        if synced { markAsThisMacs(target.url) }
        return true
    }

    /// Writes this Mac's marker on a synced folder it just themed, claiming iCloud folders if it had not yet.
    private func markAsThisMacs(_ folder: URL) {
        var claim = settings.iCloudClaim
        if claim == nil {
            let now = Date().timeIntervalSince1970.rounded()
            record { $0.iCloudClaim = now }
            claim = now
        }
        Xattr.set(ownerAttribute, value: SyncOwner(deviceID: deviceID, claim: claim ?? 0, deviceName: deviceName).value, on: folder)
    }

    // MARK: places outside the scan

    /// The home folder and /Applications, which the scanner never visits. Adds the ones that are themed to `seen`.
    private func applyFixedPlaces(context: Context, seen: inout Set<String>) {
        var places: [(URL, Place, Bool)] = [(home, .home, context.settings.themeHome)]
        if let applications = system.applications {
            places.append((applications.canonicalFolder, .applications, context.settings.themeFavorites))
        }
        for (url, place, enabled) in places where enabled && !context.scanner.isExcluded(url.path) {
            guard let icon = context.theme.placeIconURL(for: place, appearance: context.appearance,
                                                        flair: context.settings.pickleballFlair) else { continue }
            // /Applications is only writable by administrators; for anyone else this quietly does nothing.
            set({ icon }, on: .folder(url), category: .folder, place: place, color: nil, context: context)
            if journal[url.path] != nil { seen.insert(url.path) }
        }
    }

    /// The artwork a disk of this kind should get, or nil if it should not be themed.
    private func diskIcon(for place: Place, at url: URL?, context: Context) -> URL? {
        let settings = context.settings
        let enabled: Bool
        switch place {
        case .externalDisk: enabled = settings.themeExternalDisks
        case .networkDisk: enabled = settings.themeNetworkDisks
        case .bootDisk: enabled = settings.themeBootDisk
        default: enabled = false
        }
        if let url, context.scanner.isExcluded(url.canonicalFolder.path) { return nil }
        return enabled ? context.theme.placeIconURL(for: place, appearance: context.appearance, flair: settings.pickleballFlair) : nil
    }

    /// The kinds of disk that are themed in `settings`.
    private static func enabledDiskKinds(_ settings: Preferences) -> Set<Place> {
        var kinds = Set<Place>()
        if settings.themeExternalDisks { kinds.insert(.externalDisk) }
        if settings.themeNetworkDisks { kinds.insert(.networkDisk) }
        return kinds
    }

    /// The kinds of disk HyperIcon has an icon on (or is waiting to restore).
    private var journaledDiskKinds: Set<Place> {
        var kinds = Set<Place>()
        for entry in journal.all where entry.volumeUUID != nil {
            if let place = entry.place, place != .bootDisk {
                kinds.insert(place)
            } else {
                kinds.formUnion([.externalDisk, .networkDisk])
            }
        }
        return kinds
    }

    /// Brings mounted disks in line with the settings. Without a context (paused, or no theme) it only finishes
    /// restoring disks that were unplugged during a restore.
    private func syncDisks(context: Context?, includeBootDisk: Bool) {
        // Disks are only looked at when some kind is themed or HyperIcon still has an icon on one, so macOS
        // does not ask for access to removable and network volumes for nothing.
        let kinds = (context.map { Self.enabledDiskKinds($0.settings) } ?? []).union(journaledDiskKinds)
        if let volumes = system.volumes, !kinds.isEmpty {
            let mounted = volumes.mounted(kinds: kinds)
            let byUUID = Dictionary(mounted.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
            for entry in journal.all {
                guard let uuid = entry.volumeUUID, let volume = byUUID[uuid] else { continue }
                if let context {
                    if diskIcon(for: volume.place, at: volume.url, context: context) == nil { restore(entry) }
                } else if entry.pendingRestore == true {
                    restore(entry)
                }
            }
            if let context {
                for volume in mounted {
                    // Settings or the appearance changed during this scan: leave disks to the scan that follows.
                    guard context.isCurrent(self) else { break }
                    guard let icon = diskIcon(for: volume.place, at: volume.url, context: context) else { continue }
                    set({ icon }, on: .volume(volume), category: .folder, place: volume.place, color: nil, context: context)
                }
            }
        }
        if includeBootDisk, let context { syncBootDisk(context: context) }
    }

    private static let bootDiskKey = "volume:boot"
    /// Bump when the bundled folder artwork is redrawn, so folders themed by an older version get the new icons.
    /// 2: artwork enlarged to fill the folder face.
    static let artworkRevision = 2

    /// Themes or restores the startup disk. Each change asks for a password, so it only happens when the wanted
    /// icon differs from what was applied, and a cancelled prompt is not repeated until settings change.
    private func syncBootDisk(context: Context) {
        // Stale work must not set the startup disk: a later scan in the new appearance would see a matching theme
        // and leave it as it is.
        guard let boot = system.bootDisk, context.isCurrent(self) else { return }
        let existing = journal[Self.bootDiskKey]
        let icon = diskIcon(for: .bootDisk, at: nil, context: context)
        let wanted = icon == nil ? "off" : context.theme.id
        if icon == nil, existing == nil { return }
        if let existing, icon != nil, existing.themeID == context.theme.id, boot.hasCustomIcon() { return }
        // A prompt the user cancelled is not shown again until they pick another theme or turn the setting back on.
        guard context.settings.declinedBootDiskChange != wanted else { return }

        guard let icon else {
            if let existing, restore(existing) == .pending { record { $0.declinedBootDiskChange = wanted } }
            return
        }
        var entry = existing ?? JournalEntry(path: Self.bootDiskKey, category: .folder, themeID: context.theme.id, place: .bootDisk)
        if existing == nil, boot.hasCustomIcon() {
            guard context.settings.overrideCustomIcons else { return }
            let name = UUID().uuidString + ".icns"
            guard boot.backUpIcon(to: paths.backups.appendingPathComponent(name)) else { return }
            entry.backup = name
        }
        entry.themeID = context.theme.id
        entry.appearance = context.appearance
        entry.date = Date()
        journal.record(entry)
        guard boot.setIcon(icon, restoring: nil) else {
            if let existing { journal.record(existing) } else { undoBookkeeping(entry) }
            record { $0.declinedBootDiskChange = wanted }
            return
        }
    }

    /// The finished icon: the theme's artwork drawn on a plain folder in `color`.
    private func finishedIcon(for category: FolderCategory, color: FolderColor, theme: Theme, appearance: Appearance,
                              folderOpacity: Int) -> URL? {
        guard let artwork = theme.iconURL(for: category, appearance: appearance) else { return nil }
        // Full opacity keeps the original cache path, so existing caches stay valid.
        let variant = folderOpacity >= 100 ? "" : "o\(folderOpacity)/"
        let destination = paths.cache.appendingPathComponent(
            "\(theme.id)/\(appearance.rawValue)/\(color.rawValue)/\(variant)\(artwork.lastPathComponent)")
        return IconComposer.compose(base: theme.baseFolderURL(for: color, appearance: appearance), artwork: artwork,
                                    to: destination, folderOpacity: folderOpacity)
    }

    // MARK: restoring

    private func undoBookkeeping(_ entry: JournalEntry) {
        let folder = URL(fileURLWithPath: entry.path, isDirectory: true)
        if entry.gitExclude { GitExclude.remove(from: folder) }
        if let backup = entry.backup { try? FileManager.default.removeItem(at: paths.backups.appendingPathComponent(backup)) }
        journal.remove(entry.path)
    }

    private enum RestoreOutcome { case restored, missing, pending }

    /// Puts one folder or disk back exactly as HyperIcon found it.
    @discardableResult
    private func restore(_ entry: JournalEntry) -> RestoreOutcome {
        if entry.place == .bootDisk {
            guard let boot = system.bootDisk,
                  boot.setIcon(nil, restoring: entry.backup.map { paths.backups.appendingPathComponent($0) }) else { return .pending }
            undoBookkeeping(entry)
            return .restored
        }
        let folder: URL
        if let uuid = entry.volumeUUID {
            let kinds: Set<Place> = entry.place.map { Set([$0]) } ?? [.externalDisk, .networkDisk]
            guard let volume = system.volumes?.mounted(kinds: kinds).first(where: { $0.uuid == uuid }) else {
                // Unplugged. Keep the entry so the disk is put back the next time it is connected.
                if entry.pendingRestore != true {
                    var pending = entry
                    pending.pendingRestore = true
                    journal.record(pending)
                }
                return .pending
            }
            folder = volume.url
        } else {
            folder = URL(fileURLWithPath: entry.path, isDirectory: true)
        }
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir) && isDir.boolValue
        if exists, let owner = SyncOwner.read(from: folder), owner.deviceID != deviceID {
            // Another Mac themes this synced folder now and the icon on it is that Mac's: leave it.
            undoBookkeeping(entry)
            return .restored
        }
        if exists {
            setter.setIcon(nil, for: folder)
            Xattr.remove(appliedAttribute, from: folder)
            Xattr.remove(ownerAttribute, from: folder)
            if let backup = entry.backup {
                setter.setIcon(paths.backups.appendingPathComponent(backup), for: folder)
            }
        }
        undoBookkeeping(entry)
        return exists ? .restored : .missing
    }

    /// Removes every icon HyperIcon applied and pauses theming. Returns immediately.
    public func restoreAll(deep: Bool = false, completion: ((RestoreReport) -> Void)? = nil) {
        // Bump the generation first so a scan in progress stops at its next folder.
        update { $0.paused = true }
        queue.async { completion?(self.restoreAllNow(deep: deep)) }
    }

    /// Synchronous variant of `restoreAll`. With `deep`, also sweeps the home folder for themed folders the
    /// journal does not know about (for example after the journal was deleted).
    @discardableResult
    public func restoreAllNow(deep: Bool = false) -> RestoreReport {
        update {
            $0.paused = true
            $0.themeID = nil
        }
        setStatus { $0.activity = .restoring }
        // Taken before the journal empties, so the sweep only opens disks HyperIcon themed or may have themed.
        let sweepKinds = Self.enabledDiskKinds(settings).union(journaledDiskKinds)
        var report = RestoreReport()
        for entry in journal.all {
            switch restore(entry) {
            case .restored: report.restored += 1
            case .missing: report.missing += 1
            case .pending: report.pending += 1
            }
        }
        if deep { report.restored += sweep(diskKinds: sweepKinds) }
        setStatus { $0.activity = .idle }
        return report
    }

    private func sweep(diskKinds: Set<Place>) -> Int {
        var count = 0
        // Places outside the walk below: the home folder itself, /Applications and mounted disks.
        var roots = [home]
        if let applications = system.applications { roots.append(applications) }
        if !diskKinds.isEmpty { roots += system.volumes?.mounted(kinds: diskKinds).map(\.url) ?? [] }
        for url in roots where Xattr.has(appliedAttribute, on: url) {
            setter.setIcon(nil, for: url)
            Xattr.remove(appliedAttribute, from: url)
            count += 1
        }
        let keys: [URLResourceKey] = [.isDirectoryKey]
        guard let walker = FileManager.default.enumerator(at: home, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants]) else {
            return 0
        }
        for case let url as URL in walker {
            let name = url.lastPathComponent
            if name == "Library" && url.deletingLastPathComponent().path == home.path || name == ".git" || name == "node_modules" {
                walker.skipDescendants()
                continue
            }
            guard (try? url.resourceValues(forKeys: Set(keys)))?.isDirectory == true, Xattr.has(appliedAttribute, on: url) else { continue }
            // Synced folders themed by another Mac keep that Mac's icon.
            if let owner = SyncOwner.read(from: url), owner.deviceID != deviceID { continue }
            setter.setIcon(nil, for: url)
            Xattr.remove(appliedAttribute, from: url)
            Xattr.remove(ownerAttribute, from: url)
            GitExclude.remove(from: url)
            count += 1
        }
        return count
    }
}
