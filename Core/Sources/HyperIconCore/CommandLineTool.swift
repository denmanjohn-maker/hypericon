import Foundation

/// The `hypericon` command line, also reachable as `HyperIcon.app/Contents/MacOS/HyperIcon <command>`.
public enum CommandLineTool {
    public static let commands: Set<String> = ["restore", "status", "apply", "themes", "classify", "help"]

    static let usage = """
    Usage: hypericon <command>

      themes            List available themes
      apply <theme-id> [--appearance system|light|dark] [--no-restart-finder]
                        Apply a theme to the home folder, optionally pinning its light or dark artwork.
                        Finder is restarted afterwards so the new icons show, unless --no-restart-finder
                        is passed or the setting is off.
      status            Show the active theme and how many folders are themed
      classify <path>   Show which icon a folder would get
      restore [--deep]  Remove every HyperIcon icon (folders, favorites, Home and disks) and put originals back.
                        --deep also searches the home folder for icons the journal does not list.
    """

    public static func run(_ arguments: [String], themeDirectories: [URL]) -> Int32 {
        let paths = AppPaths()
        let engine = Engine(paths: paths, themeStore: ThemeStore(directories: themeDirectories + [paths.userThemes]), system: .live)
        engine.setSystemAppearance(.currentSystem)
        switch arguments.first {
        case "themes":
            for theme in engine.themes { print("\(theme.id)\t\(theme.name) (\(theme.group))") }
        case "apply":
            guard arguments.count > 1, engine.themes.contains(where: { $0.id == arguments[1] }) else {
                print("Unknown theme. Run `hypericon themes` to list them.")
                return 2
            }
            var appearance: AppearancePreference?
            if let flag = arguments.firstIndex(of: "--appearance") {
                guard flag + 1 < arguments.count, let value = AppearancePreference(rawValue: arguments[flag + 1]) else {
                    print("--appearance takes system, light or dark.")
                    return 2
                }
                appearance = value
            }
            engine.update {
                $0.themeID = arguments[1]
                $0.paused = false
                $0.declinedBootDiskChange = nil
                if let appearance { $0.appearance = appearance }
            }
            engine.applyAllNow()
            print("Themed \(engine.journal.count) folders with \(arguments[1]) (\(engine.appearance.rawValue)).")
            if engine.settings.restartFinderAfterThemeChange, !arguments.contains("--no-restart-finder") {
                FinderRelauncher.relaunch()
                print("Restarted Finder so the new icons show.")
            }
        case "status":
            let settings = engine.settings
            print("Theme: \(settings.themeID ?? "none")\(settings.paused ? " (paused)" : "")")
            print("Appearance: \(engine.appearance.rawValue) (\(settings.appearance.rawValue))")
            print("Themed folders: \(engine.journal.count)")
            let boot = BootVolumeIcon().diagnosis()
            let applied = engine.journal[Engine.bootDiskKey]?.themeID
            func yesNo(_ b: Bool) -> String { b ? "yes" : "no" }
            print("Macintosh HD: setting \(settings.themeBootDisk ? "on" : "off"), "
                  + "themed with \(applied ?? "nothing"), icon file \(yesNo(boot.iconFile))"
                  + (boot.iconFile ? " (writable: \(yesNo(boot.iconFileWritable)))" : "")
                  + ", custom-icon flag \(yesNo(boot.customIconBit))")
            if let declined = settings.declinedBootDiskChange {
                print("  The password prompt for \(declined == "off" ? "removing the icon" : declined) was cancelled or failed; "
                      + "it is not shown again until you pick a theme or turn Theme Macintosh HD back on.")
            }
        case "classify":
            guard arguments.count > 1 else { print(usage); return 2 }
            let classifier = Classifier(rules: .load(overridesAt: paths.rules), preferGit: engine.settings.preferGit)
            print(classifier.classify(URL(fileURLWithPath: arguments[1], isDirectory: true)).rawValue)
        case "restore":
            let report = engine.restoreAllNow(deep: arguments.contains("--deep"))
            print("Restored \(report.restored) folders and disks. \(report.missing) no longer exist.")
            if report.pending > 0 {
                print("\(report.pending) disks are not connected (or the password prompt was cancelled); they are restored when HyperIcon next sees them.")
            }
        default:
            print(usage)
            return arguments.first == "help" ? 0 : 2
        }
        return 0
    }
}
