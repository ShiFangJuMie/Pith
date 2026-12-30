import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    static let pithBringMainWindowToFront = Notification.Name("pith.bringMainWindowToFront")
}

@MainActor
final class AppViewModel: ObservableObject {
    static let shared = AppViewModel()

    @Published var selectedSection: WorkspaceSection = .workspace
    @Published var items: [ImageTaskItem] = []
    @Published var history: [HistoryRecord] = []
    @Published var selectedItemID: String?
    @Published var selectedHistoryID: String?
    @Published var activeComparison: ComparisonSubject?
    @Published var pendingDrop: PendingDropRequest?
    @Published var latestBatchSummary: BatchCompletionSummary?
    @Published var toastMessage: String?
    @Published var toastIsWarning: Bool = false
    @Published var errorBanner: String?
    @Published var isDropTargeted: Bool = false
    @Published var searchFocusNonce: Int = 0
    @Published var workspaceSearchText: String = ""
    @Published var historySearchText: String = ""

    private var itemIndexByID: [String: Int] = [:]
    private var batchSaveModes: [String: OutputSaveMode] = [:]
    private var sessionSnapshotsBySourcePath: [String: URL] = [:]
    private var undoGroups: [[UndoRecord]] = []
    private var activeBatchUndoBuffer: [String: [UndoRecord]] = [:]
    private var batchSequence: Int = 1
    private var worker: WorkerProcess?
    private var toastDismissTask: Task<Void, Never>?

    let preferences = PithPreferences.shared

    private static var ephemeralSnapshotDirectory: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("PithComparisonSnapshots", isDirectory: true)
    }

    private init() {
        Self.purgeEphemeralSnapshots()
        loadHistoryFromDisk()
        setupWorker()

        if let bootFiles = ProcessInfo.processInfo.environment["PITH_BOOT_FILES"], !bootFiles.isEmpty {
            let bootURLs = bootFiles
                .split(separator: "\n")
                .map { URL(fileURLWithPath: String($0)) }
            if !bootURLs.isEmpty {
                Task { @MainActor [weak self] in
                    self?.handleIncomingURLs(bootURLs)
                }
            }
        }
    }

    private static var isEphemeralTestSession: Bool {
        ProcessInfo.processInfo.environment["PITH_EPHEMERAL_SESSION"] == "1"
    }

    private static func purgeEphemeralSnapshots() {
        try? FileManager.default.removeItem(at: ephemeralSnapshotDirectory)
    }

    private static let supportedSnapshotExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "svg"]

    private func captureSessionSnapshotsIfNeeded(for urls: [URL], saveMode: OutputSaveMode) {
        // Only needed when overwriting original in-place (for copy/folder mode, sourceURL remains intact!)
        guard saveMode == .overwriteOriginal else { return }
        let fm = FileManager.default
        let dir = Self.ephemeralSnapshotDirectory
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        var candidateFiles: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        if Self.supportedSnapshotExtensions.contains(fileURL.pathExtension.lowercased()) {
                            candidateFiles.append(fileURL.standardizedFileURL)
                        }
                    }
                }
            } else {
                candidateFiles.append(url.standardizedFileURL)
            }
        }

        for fileURL in candidateFiles {
            // Preserve the true uncompressed baseline if the user recompresses an already-overwritten image in this session
            if let existing = sessionSnapshotsBySourcePath[fileURL.path],
               fm.fileExists(atPath: existing.path) {
                continue
            }
            if let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
               let sz = vals.fileSize,
               sz > 0 && sz <= 50 * 1000 * 1000 {
                let snapURL = dir.appendingPathComponent("\(UUID().uuidString)_\(fileURL.lastPathComponent)")
                if (try? fm.copyItem(at: fileURL, to: snapURL)) != nil {
                    sessionSnapshotsBySourcePath[fileURL.path] = snapURL
                }
            }
        }
    }

    private func setupWorker() {
        worker = WorkerProcess(
            onEvent: { [weak self] ev in
                Task { @MainActor [weak self] in
                    self?.handleWorkerEvent(ev)
                }
            },
            onFatalError: { [weak self] message in
                Task { @MainActor [weak self] in
                    self?.errorBanner = message
                }
            }
        )
        _ = worker?.ensureRunning()
    }

    // MARK: - Full-Stage Comparison Subject

    var hasComparableSelection: Bool {
        if activeComparison != nil { return true }
        switch selectedSection {
        case .workspace:
            return items.contains(where: { $0.state.isFinished })
        case .history:
            return filteredHistory.contains(where: { FileManager.default.fileExists(atPath: $0.outputPath) })
        }
    }

    func toggleComparisonForSelected() {
        if activeComparison != nil {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
                activeComparison = nil
            }
            return
        }
        switch selectedSection {
        case .workspace:
            if let item = items.first(where: { $0.id == selectedItemID && $0.state.isFinished })
                ?? items.last(where: { $0.state.isFinished }) {
                inspectItem(item)
            }
        case .history:
            if let rec = filteredHistory.first(where: { $0.id == selectedHistoryID })
                ?? filteredHistory.first(where: { FileManager.default.fileExists(atPath: $0.outputPath) }) {
                inspectHistoryRecord(rec)
            }
        }
    }

    func closeComparison() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            activeComparison = nil
        }
    }

    func restoreActiveComparisonSubject() {
        guard let comp = activeComparison else { return }
        if let item = items.first(where: { $0.id == comp.id }) {
            restoreItem(item)
        } else if let rec = history.first(where: { $0.id == comp.id }) {
            restoreHistoryRecord(rec)
        }
        closeComparison()
    }

    // MARK: - Computed Stats

    var isProcessing: Bool {
        items.contains(where: { $0.state.isRunningOrQueued })
    }

    var canUndo: Bool {
        !undoGroups.isEmpty
    }

    var completedCount: Int {
        items.filter { $0.state.isFinished }.count
    }

    var totalCount: Int {
        items.count
    }

    var totalOriginalBytes: UInt64 {
        items.reduce(0) { acc, item in
            switch item.state {
            case .optimized, .skipped:
                return acc + item.originalSize
            default:
                return acc
            }
        }
    }

    var totalSavedBytes: UInt64 {
        items.reduce(0) { acc, item in
            if item.state == .optimized {
                return acc + item.savedBytes
            }
            return acc
        }
    }

    var totalSavedPercent: Double {
        let orig = totalOriginalBytes
        let saved = totalSavedBytes
        guard orig > 0, saved > 0 else { return 0 }
        return (Double(saved) / Double(orig)) * 100.0
    }

    var lifetimeSavedBytes: UInt64 {
        history.reduce(0) { acc, rec in
            if rec.status == "optimized" && !rec.isRestored {
                return acc + rec.savedBytes
            }
            return acc
        }
    }

    var lifetimeOptimizedCount: Int {
        history.filter { $0.status == "optimized" && !$0.isRestored }.count
    }

    var filteredWorkspaceItems: [ImageTaskItem] {
        let q = workspaceSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return items }
        return items.filter {
            $0.fileName.localizedCaseInsensitiveContains(q)
                || $0.outputFileName.localizedCaseInsensitiveContains(q)
                || $0.format.localizedCaseInsensitiveContains(q)
        }
    }

    var filteredHistory: [HistoryRecord] {
        let q = historySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return history }
        return history.filter {
            $0.fileName.localizedCaseInsensitiveContains(q)
                || $0.outputPath.localizedCaseInsensitiveContains(q)
                || $0.format.localizedCaseInsensitiveContains(q)
        }
    }

    var hasActiveSearchFilter: Bool {
        switch selectedSection {
        case .workspace:
            return !workspaceSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .history:
            return !historySearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func toggleSearchBar() {
        if activeComparison != nil {
            closeComparison()
        }
        if selectedSection == .workspace && items.isEmpty && !history.isEmpty {
            selectedSection = .history
        }
        searchFocusNonce += 1
    }

    func clearActiveSearch() {
        switch selectedSection {
        case .workspace:
            workspaceSearchText = ""
        case .history:
            historySearchText = ""
        }
    }

    var missingHistoryCount: Int {
        history.filter { !$0.outputExists }.count
    }

    // MARK: - Toast Helper

    func showToast(_ text: String, isWarning: Bool = false) {
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            toastIsWarning = isWarning
            toastMessage = text
        }
        let durationNs: UInt64 = isWarning ? 2_800_000_000 : 1_900_000_000
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }

    // MARK: - Clipboard Paste (`⌘V`) & Copy (`⌘C`)

    func pasteFromClipboard() {
        let pb = NSPasteboard.general

        // 1.Copied file URLs from Finder
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            handleIncomingURLs(urls)
            return
        }

        // 2. Copied screenshot / raw image bitmap (`⌘⌃⇧4` or copied from Safari/Figma)
        var pngData: Data?
        if let directPNG = pb.data(forType: .png) {
            pngData = directPNG
        } else if let tiffData = pb.data(forType: .tiff),
                  let rep = NSBitmapImageRep(data: tiffData) {
            pngData = rep.representation(using: .png, properties: [:])
        }

        guard let data = pngData, !data.isEmpty else {
            showToast(L10n.tr("toast.no_clipboard_image"))
            return
        }

        let targetDir: URL
        if preferences.saveMode == .customFolder && hasValidCustomOutputFolder {
            targetDir = URL(fileURLWithPath: preferences.customOutputDirPath, isDirectory: true)
        } else {
            targetDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        }

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let fileURL = targetDir.appendingPathComponent("\(L10n.tr("clipboard.filename_prefix")) \(df.string(from: Date())).png")

        do {
            try data.write(to: fileURL, options: .atomic)
            startBatch(
                urls: [fileURL],
                saveMode: .overwriteOriginal,
                qualityMode: preferences.qualityMode,
                preset: preferences.preset,
                forceNoBackupForScratch: true
            )
        } catch {
            errorBanner = L10n.fmt("error.write_clipboard_failed", error.localizedDescription)
        }
    }

    func copyImageToClipboard(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            showToast(L10n.fmt("toast.copy_missing", url.lastPathComponent), isWarning: true)
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        if let img = NSImage(contentsOf: url) {
            pb.writeObjects([url as NSURL, img])
        } else {
            pb.writeObjects([url as NSURL])
        }
        showToast(L10n.tr("toast.copied"))
    }

    func copySelectedToClipboard() {
        if let comp = activeComparison {
            copyImageToClipboard(comp.afterURL)
        } else if let item = items.first(where: { $0.id == selectedItemID }) ?? items.last(where: { $0.state.isFinished }) {
            copyImageToClipboard(item.displayURL)
        }
    }

    // MARK: - Open & Folder Panels

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("panel.open.title")
        panel.prompt = L10n.tr("panel.open.prompt")
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        var allowed: [UTType] = [.png, .jpeg, .svg, .folder]
        if let webp = UTType("org.webmproject.webp") {
            allowed.append(webp)
        }
        panel.allowedContentTypes = allowed

        if panel.runModal() == .OK, !panel.urls.isEmpty {
            handleIncomingURLs(panel.urls)
        }
    }

    func chooseCustomOutputDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("panel.output_dir.title")
        panel.prompt = L10n.tr("panel.choose_dir.prompt")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            preferences.customOutputDirPath = url.path
            return url
        }
        return nil
    }

    func chooseCustomBackupDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("panel.backup_dir.title")
        panel.prompt = L10n.tr("panel.choose_dir.prompt")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            preferences.customBackupDirPath = url.path
            return url
        }
        return nil
    }

    var hasValidCustomOutputFolder: Bool {
        let p = preferences.customOutputDirPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue
    }

    func handleIncomingURLs(_ urls: [URL]) {
        let validURLs = urls
            .filter { $0.isFileURL }
            .map { $0.standardizedFileURL }
        guard !validURLs.isEmpty else { return }

        // Pre-validate that at least one supported image exists so unsupported drops give immediate feedback
        switch Self.preflightSupportedFiles(in: validURLs) {
        case .supportedFound:
            break
        case .unsupportedFormat(let ext):
            showToast(L10n.fmt("toast.unsupported_format", ext.uppercased()), isWarning: true)
            return
        case .noImagesFound:
            showToast(L10n.tr("toast.no_supported_images"), isWarning: true)
            return
        }

        selectedSection = .workspace
        errorBanner = nil

        let forceAuto = ProcessInfo.processInfo.environment["PITH_AUTO_START"] == "1"
        if preferences.askBeforeCompress && !forceAuto {
            let previewSize = Self.estimateSize(of: validURLs)
            pendingDrop = PendingDropRequest(urls: validURLs, totalPreviewBytes: previewSize)
        } else {
            if (preferences.saveMode == .customFolder && !hasValidCustomOutputFolder)
                || (preferences.saveMode == .overwriteOriginal
                    && preferences.backupStrategy == .customDir
                    && !preferences.hasValidCustomBackupFolder)
            {
                let previewSize = Self.estimateSize(of: validURLs)
                pendingDrop = PendingDropRequest(urls: validURLs, totalPreviewBytes: previewSize)
                return
            }
            startBatch(
                urls: validURLs,
                saveMode: preferences.saveMode,
                qualityMode: preferences.qualityMode,
                preset: preferences.preset
            )
        }
    }

    func confirmPendingDrop(
        saveMode: OutputSaveMode,
        qualityMode: CompressionQualityMode,
        preset: CompressionPreset,
        rememberChoice: Bool
    ) {
        guard let req = pendingDrop else { return }
        if saveMode == .customFolder && !hasValidCustomOutputFolder {
            guard chooseCustomOutputDirectory() != nil else { return }
        }
        if saveMode == .overwriteOriginal
            && preferences.backupStrategy == .customDir
            && !preferences.hasValidCustomBackupFolder
        {
            guard chooseCustomBackupDirectory() != nil else { return }
        }

        preferences.saveMode = saveMode
        preferences.qualityMode = qualityMode
        preferences.preset = preset
        if rememberChoice {
            preferences.askBeforeCompress = false
        }

        pendingDrop = nil
        startBatch(urls: req.urls, saveMode: saveMode, qualityMode: qualityMode, preset: preset)
    }

    func cancelPendingDrop() {
        pendingDrop = nil
    }

    private enum PreflightCheckResult {
        case supportedFound
        case unsupportedFormat(String)
        case noImagesFound
    }

    private static let knownUnsupportedImageExtensions: Set<String> = [
        "heic", "heif", "avif", "gif", "bmp", "tif", "tiff", "ico", "psd", "raw", "cr2", "nef", "arw", "dng"
    ]

    private static func preflightSupportedFiles(in urls: [URL]) -> PreflightCheckResult {
        let fm = FileManager.default
        var firstUnsupportedImageExt: String?

        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let child as URL in enumerator {
                        let ext = child.pathExtension.lowercased()
                        if supportedSnapshotExtensions.contains(ext) {
                            return .supportedFound
                        }
                        if firstUnsupportedImageExt == nil && knownUnsupportedImageExtensions.contains(ext) {
                            firstUnsupportedImageExt = ext
                        }
                    }
                }
            } else {
                let ext = url.pathExtension.lowercased()
                if supportedSnapshotExtensions.contains(ext) {
                    return .supportedFound
                }
                if firstUnsupportedImageExt == nil && knownUnsupportedImageExtensions.contains(ext) {
                    firstUnsupportedImageExt = ext
                }
            }
        }

        if let ext = firstUnsupportedImageExt {
            return .unsupportedFormat(ext)
        }
        return .noImagesFound
    }

    private static func estimateSize(of urls: [URL]) -> UInt64 {
        var total: UInt64 = 0
        for u in urls {
            if let vals = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               vals.isRegularFile == true,
               let sz = vals.fileSize {
                total += UInt64(max(0, sz))
            }
        }
        return total
    }

    // MARK: - Batch Execution

    func startBatch(
        urls: [URL],
        saveMode: OutputSaveMode,
        qualityMode: CompressionQualityMode,
        preset: CompressionPreset,
        forceNoBackupForScratch: Bool = false
    ) {
        let filePaths = urls.map(\.path)
        guard !filePaths.isEmpty else { return }

        errorBanner = nil
        latestBatchSummary = nil
        activeComparison = nil

        captureSessionSnapshotsIfNeeded(for: urls, saveMode: saveMode)

        let incomingSet = Set(filePaths)
        if items.contains(where: { incomingSet.contains($0.sourceURL.path) && $0.state.isFinished }) {
            items.removeAll { incomingSet.contains($0.sourceURL.path) && $0.state.isFinished }
            rebuildIndexMap()
        }

        let batchID = "batch-\(batchSequence)"
        batchSequence += 1
        batchSaveModes[batchID] = saveMode
        activeBatchUndoBuffer[batchID] = []

        let outputDir: String?
        let outputSuffix: String?
        let backupMode: String
        let backupDirPath: String?

        switch saveMode {
        case .copyWithSuffix:
            outputDir = nil
            outputSuffix = preferences.normalizedSuffix
            backupMode = "none"
            backupDirPath = nil

        case .customFolder:
            outputDir = preferences.customOutputDirPath
            outputSuffix = nil
            backupMode = "none"
            backupDirPath = nil

        case .overwriteOriginal:
            outputDir = nil
            outputSuffix = nil
            if forceNoBackupForScratch {
                backupMode = "none"
                backupDirPath = nil
            } else {
                switch preferences.backupStrategy {
                case .trash:
                    backupMode = "trash"
                    backupDirPath = nil
                case .customDir:
                    if preferences.hasValidCustomBackupFolder {
                        backupMode = "backup_dir"
                        backupDirPath = preferences.customBackupDirPath
                    } else {
                        backupMode = "trash"
                        backupDirPath = nil
                    }
                case .none:
                    backupMode = "none"
                    backupDirPath = nil
                }
            }
        }

        let payload = WorkerEnqueuePayload(
            batch_id: batchID,
            paths: filePaths,
            options: .init(
                quality_mode: qualityMode.rawValue,
                preset: preset.rawValue,
                keep_metadata: !preferences.stripMetadata,
                strip_icc: !preferences.keepICC,
                output_dir: outputDir,
                output_suffix: outputSuffix,
                backup_mode: backupMode,
                backup_dir: backupDirPath
            )
        )
        worker?.send(payload)
    }

    // MARK: - Actions

    func stopAll() {
        worker?.send(WorkerCancelPayload(id: nil, batch_id: nil))
    }

    func clearList() {
        if isProcessing {
            stopAll()
        }
        items.removeAll()
        itemIndexByID.removeAll()
        selectedItemID = nil
        activeComparison = nil
        latestBatchSummary = nil
        errorBanner = nil
        sessionSnapshotsBySourcePath.removeAll()
        Self.purgeEphemeralSnapshots()
    }

    func recompressAll() {
        guard !items.isEmpty else { return }
        let urls = items.map(\.sourceURL).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else { return }
        items.removeAll()
        itemIndexByID.removeAll()
        handleIncomingURLs(urls)
    }

    func recompressItem(_ item: ImageTaskItem) {
        guard FileManager.default.fileExists(atPath: item.sourceURL.path) else { return }
        removeItem(item)
        handleIncomingURLs([item.sourceURL])
    }

    func removeItem(_ item: ImageTaskItem) {
        if item.state.isRunningOrQueued {
            worker?.send(WorkerCancelPayload(id: item.id, batch_id: item.batchID))
        }
        items.removeAll { $0.id == item.id }
        if selectedItemID == item.id {
            selectedItemID = items.last?.id
        }
        rebuildIndexMap()
    }

    func inspectItem(_ item: ImageTaskItem) {
        guard item.state.isFinished else { return }
        let afterURL = item.displayURL
        guard FileManager.default.fileExists(atPath: afterURL.path) else {
            showToast(L10n.fmt("toast.compare_missing", item.fileName), isWarning: true)
            return
        }
        selectedItemID = item.id
        withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
            activeComparison = ComparisonSubject(
                id: item.id,
                title: item.fileName,
                format: item.format,
                beforeURL: item.originalComparisonURL,
                afterURL: afterURL,
                originalSize: item.originalSize,
                newSize: item.newSize,
                savedBytes: item.savedBytes,
                savedPercent: item.savedPercent,
                durationMs: item.durationMs,
                canRestore: item.canRestore,
                revision: item.revision
            )
        }
    }

    func inspectHistoryRecord(_ record: HistoryRecord) {
        guard FileManager.default.fileExists(atPath: record.outputPath) else {
            objectWillChange.send()
            showToast(L10n.fmt("toast.compare_missing", record.fileName), isWarning: true)
            return
        }
        selectedHistoryID = record.id
        let before = sessionSnapshotsBySourcePath[record.sourcePath] ?? record.originalComparisonURL
        withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
            activeComparison = ComparisonSubject(
                id: record.id,
                title: record.fileName,
                format: record.format,
                beforeURL: before,
                afterURL: record.outputURL,
                originalSize: record.originalSize,
                newSize: record.newSize,
                savedBytes: record.savedBytes,
                savedPercent: record.savedPercent,
                durationMs: record.durationMs,
                canRestore: record.canRestore,
                revision: record.isRestored ? 1 : 0
            )
        }
    }

    func revealURLInFinder(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            objectWillChange.send()
            showToast(L10n.fmt("toast.reveal_missing", url.lastPathComponent), isWarning: true)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func revealItemInFinder(_ item: ImageTaskItem) {
        revealURLInFinder(item.displayURL)
    }

    func restoreItem(_ item: ImageTaskItem) {
        guard let backupURL = item.backupURL, FileManager.default.fileExists(atPath: backupURL.path) else {
            showToast(L10n.tr("toast.backup_missing"), isWarning: true)
            return
        }
        worker?.send(
            WorkerRestorePayload(
                id: item.id,
                backup_path: backupURL.path,
                target_path: item.sourceURL.path
            )
        )
        pruneUndoRecord(itemID: item.id)
    }

    func restoreHistoryRecord(_ record: HistoryRecord) {
        guard let backupPath = record.backupPath, FileManager.default.fileExists(atPath: backupPath) else {
            objectWillChange.send()
            showToast(L10n.tr("toast.backup_missing"), isWarning: true)
            return
        }
        worker?.send(
            WorkerRestorePayload(
                id: record.id,
                backup_path: backupPath,
                target_path: record.sourcePath
            )
        )
        pruneUndoRecord(itemID: record.id)
    }

    func removeHistoryRecord(_ record: HistoryRecord) {
        history.removeAll { $0.id == record.id }
        if selectedHistoryID == record.id {
            selectedHistoryID = nil
        }
        saveHistoryToDisk()
    }

    func pruneMissingHistoryRecords() {
        let beforeCount = history.count
        history.removeAll { !$0.outputExists }
        let removed = beforeCount - history.count
        if let sel = selectedHistoryID, !history.contains(where: { $0.id == sel }) {
            selectedHistoryID = nil
        }
        saveHistoryToDisk()
        if removed > 0 {
            showToast(L10n.fmt("toast.pruned_missing", removed))
        }
    }

    private func pruneUndoRecord(itemID: String) {
        for idx in undoGroups.indices.reversed() {
            undoGroups[idx].removeAll { $0.itemID == itemID || $0.historyID == itemID }
            if undoGroups[idx].isEmpty {
                undoGroups.remove(at: idx)
            }
        }
    }

    func undoLastBatch() {
        while let lastGroup = undoGroups.popLast() {
            let validRecords = lastGroup.filter { FileManager.default.fileExists(atPath: $0.backupURL.path) }
            guard !validRecords.isEmpty else { continue }
            for record in validRecords {
                worker?.send(
                    WorkerRestorePayload(
                        id: record.itemID,
                        backup_path: record.backupURL.path,
                        target_path: record.targetURL.path
                    )
                )
            }
            latestBatchSummary = nil
            return
        }
    }

    func clearHistory() {
        history.removeAll()
        selectedHistoryID = nil
        saveHistoryToDisk()
    }

    func shutdownWorker() {
        worker?.shutdown()
        Self.purgeEphemeralSnapshots()
    }

    // MARK: - Persistence

    private func loadHistoryFromDisk() {
        let url = PithPreferences.historyFileURL
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let loaded = try? decoder.decode([HistoryRecord].self, from: data) {
            self.history = loaded
        }
    }

    private func saveHistoryToDisk() {
        guard !Self.isEphemeralTestSession else { return }
        let url = PithPreferences.historyFileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(history) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func appendHistory(from item: ImageTaskItem, statusStr: String, errorMsg: String? = nil) {
        let rec = HistoryRecord(
            id: "\(Int(item.completedAt.timeIntervalSince1970 * 1000))-\(item.id)",
            timestamp: item.completedAt,
            sourcePath: item.sourceURL.path,
            outputPath: item.outputURL.path,
            saveMode: item.saveMode,
            format: item.format,
            status: statusStr,
            originalSize: item.originalSize,
            newSize: item.newSize,
            savedBytes: item.savedBytes,
            savedPercent: item.savedPercent,
            durationMs: item.durationMs,
            backupPath: item.backupURL?.path,
            isRestored: false,
            errorMessage: errorMsg
        )
        history.insert(rec, at: 0)
        if history.count > 1000 {
            history.removeLast(history.count - 1000)
        }
        saveHistoryToDisk()
    }

    // MARK: - Worker Events

    private func rebuildIndexMap() {
        itemIndexByID.removeAll(keepingCapacity: true)
        for (idx, item) in items.enumerated() {
            itemIndexByID[item.id] = idx
        }
    }

    private func handleWorkerEvent(_ ev: WorkerIncomingEvent) {
        switch ev.event {
        case "queued":
            guard let id = ev.id, let path = ev.path else { return }
            let bID = ev.batch_id ?? "batch"
            let mode = batchSaveModes[bID] ?? preferences.saveMode
            let origSize = ev.original_size ?? 0
            let srcURL = URL(fileURLWithPath: path)
            let newItem = ImageTaskItem(
                id: id,
                batchID: bID,
                sourceURL: srcURL,
                outputURL: srcURL,
                saveMode: mode,
                format: ev.format ?? "img",
                originalSize: origSize,
                newSize: origSize,
                savedBytes: 0,
                savedPercent: 0,
                durationMs: 0,
                backupURL: nil,
                state: .queued,
                sessionOriginalSnapshotURL: sessionSnapshotsBySourcePath[srcURL.path]
            )
            itemIndexByID[id] = items.count
            items.append(newItem)
            if selectedItemID == nil {
                selectedItemID = id
            }

        case "started":
            guard let id = ev.id, let idx = itemIndexByID[id] else { return }
            items[idx].state = .processing(0.10)

        case "progress":
            guard let id = ev.id, let idx = itemIndexByID[id] else { return }
            let p = min(max(ev.progress ?? 0.5, 0.05), 0.99)
            items[idx].state = .processing(p)

        case "completed":
            guard let id = ev.id, let idx = itemIndexByID[id] else { return }
            let orig = ev.original_size ?? items[idx].originalSize
            let newSz = ev.new_size ?? orig
            let saved = ev.saved_bytes ?? 0
            let pct = ev.saved_percent ?? 0
            let dur = ev.duration_ms ?? 0
            let backupURL = ev.backup_path.map { URL(fileURLWithPath: $0) }
            if let outPath = ev.output_path {
                items[idx].outputURL = URL(fileURLWithPath: outPath)
            }

            items[idx].originalSize = orig
            items[idx].newSize = newSz
            items[idx].savedBytes = saved
            items[idx].savedPercent = pct
            items[idx].durationMs = dur
            items[idx].backupURL = backupURL
            items[idx].completedAt = Date()
            if let fmt = ev.format {
                items[idx].format = fmt
            }

            switch ev.status {
            case "optimized":
                items[idx].state = .optimized
                items[idx].revision += 1
                selectedItemID = id
                appendHistory(from: items[idx], statusStr: "optimized")
                let latestHistID = history.first?.id
                if let backupURL, items[idx].saveMode == .overwriteOriginal {
                    let bID = items[idx].batchID
                    let rec = UndoRecord(
                        itemID: id,
                        historyID: latestHistID,
                        targetURL: items[idx].sourceURL,
                        backupURL: backupURL,
                        originalSize: orig
                    )
                    activeBatchUndoBuffer[bID, default: []].append(rec)
                }
            case "cancelled":
                items[idx].state = .cancelled
            default:
                items[idx].state = .skipped
                selectedItemID = id
                appendHistory(from: items[idx], statusStr: "skipped")
            }

        case "failed":
            guard let id = ev.id, let idx = itemIndexByID[id] else { return }
            let errText = ev.error ?? L10n.tr("error.processing_failed")
            items[idx].state = .failed(errText)
            items[idx].completedAt = Date()
            appendHistory(from: items[idx], statusStr: "failed", errorMsg: errText)

        case "batch_completed":
            guard let bID = ev.batch_id else { return }
            let undoRecords = activeBatchUndoBuffer.removeValue(forKey: bID) ?? []
            if !undoRecords.isEmpty {
                undoGroups.append(undoRecords)
            }

            let batchItems = items.filter { $0.batchID == bID }
            if batchItems.isEmpty {
                if ev.total == 0 {
                    showToast(L10n.tr("toast.no_supported_images"), isWarning: true)
                }
                return
            }

            var optCount = 0
            var skipCount = 0
            var failCount = 0
            var origSum: UInt64 = 0
            var newSum: UInt64 = 0
            var savedSum: UInt64 = 0

            for it in batchItems {
                switch it.state {
                case .optimized:
                    optCount += 1
                    origSum += it.originalSize
                    newSum += it.newSize
                    savedSum += it.savedBytes
                case .skipped:
                    skipCount += 1
                    origSum += it.originalSize
                    newSum += it.newSize
                case .failed:
                    failCount += 1
                default:
                    break
                }
            }

            let pct = (origSum > 0 && savedSum > 0) ? (Double(savedSum) / Double(origSum)) * 100.0 : 0.0
            let mode = batchSaveModes[bID] ?? preferences.saveMode

            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                latestBatchSummary = BatchCompletionSummary(
                    batchID: bID,
                    totalFiles: batchItems.count,
                    optimizedCount: optCount,
                    skippedCount: skipCount,
                    failedCount: failCount,
                    originalBytes: origSum,
                    newBytes: newSum,
                    savedBytes: savedSum,
                    savedPercent: pct,
                    saveMode: mode,
                    primaryOutputURL: batchItems.first?.displayURL,
                    canRestoreBatch: !undoRecords.isEmpty
                )
            }

            if preferences.playCompletionSound
                && ProcessInfo.processInfo.environment["PITH_AUTO_START"] != "1"
            {
                NSSound(named: NSSound.Name("Glass"))?.play()
            }

        case "restored":
            if ev.ok == true {
                if let targetPath = ev.target_path, let oldSnap = sessionSnapshotsBySourcePath.removeValue(forKey: targetPath) {
                    try? FileManager.default.removeItem(at: oldSnap)
                }
                if let id = ev.id, let idx = itemIndexByID[id] {
                    if let oldSnap = sessionSnapshotsBySourcePath.removeValue(forKey: items[idx].sourceURL.path) {
                        try? FileManager.default.removeItem(at: oldSnap)
                    }
                    items[idx].newSize = items[idx].originalSize
                    items[idx].savedBytes = 0
                    items[idx].savedPercent = 0
                    items[idx].state = .restored
                    items[idx].revision += 1
                } else if let targetPath = ev.target_path {
                    for idx in items.indices where items[idx].sourceURL.path == targetPath && items[idx].state == .optimized {
                        items[idx].newSize = items[idx].originalSize
                        items[idx].savedBytes = 0
                        items[idx].savedPercent = 0
                        items[idx].state = .restored
                        items[idx].revision += 1
                    }
                }

                var changedHistory = false
                if let id = ev.id, let hIdx = history.firstIndex(where: { $0.id == id }) {
                    history[hIdx].isRestored = true
                    history[hIdx].newSize = history[hIdx].originalSize
                    history[hIdx].savedBytes = 0
                    history[hIdx].savedPercent = 0
                    changedHistory = true
                } else if let targetPath = ev.target_path,
                          let hIdx = history.firstIndex(where: { $0.sourcePath == targetPath && !$0.isRestored && $0.status == "optimized" }) {
                    history[hIdx].isRestored = true
                    history[hIdx].newSize = history[hIdx].originalSize
                    history[hIdx].savedBytes = 0
                    history[hIdx].savedPercent = 0
                    changedHistory = true
                }
                if changedHistory {
                    saveHistoryToDisk()
                }
                showToast(L10n.tr("toast.restored_original"))
            } else if let err = ev.error {
                errorBanner = L10n.fmt("error.restore_failed", err)
            }

        case "protocol_error":
            if let err = ev.error {
                errorBanner = err
            }

        default:
            break
        }
    }
}
