import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: PithPreferences
    @State private var customBackupBytes: UInt64 = 0
    @State private var legacyHiddenBytes: UInt64 = 0

    var body: some View {
        let _ = preferences.resolvedLanguageCode

        TabView {
            Tab(L10n.tr("settings.tab.general"), systemImage: "gearshape") {
                generalTab
            }

            Tab(L10n.tr("settings.tab.compression"), systemImage: "slider.horizontal.3") {
                compressionTab
            }
        }
        .frame(width: 510, height: 390)
        .onAppear(perform: refreshSizes)
    }

    private var generalTab: some View {
        Form {
            Section {
                Picker(L10n.tr("settings.language"), selection: $preferences.appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }

                Toggle(L10n.tr("settings.ask_before_compress"), isOn: $preferences.askBeforeCompress)

                Picker(L10n.tr("settings.default_save_mode"), selection: $preferences.saveMode) {
                    ForEach(OutputSaveMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                if preferences.saveMode == .copyWithSuffix {
                    LabeledContent(L10n.tr("settings.copy_suffix")) {
                        TextField("_min", text: $preferences.copySuffix)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 96)
                            .font(.system(size: 12).monospaced())
                    }
                } else if preferences.saveMode == .customFolder {
                    LabeledContent(L10n.tr("settings.export_folder")) {
                        HStack(spacing: 8) {
                            Text(
                                preferences.customOutputDirPath.isEmpty
                                    ? L10n.tr("settings.not_selected")
                                    : (preferences.customOutputDirPath as NSString).abbreviatingWithTildeInPath
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                            Button(L10n.tr("action.choose_ellipsis")) {
                                _ = AppViewModel.shared.chooseCustomOutputDirectory()
                            }
                            .controlSize(.small)
                        }
                    }
                }

                Toggle(L10n.tr("settings.play_sound"), isOn: $preferences.playCompletionSound)
            }

            Section(L10n.tr("settings.section.backup")) {
                Picker(L10n.tr("settings.backup_method"), selection: $preferences.backupStrategy) {
                    ForEach(BackupStrategy.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .onChange(of: preferences.backupStrategy) { _, next in
                    if next == .customDir && !preferences.hasValidCustomBackupFolder {
                        _ = AppViewModel.shared.chooseCustomBackupDirectory()
                    }
                    refreshSizes()
                }

                if preferences.backupStrategy == .customDir {
                    LabeledContent(L10n.tr("settings.backup_folder")) {
                        HStack(spacing: 6) {
                            Text(
                                preferences.customBackupDirPath.isEmpty
                                    ? L10n.tr("settings.not_selected")
                                    : (preferences.customBackupDirPath as NSString).abbreviatingWithTildeInPath
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(preferences.hasValidCustomBackupFolder ? Color.secondary : Color.orange)
                            .lineLimit(1)
                            .truncationMode(.middle)

                            Button(L10n.tr("action.choose_ellipsis")) {
                                _ = AppViewModel.shared.chooseCustomBackupDirectory()
                                refreshSizes()
                            }
                            .controlSize(.small)

                            if preferences.hasValidCustomBackupFolder {
                                Button(L10n.tr("action.open")) {
                                    NSWorkspace.shared.open(
                                        URL(fileURLWithPath: preferences.customBackupDirPath, isDirectory: true)
                                    )
                                }
                                .controlSize(.small)
                            }
                        }
                    }

                    if preferences.hasValidCustomBackupFolder && customBackupBytes > 0 {
                        LabeledContent(L10n.tr("settings.used_space")) {
                            HStack(spacing: 8) {
                                Text(PithFormatters.bytes(customBackupBytes))
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Button(L10n.tr("action.clean")) {
                                    preferences.clearCustomBackupFiles()
                                    refreshSizes()
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if legacyHiddenBytes > 0 {
                    LabeledContent(L10n.fmt("settings.legacy_cache", PithFormatters.bytes(legacyHiddenBytes))) {
                        HStack(spacing: 6) {
                            Button(L10n.tr("action.view")) {
                                NSWorkspace.shared.open(PithPreferences.legacyHiddenBackupDirectory)
                            }
                            .controlSize(.small)

                            Button(L10n.tr("action.purge"), role: .destructive) {
                                preferences.removeLegacyHiddenBackupDirectory()
                                refreshSizes()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var compressionTab: some View {
        Form {
            Section {
                Picker(L10n.tr("settings.compression_mode"), selection: $preferences.qualityMode) {
                    ForEach(CompressionQualityMode.allCases) { qm in
                        Text(qm.title).tag(qm)
                    }
                }
                .pickerStyle(.segmented)

                Picker(L10n.tr("settings.compression_preset"), selection: $preferences.preset) {
                    ForEach(CompressionPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section(L10n.tr("settings.section.metadata_color")) {
                Toggle(L10n.tr("settings.strip_metadata"), isOn: $preferences.stripMetadata)
                Toggle(L10n.tr("settings.keep_icc"), isOn: $preferences.keepICC)
            }
        }
        .formStyle(.grouped)
    }

    private func refreshSizes() {
        customBackupBytes = preferences.customBackupBytes()
        legacyHiddenBytes = preferences.legacyHiddenBackupBytes()
    }
}
