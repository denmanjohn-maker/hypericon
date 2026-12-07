import HyperIconCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    /// The slider's position while it is dragged; the setting is only saved when the drag ends.
    @State private var draggedOpacity: Double?

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open HyperIcon at login", isOn: $model.launchAtLogin)
                Toggle("Restart Finder after changing themes",
                       isOn: Binding(get: { model.preferences.restartFinderAfterThemeChange },
                                     set: { model.setRestartFinder($0) }))
                Text("Finder keeps showing the old icons until it restarts. Open Finder windows reopen on their own.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Stepper("Theme folders up to \(model.preferences.maxDepth) levels below your home folder",
                        value: Binding(get: { model.preferences.maxDepth }, set: { model.setMaxDepth($0) }), in: 1...8)
            }
            Section("Appearance") {
                Picker("Icon style", selection: Binding(get: { model.preferences.appearance }, set: { model.setAppearance($0) })) {
                    Text("Match System").tag(AppearancePreference.system)
                    Text("Light").tag(AppearancePreference.light)
                    Text("Dark").tag(AppearancePreference.dark)
                }
                .pickerStyle(.segmented)
                Text("Every theme has a light and a dark version. With Match System, icons switch when macOS changes "
                     + "between light and dark mode. Macintosh HD keeps the version it had when the theme was applied, "
                     + "so switching never asks for your password.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Colour") {
                Toggle("Use each folder's tag colour", isOn: Binding(get: { model.preferences.matchTagColor },
                                                                     set: { model.setMatchTagColor($0) }))
                    .disabled(model.preferences.folderOpacity == 0)
                Text("To change a folder's colour, right-click it in Finder and choose a tag colour. "
                     + "Untagged folders are blue. Turn this off to make every folder blue.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                let opacity = draggedOpacity ?? Double(model.preferences.folderOpacity)
                LabeledContent("Folder behind artwork") {
                    Text(opacity == 0 ? "Hidden" : "\(Int(opacity))%").monospacedDigit()
                }
                Slider(value: Binding(get: { opacity }, set: { draggedOpacity = $0 }), in: 0...100, step: 25) { editing in
                    guard !editing, let value = draggedOpacity else { return }
                    draggedOpacity = nil
                    model.setFolderOpacity(Int(value))
                }
                .accessibilityLabel("Folder behind artwork")
                .accessibilityValue(opacity == 0 ? "Hidden" : "\(Int(opacity)) percent")
                Text("Lower it to make the folder under each theme's artwork see-through. At 0% the folder, "
                     + "and its tag colour, are hidden and only the artwork shows.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Icons") {
                Toggle("Replace icons I set myself", isOn: Binding(get: { model.preferences.overrideCustomIcons },
                                                                    set: { model.setOverrideCustomIcons($0) }))
                Text("Your own icons are backed up and put back when you restore.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Always use the Git icon for repositories", isOn: Binding(get: { model.preferences.preferGit },
                                                                                  set: { model.setPreferGit($0) }))
                Text("When off, a repository shows its language or tool, such as Node or Terraform.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Disks & favorites") {
                placeToggle("Theme favorite folders", \.themeFavorites)
                Text("Desktop, Documents, Downloads, Pictures, Music, Movies and Applications get the theme's own artwork. "
                     + "The Finder sidebar always shows its own small symbols, so the new icons appear in Finder windows, "
                     + "the path bar, Get Info and the Dock.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                placeToggle("Theme my home folder", \.themeHome)
                placeToggle("Theme external and USB drives", \.themeExternalDisks)
                placeToggle("Theme network shares", \.themeNetworkDisks)
                Text("A network share's icon is saved on the server, so other people who use it may see it too.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                placeToggle("Theme Macintosh HD", \.themeBootDisk)
                Text("Asks for your password once to set up the startup disk's icon. Changing themes after that doesn't ask again; "
                     + "restoring the original icon may ask once more.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                placeToggle("Pickleball flair", \.pickleballFlair)
                Text("Your home folder, drives and network shares get a heart-shaped pickleball, crossed paddles, a court "
                     + "and a flaming ball, drawn in the current theme's style. Macintosh HD changes at your next theme switch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("iCloud Desktop & Documents") {
                Toggle("Theme folders that iCloud syncs",
                       isOn: Binding(get: { model.preferences.iCloudFolders != .off },
                                     set: { model.setThemeICloudFolders($0) }))
                if model.preferences.iCloudFolders == .otherMac {
                    LabeledContent("Themed by \(model.preferences.iCloudOwnerName ?? "another Mac")") {
                        Button("Take Over") { model.takeOverICloudFolders() }
                    }
                }
                Picker("Icon style for iCloud folders",
                       selection: Binding(get: { model.preferences.iCloudAppearance }, set: { model.setICloudAppearance($0) })) {
                    Text("Light").tag(Appearance.light)
                    Text("Dark").tag(Appearance.dark)
                }
                .pickerStyle(.segmented)
                .disabled(model.preferences.iCloudFolders != .thisMac)
                Text("iCloud shares these folders' icons with your other Macs, so only one Mac themes them and the "
                     + "others show its icons. They keep one style instead of switching with light and dark mode, "
                     + "so iCloud isn't uploading every folder twice a day.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Excluded folders") {
                if model.preferences.excludedPaths.isEmpty {
                    Text("No folders excluded.").foregroundStyle(.secondary)
                }
                ForEach(model.preferences.excludedPaths, id: \.self) { path in
                    HStack {
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Remove") { model.removeExcludedFolder(path) }
                    }
                }
                Button("Exclude a Folder…") { model.addExcludedFolder() }
            }
            Section("Themes") {
                Button("Open My Themes Folder") { model.openThemesFolder() }
                Text("Drop a theme folder there, then choose Rescan Folders from the menu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Restore Original Icons…") { model.restoreOriginalIcons() }
                Text("HyperIcon \(version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 700)
    }

    private func placeToggle(_ title: String, _ option: WritableKeyPath<Preferences, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { model.preferences[keyPath: option] }, set: { model.setPlaceOption(option, $0) }))
    }
}
