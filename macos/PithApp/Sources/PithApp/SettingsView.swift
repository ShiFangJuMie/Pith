import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: PithPreferences
    @State private var customBackupBytes: UInt64 = 0
    @State private var legacyHiddenBytes: UInt64 = 0

    var body: some View {
        TabView {
            Tab("通用", systemImage: "gearshape") {
                generalTab
            }

            Tab("压缩与色彩", systemImage: "slider.horizontal.3") {
                compressionTab
            }
        }
        .frame(width: 470, height: 340)
        .onAppear(perform: refreshSizes)
    }

    private var generalTab: some View {
        Form {
            Section {
                Toggle("拖入文件时先确认保存方式", isOn: $preferences.askBeforeCompress)

                Picker("默认保存方式", selection: $preferences.saveMode) {
                    ForEach(OutputSaveMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                if preferences.saveMode == .copyWithSuffix {
                    LabeledContent("副本后缀") {
                        TextField("_min", text: $preferences.copySuffix)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 96)
                            .font(.system(size: 12).monospaced())
                    }
                } else if preferences.saveMode == .customFolder {
                    LabeledContent("导出文件夹") {
                        HStack(spacing: 8) {
                            Text(
                                preferences.customOutputDirPath.isEmpty
                                    ? "未选择"
                                    : (preferences.customOutputDirPath as NSString).abbreviatingWithTildeInPath
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                            Button("选择…") {
                                _ = AppViewModel.shared.chooseCustomOutputDirectory()
                            }
                            .controlSize(.small)
                        }
                    }
                }

                Toggle("完成时播放提示音", isOn: $preferences.playCompletionSound)
            }

            Section("覆盖原图备份") {
                Picker("备份方式", selection: $preferences.backupStrategy) {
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
                    LabeledContent("备份文件夹") {
                        HStack(spacing: 6) {
                            Text(
                                preferences.customBackupDirPath.isEmpty
                                    ? "未选择"
                                    : (preferences.customBackupDirPath as NSString).abbreviatingWithTildeInPath
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(preferences.hasValidCustomBackupFolder ? Color.secondary : Color.orange)
                            .lineLimit(1)
                            .truncationMode(.middle)

                            Button("选择…") {
                                _ = AppViewModel.shared.chooseCustomBackupDirectory()
                                refreshSizes()
                            }
                            .controlSize(.small)

                            if preferences.hasValidCustomBackupFolder {
                                Button("打开") {
                                    NSWorkspace.shared.open(
                                        URL(fileURLWithPath: preferences.customBackupDirPath, isDirectory: true)
                                    )
                                }
                                .controlSize(.small)
                            }
                        }
                    }

                    if preferences.hasValidCustomBackupFolder && customBackupBytes > 0 {
                        LabeledContent("已占用") {
                            HStack(spacing: 8) {
                                Text(PithFormatters.bytes(customBackupBytes))
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Button("清理") {
                                    preferences.clearCustomBackupFiles()
                                    refreshSizes()
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if legacyHiddenBytes > 0 {
                    LabeledContent("旧版缓存 (\(PithFormatters.bytes(legacyHiddenBytes)))") {
                        HStack(spacing: 6) {
                            Button("查看") {
                                NSWorkspace.shared.open(PithPreferences.legacyHiddenBackupDirectory)
                            }
                            .controlSize(.small)

                            Button("清除", role: .destructive) {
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
                Picker("压缩模式", selection: $preferences.qualityMode) {
                    ForEach(CompressionQualityMode.allCases) { qm in
                        Text(qm.title).tag(qm)
                    }
                }
                .pickerStyle(.segmented)

                Picker("压缩强度", selection: $preferences.preset) {
                    ForEach(CompressionPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("元数据与色彩") {
                Toggle("移除 EXIF 与编辑器元数据", isOn: $preferences.stripMetadata)
                Toggle("保留 ICC 色彩配置 (Display P3)", isOn: $preferences.keepICC)
            }
        }
        .formStyle(.grouped)
    }

    private func refreshSizes() {
        customBackupBytes = preferences.customBackupBytes()
        legacyHiddenBytes = preferences.legacyHiddenBackupBytes()
    }
}
