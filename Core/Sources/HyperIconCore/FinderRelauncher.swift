import Foundation

/// Restarts Finder so it drops the icons it has cached and shows the ones a new theme just set.
/// launchd starts Finder again straight away, and Finder reopens the windows it had open.
public enum FinderRelauncher {
    public static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Finder"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            // A non-zero exit means Finder was not running, which needs nothing.
        } catch {
            NSLog("HyperIcon: could not restart Finder: \(error.localizedDescription)")
        }
    }
}
