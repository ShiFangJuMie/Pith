import AppKit
import Foundation
import ImageIO
import SwiftUI

enum CompressionQualityMode: String, CaseIterable, Identifiable, Codable {
    case smart
    case lossless

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smart: return L10n.tr("mode.smart")
        case .lossless: return L10n.tr("mode.lossless")
        }
    }

    var icon: String {
        switch self {
        case .smart: return "sparkles"
        case .lossless: return "shield.lefthalf.filled"
        }
    }
}

enum CompressionPreset: String, CaseIterable, Identifiable, Codable {
    case fast
    case standard
    case max

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: return L10n.tr("preset.fast")
        case .standard: return L10n.tr("preset.standard")
        case .max: return L10n.tr("preset.max")
        }
    }
}

enum OutputSaveMode: String, CaseIterable, Identifiable, Codable {
    case copyWithSuffix = "copy_suffix"
    case customFolder = "custom_folder"
    case overwriteOriginal = "overwrite"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .copyWithSuffix: return L10n.tr("save.copy.short")
        case .customFolder: return L10n.tr("save.folder.short")
        case .overwriteOriginal: return L10n.tr("save.overwrite.short")
        }
    }

    var title: String {
        switch self {
        case .copyWithSuffix: return L10n.tr("save.copy.title")
        case .customFolder: return L10n.tr("save.folder.title")
        case .overwriteOriginal: return L10n.tr("save.overwrite.title")
        }
    }

    var subtitle: String {
        switch self {
        case .copyWithSuffix:
            return L10n.tr("save.copy.subtitle")
        case .customFolder:
            return L10n.tr("save.folder.subtitle")
        case .overwriteOriginal:
            return L10n.tr("save.overwrite.subtitle")
        }
    }

    var iconName: String {
        switch self {
        case .copyWithSuffix: return "plus.square.on.square"
        case .customFolder: return "folder.badge.plus"
        case .overwriteOriginal: return "arrow.trianglehead.2.clockwise.rotate.90"
        }
    }
}

enum BackupStrategy: String, CaseIterable, Identifiable, Codable {
    case trash = "trash"
    case customDir = "backup_dir"
    case none = "none"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trash: return L10n.tr("backup.trash")
        case .customDir: return L10n.tr("backup.custom_dir")
        case .none: return L10n.tr("backup.none")
        }
    }
}

enum WorkspaceSection: String, CaseIterable, Identifiable, Hashable {
    case workspace
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workspace: return L10n.tr("section.workspace")
        case .history: return L10n.tr("section.history")
        }
    }

    var icon: String {
        switch self {
        case .workspace: return "sparkles.rectangle.stack"
        case .history: return "clock.arrow.trianglehead.counterclockwise.rotate.90"
        }
    }
}

enum ItemLayoutMode: String, CaseIterable, Identifiable, Codable {
    case list
    case grid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list: return L10n.tr("layout.list")
        case .grid: return L10n.tr("layout.grid")
        }
    }

    var iconName: String {
        switch self {
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

enum TaskItemState: Equatable {
    case queued
    case processing(Double)
    case optimized
    case skipped
    case restored
    case cancelled
    case failed(String)

    var isRunningOrQueued: Bool {
        switch self {
        case .queued, .processing: return true
        default: return false
        }
    }

    var isFinished: Bool {
        !isRunningOrQueued
    }
}

struct ImageTaskItem: Identifiable, Equatable {
    let id: String
    let batchID: String
    let sourceURL: URL
    var outputURL: URL
    var saveMode: OutputSaveMode
    var format: String
    var originalSize: UInt64
    var newSize: UInt64
    var savedBytes: UInt64
    var savedPercent: Double
    var durationMs: UInt64
    var backupURL: URL?
    var state: TaskItemState
    var completedAt: Date = Date()
    var revision: Int = 0
    /// Ephemeral session snapshot of the original file before in-place overwrite (auto-cleaned on exit).
    var sessionOriginalSnapshotURL: URL? = nil

    var displayURL: URL {
        FileManager.default.fileExists(atPath: outputURL.path) ? outputURL : sourceURL
    }

    /// URL of the untouched original image for 1:1 Before/After visual comparison.
    var originalComparisonURL: URL? {
        if let snap = sessionOriginalSnapshotURL, FileManager.default.fileExists(atPath: snap.path) {
            return snap
        }
        switch saveMode {
        case .copyWithSuffix, .customFolder:
            return FileManager.default.fileExists(atPath: sourceURL.path) ? sourceURL : nil
        case .overwriteOriginal:
            if state == .restored {
                return sourceURL
            }
            if let backupURL, FileManager.default.fileExists(atPath: backupURL.path) {
                return backupURL
            }
            return nil
        }
    }

    var fileName: String {
        sourceURL.lastPathComponent
    }

    var outputFileName: String {
        outputURL.lastPathComponent
    }

    var parentPathDisplay: String {
        (outputURL.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }

    var formatBadge: String {
        format.uppercased()
    }

    var canRestore: Bool {
        guard saveMode == .overwriteOriginal, state == .optimized, let backupURL else {
            return false
        }
        return FileManager.default.fileExists(atPath: backupURL.path)
    }

    var destinationLabel: String {
        switch saveMode {
        case .copyWithSuffix:
            return "→ \(outputFileName)"
        case .customFolder:
            return "→ \(parentPathDisplay)"
        case .overwriteOriginal:
            if state == .restored { return L10n.tr("item.dest.restored") }
            return canRestore ? L10n.tr("item.dest.overwritten_restorable") : L10n.tr("item.dest.overwritten")
        }
    }
}

struct HistoryRecord: Identifiable, Codable, Equatable {
    let id: String
    let timestamp: Date
    let sourcePath: String
    let outputPath: String
    let saveMode: OutputSaveMode
    let format: String
    let status: String
    let originalSize: UInt64
    var newSize: UInt64
    var savedBytes: UInt64
    var savedPercent: Double
    let durationMs: UInt64
    var backupPath: String?
    var isRestored: Bool
    let errorMessage: String?

    var sourceURL: URL { URL(fileURLWithPath: sourcePath) }
    var outputURL: URL { URL(fileURLWithPath: outputPath) }

    var outputExists: Bool {
        FileManager.default.fileExists(atPath: outputPath)
    }

    var fileName: String {
        sourceURL.lastPathComponent
    }

    var outputDisplayPath: String {
        (outputPath as NSString).abbreviatingWithTildeInPath
    }

    var originalComparisonURL: URL? {
        switch saveMode {
        case .copyWithSuffix, .customFolder:
            return FileManager.default.fileExists(atPath: sourcePath) ? sourceURL : nil
        case .overwriteOriginal:
            if isRestored { return sourceURL }
            if let backupPath, FileManager.default.fileExists(atPath: backupPath) {
                return URL(fileURLWithPath: backupPath)
            }
            return nil
        }
    }

    var canRestore: Bool {
        guard saveMode == .overwriteOriginal,
              status == "optimized",
              !isRestored,
              let backupPath else {
            return false
        }
        return FileManager.default.fileExists(atPath: backupPath)
    }
}

struct BatchCompletionSummary: Equatable {
    let batchID: String
    let totalFiles: Int
    let optimizedCount: Int
    let skippedCount: Int
    let failedCount: Int
    let originalBytes: UInt64
    let newBytes: UInt64
    let savedBytes: UInt64
    let savedPercent: Double
    let saveMode: OutputSaveMode
    let primaryOutputURL: URL?
    let canRestoreBatch: Bool
}

struct PendingDropRequest: Identifiable {
    let id = UUID()
    let urls: [URL]
    let totalPreviewBytes: UInt64

    var summaryTitle: String {
        if urls.count == 1 {
            return urls[0].lastPathComponent
        } else {
            return L10n.fmt("drop.summary_multi", urls[0].lastPathComponent, urls.count)
        }
    }
}

struct UndoRecord {
    let itemID: String
    let historyID: String?
    let targetURL: URL
    let backupURL: URL
    let originalSize: UInt64
}

struct ImageTechnicalMetadata: Equatable {
    var pixelWidth: Int?
    var pixelHeight: Int?
    var colorProfileName: String?
    var hasAlpha: Bool = false

    var dimensionsText: String {
        if let w = pixelWidth, let h = pixelHeight {
            return "\(w) × \(h)"
        }
        return L10n.tr("meta.vector_adaptive")
    }

    var profileDisplay: String {
        colorProfileName ?? L10n.tr("meta.srgb_untagged")
    }

    var isWideGamutP3: Bool {
        guard let name = colorProfileName else { return false }
        return name.localizedCaseInsensitiveContains("P3")
    }

    static func inspect(url: URL) -> ImageTechnicalMetadata {
        var meta = ImageTechnicalMetadata()
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return meta
        }
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            meta.pixelWidth = props[kCGImagePropertyPixelWidth] as? Int
            meta.pixelHeight = props[kCGImagePropertyPixelHeight] as? Int
            meta.hasAlpha = (props[kCGImagePropertyHasAlpha] as? Bool) ?? false
            if let profile = props[kCGImagePropertyProfileName] as? String, !profile.isEmpty {
                meta.colorProfileName = profile
            } else if let colorModel = props[kCGImagePropertyColorModel] as? String {
                meta.colorProfileName = colorModel
            }
        }
        if meta.colorProfileName == nil,
           let cgImg = CGImageSourceCreateImageAtIndex(src, 0, nil),
           let csName = cgImg.colorSpace?.name as String? {
            meta.colorProfileName = csName.replacingOccurrences(of: "kCGColorSpace", with: "")
        }
        return meta
    }
}

final class PithPreferences: ObservableObject {
    static let shared = PithPreferences()

    @AppStorage("pith.qualityMode") var qualityModeRaw: String = CompressionQualityMode.smart.rawValue {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.preset") var presetRaw: String = CompressionPreset.standard.rawValue {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.saveMode") var saveModeRaw: String = OutputSaveMode.copyWithSuffix.rawValue {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.askBeforeCompress") var askBeforeCompress: Bool = true {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.copySuffix") var copySuffix: String = "_min" {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.customOutputDir") var customOutputDirPath: String = "" {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.stripMetadata") var stripMetadata: Bool = true {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.keepICC") var keepICC: Bool = true {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.backupStrategyV2") var backupStrategyRaw: String = BackupStrategy.trash.rawValue {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.customBackupDir") var customBackupDirPath: String = "" {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.playCompletionSound") var playCompletionSound: Bool = true {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.appLanguage") var appLanguageRaw: String = AppLanguage.system.rawValue {
        didSet { objectWillChange.send() }
    }
    @AppStorage("pith.itemLayoutMode") var itemLayoutModeRaw: String = ItemLayoutMode.list.rawValue {
        didSet { objectWillChange.send() }
    }

    var appLanguage: AppLanguage {
        get { AppLanguage(rawValue: appLanguageRaw) ?? .system }
        set {
            appLanguageRaw = newValue.rawValue
            AppLanguage.syncAppleLanguagesOverride(newValue)
        }
    }

    var resolvedLanguageCode: String {
        appLanguage.resolvedCode
    }

    var resolvedLocale: Locale {
        appLanguage.resolvedLocale
    }

    var itemLayoutMode: ItemLayoutMode {
        get { ItemLayoutMode(rawValue: itemLayoutModeRaw) ?? .list }
        set { itemLayoutModeRaw = newValue.rawValue }
    }

    var qualityMode: CompressionQualityMode {
        get { CompressionQualityMode(rawValue: qualityModeRaw) ?? .smart }
        set { qualityModeRaw = newValue.rawValue }
    }

    var preset: CompressionPreset {
        get { CompressionPreset(rawValue: presetRaw) ?? .standard }
        set { presetRaw = newValue.rawValue }
    }

    var saveMode: OutputSaveMode {
        get { OutputSaveMode(rawValue: saveModeRaw) ?? .copyWithSuffix }
        set { saveModeRaw = newValue.rawValue }
    }

    var backupStrategy: BackupStrategy {
        get { BackupStrategy(rawValue: backupStrategyRaw) ?? .trash }
        set { backupStrategyRaw = newValue.rawValue }
    }

    var normalizedSuffix: String {
        let trimmed = copySuffix.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "_min" : trimmed
    }

    var hasValidCustomBackupFolder: Bool {
        let p = customBackupDirPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue
    }

    static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Pith", isDirectory: true)
    }

    static var legacyHiddenBackupDirectory: URL {
        appSupportDirectory.appendingPathComponent("Backups", isDirectory: true)
    }

    static var historyFileURL: URL {
        appSupportDirectory.appendingPathComponent("history.json", isDirectory: false)
    }

    func customBackupBytes() -> UInt64 {
        guard hasValidCustomBackupFolder else { return 0 }
        let dir = URL(fileURLWithPath: customBackupDirPath, isDirectory: true)
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: UInt64 = 0
        for fileURL in contents where fileURL.lastPathComponent.hasPrefix("pith-backup-") {
            if let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               vals.isRegularFile == true,
               let size = vals.fileSize {
                total += UInt64(max(0, size))
            }
        }
        return total
    }

    func clearCustomBackupFiles() {
        guard hasValidCustomBackupFolder else { return }
        let dir = URL(fileURLWithPath: customBackupDirPath, isDirectory: true)
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for fileURL in contents where fileURL.lastPathComponent.hasPrefix("pith-backup-") {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    func legacyHiddenBackupBytes() -> UInt64 {
        let dir = Self.legacyHiddenBackupDirectory
        guard FileManager.default.fileExists(atPath: dir.path),
              let enumerator = FileManager.default.enumerator(
                  at: dir,
                  includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return 0
        }
        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            if let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               vals.isRegularFile == true,
               let size = vals.fileSize {
                total += UInt64(max(0, size))
            }
        }
        return total
    }

    func removeLegacyHiddenBackupDirectory() {
        try? FileManager.default.removeItem(at: Self.legacyHiddenBackupDirectory)
    }
}

enum PithFormatters {
    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file // macOS Finder standard 1000-byte decimal KB/MB
        f.allowsNonnumericFormatting = false
        return f
    }()

    static func bytes(_ count: UInt64) -> String {
        Int64(clamping: count).formatted(
            .byteCount(style: .file).locale(L10n.activeLocale)
        )
    }

    static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    static func timestamp(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }
}
