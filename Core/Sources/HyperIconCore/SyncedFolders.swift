import Foundation

/// Tells which folders iCloud Drive syncs between Macs, such as Desktop and Documents when "Desktop & Documents
/// Folders" is on. Abstracted so the engine can be tested without iCloud.
public protocol SyncedFolderDetecting: AnyObject {
    func isSynced(_ folder: URL) -> Bool
    /// Forgets cached answers, so a change to iCloud settings is noticed. Called at the start of every full scan.
    func refresh()
}

/// Asks the file system whether a folder is in iCloud Drive. Everything inside a synced folder is synced too, so
/// only one folder per top-level home folder is looked at, and the answer is cached until the next full scan.
public final class ICloudSyncedFolders: SyncedFolderDetecting {
    private let home: URL
    private var cache: [String: Bool] = [:]
    private let lock = NSLock()

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home.canonicalFolder
    }

    public func isSynced(_ folder: URL) -> Bool {
        let homeParts = home.pathComponents
        let parts = folder.pathComponents
        // The folder to ask about: the top-level home folder it is in, or the folder itself outside home.
        let key: URL
        if parts.count > homeParts.count, Array(parts.prefix(homeParts.count)) == homeParts {
            key = home.appendingPathComponent(parts[homeParts.count], isDirectory: true)
        } else if parts == homeParts {
            return false
        } else {
            key = folder
        }
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key.path] { return cached }
        var url = key
        url.removeAllCachedResourceValues()
        let synced = (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true
        cache[key.path] = synced
        return synced
    }

    public func refresh() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }
}

/// Which Mac themes folders that iCloud syncs. Only one Mac does, so two Macs never write the same folder.
public enum ICloudFolderMode: String, Codable, CaseIterable, Sendable {
    /// This Mac themes them, unless it finds another Mac already does (then it switches to `otherMac`).
    case thisMac
    /// Another Mac themes them; this one leaves them alone and shows the icons iCloud brings over.
    case otherMac
    /// Nobody here themes them.
    case off
}

/// The marker a Mac leaves on each synced folder it themed. It is stored in an extended attribute that iCloud
/// syncs, so other Macs can see who themes the folder.
struct SyncOwner: Equatable {
    let deviceID: String
    /// When the device started theming iCloud folders (seconds since 1970). The newest claim wins.
    let claim: Double
    let deviceName: String

    var value: String { "\(deviceID)|\(claim)|\(deviceName)" }

    init(deviceID: String, claim: Double, deviceName: String) {
        self.deviceID = deviceID
        self.claim = claim
        self.deviceName = deviceName
    }

    init?(value: String) {
        let parts = value.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, !parts[0].isEmpty, let claim = Double(parts[1]) else { return nil }
        self.init(deviceID: String(parts[0]), claim: claim, deviceName: String(parts[2]))
    }

    static func read(from folder: URL) -> SyncOwner? {
        Xattr.get(ownerAttribute, from: folder).flatMap(SyncOwner.init(value:))
    }

    /// Whether a Mac whose own claim is `claim` should leave the folders to this owner: the newer claim wins,
    /// and on a tie the smaller device ID, so two Macs that start at once still agree.
    func outranks(deviceID other: String, claim mine: Double?) -> Bool {
        guard deviceID != other else { return false }
        let mine = mine ?? 0
        return claim > mine || (claim == mine && deviceID < other)
    }
}
