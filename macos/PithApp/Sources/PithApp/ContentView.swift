import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var preferences: PithPreferences
    @State private var showConfigPopover: Bool = false

    var body: some View {
        NavigationSplitView {
            SidebarView(viewModel: viewModel)
        } detail: {
            ZStack(alignment: .top) {
                if let comparison = viewModel.activeComparison {
                    ComparisonTheaterView(
                        subject: comparison,
                        onClose: { viewModel.closeComparison() },
                        onCopyImage: { viewModel.copyImageToClipboard($0) },
                        onReveal: { viewModel.revealURLInFinder($0) },
                        onRestore: { viewModel.restoreActiveComparisonSubject() }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
                } else {
                    switch viewModel.selectedSection {
                    case .workspace:
                        WorkspaceDetailView(viewModel: viewModel, preferences: preferences)
                    case .history:
                        HistoryDetailView(viewModel: viewModel, preferences: preferences)
                    }
                }

                if let banner = viewModel.errorBanner {
                    FloatingAlertPill(message: banner, style: .error) {
                        viewModel.errorBanner = nil
                    }
                    .padding(.top, 12)
                } else if let toast = viewModel.toastMessage {
                    FloatingAlertPill(
                        message: toast,
                        style: viewModel.toastIsWarning ? .warning : .success,
                        onDismiss: viewModel.toastIsWarning ? { viewModel.toastMessage = nil } : nil
                    )
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(minWidth: 560)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        showConfigPopover.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: preferences.qualityMode.icon)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(
                                    preferences.qualityMode == .smart
                                        ? Color(nsColor: .systemGreen)
                                        : Color.accentColor
                                )

                            Text("\(preferences.qualityMode.title) · \(preferences.preset.title) · \(preferences.saveMode.shortTitle)")
                                .font(.system(size: 12, weight: .medium))

                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 4)
                    }
                    .help(L10n.tr("toolbar.config.help"))
                    .popover(isPresented: $showConfigPopover, arrowEdge: .bottom) {
                        CompressionConfigPopover(
                            preferences: preferences,
                            onSelectSaveMode: { selectOutputMode($0) }
                        )
                    }
                }

                ToolbarSpacer(.flexible)

                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        viewModel.pasteFromClipboard()
                    } label: {
                        Label(L10n.tr("toolbar.paste"), systemImage: "doc.on.clipboard")
                    }
                    .help(L10n.tr("toolbar.paste.help"))

                    Button {
                        viewModel.presentOpenPanel()
                    } label: {
                        Label(L10n.tr("toolbar.add"), systemImage: "plus")
                    }
                    .help(L10n.tr("toolbar.add.help"))
                }
            }
        }
        .frame(minWidth: 780, idealWidth: 1020, minHeight: 520, idealHeight: 650)
        .sheet(item: $viewModel.pendingDrop) { pending in
            DropConfirmSheet(
                request: pending,
                preferences: preferences,
                onChooseOutputFolder: { _ = viewModel.chooseCustomOutputDirectory() },
                onChooseBackupFolder: { _ = viewModel.chooseCustomBackupDirectory() },
                onConfirm: { mode, qMode, preset, remember in
                    viewModel.confirmPendingDrop(
                        saveMode: mode,
                        qualityMode: qMode,
                        preset: preset,
                        rememberChoice: remember
                    )
                },
                onCancel: {
                    viewModel.cancelPendingDrop()
                }
            )
        }
    }

    private func selectOutputMode(_ mode: OutputSaveMode) {
        if mode == .customFolder && !viewModel.hasValidCustomOutputFolder {
            guard viewModel.chooseCustomOutputDirectory() != nil else { return }
        }
        if mode == .overwriteOriginal
            && preferences.backupStrategy == .customDir
            && !preferences.hasValidCustomBackupFolder
        {
            guard viewModel.chooseCustomBackupDirectory() != nil else { return }
        }
        preferences.saveMode = mode
    }
}

// MARK: - Liquid Glass Floating Sidebar

private struct SidebarView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        List(selection: $viewModel.selectedSection) {
            Section {
                NavigationLink(value: WorkspaceSection.workspace) {
                    HStack {
                        Label(WorkspaceSection.workspace.title, systemImage: WorkspaceSection.workspace.icon)
                        Spacer()
                        if !viewModel.items.isEmpty {
                            Text("\(viewModel.items.count)")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                NavigationLink(value: WorkspaceSection.history) {
                    HStack {
                        Label(WorkspaceSection.history.title, systemImage: WorkspaceSection.history.icon)
                        Spacer()
                        if !viewModel.history.isEmpty {
                            Text("\(viewModel.history.count)")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 185, ideal: 205, max: 245)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.tr("sidebar.total_saved"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(PithFormatters.bytes(viewModel.lifetimeSavedBytes))
                    .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)

                Text(L10n.fmt("sidebar.optimized_count", viewModel.lifetimeOptimizedCount))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(12)
        }
    }
}

// MARK: - Workspace Detail Canvas

private struct WorkspaceDetailView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var preferences: PithPreferences

    var body: some View {
        ZStack {
            if viewModel.items.isEmpty {
                LiquidDropStageView(
                    isTargeted: viewModel.isDropTargeted,
                    preferences: preferences,
                    onPickOutputFolder: { _ = viewModel.chooseCustomOutputDirectory() },
                    onPickBackupFolder: { _ = viewModel.chooseCustomBackupDirectory() },
                    onBrowse: { viewModel.presentOpenPanel() },
                    onPaste: { viewModel.pasteFromClipboard() }
                )
            } else {
                VStack(spacing: 0) {
                    CollectionSubheaderBar(
                        title: L10n.tr("workspace.current_queue"),
                        totalCount: viewModel.items.count,
                        filteredCount: viewModel.filteredWorkspaceItems.count,
                        query: $viewModel.workspaceSearchText,
                        placeholder: L10n.tr("workspace.filter_placeholder"),
                        focusNonce: viewModel.searchFocusNonce,
                        layoutMode: $preferences.itemLayoutMode
                    )
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 6)

                    if viewModel.filteredWorkspaceItems.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(.tertiary)
                            Text(L10n.tr("workspace.no_match"))
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            VStack(spacing: 12) {
                                if let summary = viewModel.latestBatchSummary {
                                    CompletionGlassHeroCard(
                                        summary: summary,
                                        onReveal: {
                                            if let url = summary.primaryOutputURL {
                                                viewModel.revealURLInFinder(url)
                                            }
                                        },
                                        onUndoBatch: {
                                            viewModel.undoLastBatch()
                                        },
                                        onDismiss: {
                                            withAnimation(.easeOut(duration: 0.18)) {
                                                viewModel.latestBatchSummary = nil
                                            }
                                        }
                                    )
                                }

                                switch preferences.itemLayoutMode {
                                case .list:
                                    LazyVStack(spacing: 10) {
                                        ForEach(viewModel.filteredWorkspaceItems) { item in
                                            AssetTaskCardRow(
                                                item: item,
                                                isSelected: viewModel.selectedItemID == item.id,
                                                onSelect: { viewModel.selectedItemID = item.id },
                                                onCopy: { viewModel.copyImageToClipboard(item.displayURL) },
                                                onInspect: { viewModel.inspectItem(item) },
                                                onReveal: { viewModel.revealItemInFinder(item) },
                                                onRestore: { viewModel.restoreItem(item) },
                                                onRecompress: { viewModel.recompressItem(item) },
                                                onRemove: { viewModel.removeItem(item) }
                                            )
                                        }
                                    }

                                case .grid:
                                    LazyVGrid(
                                        columns: [GridItem(.adaptive(minimum: 184, maximum: 236), spacing: 14)],
                                        spacing: 14
                                    ) {
                                        ForEach(viewModel.filteredWorkspaceItems) { item in
                                            AssetTaskGridCard(
                                                item: item,
                                                isSelected: viewModel.selectedItemID == item.id,
                                                onSelect: { viewModel.selectedItemID = item.id },
                                                onCopy: { viewModel.copyImageToClipboard(item.displayURL) },
                                                onInspect: { viewModel.inspectItem(item) },
                                                onReveal: { viewModel.revealItemInFinder(item) },
                                                onRestore: { viewModel.restoreItem(item) },
                                                onRecompress: { viewModel.recompressItem(item) },
                                                onRemove: { viewModel.removeItem(item) }
                                            )
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 14)
                            .padding(.bottom, 24)
                        }
                    }
                }
                .safeAreaBar(edge: .bottom) {
                    FloatingWorkspaceCapsuleBar(viewModel: viewModel)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                }
            }

            if viewModel.isDropTargeted && !viewModel.items.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .padding(14)

                    Label(L10n.tr("workspace.drop_overlay"), systemImage: "plus.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.tint(.accentColor), in: .capsule)
                }
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDrop(of: [.fileURL], isTargeted: $viewModel.isDropTargeted) { providers in
            handleFileProvidersDrop(providers)
        }
    }

    private func handleFileProvidersDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var collectedURLs: [URL] = []

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                var resolved: URL?
                if let url = item as? URL {
                    resolved = url
                } else if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let str = item as? String {
                    resolved = URL(string: str)
                }
                if let url = resolved {
                    lock.lock()
                    collectedURLs.append(url)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            if !collectedURLs.isEmpty {
                viewModel.handleIncomingURLs(collectedURLs)
            }
        }
        return true
    }
}

// MARK: - 2026 Liquid Glass Optical Drop Stage

private struct LiquidDropStageView: View {
    let isTargeted: Bool
    @ObservedObject var preferences: PithPreferences
    let onPickOutputFolder: () -> Void
    let onPickBackupFolder: () -> Void
    let onBrowse: () -> Void
    let onPaste: () -> Void

    @Namespace private var modeMorphNamespace

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            // Optical Concentric Glass Lens Emblem
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                (isTargeted ? Color.accentColor : Color(nsColor: .systemGreen)).opacity(isTargeted ? 0.24 : 0.11),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 6,
                            endRadius: 80
                        )
                    )
                    .frame(width: 152, height: 152)
                    .scaleEffect(isTargeted ? 1.12 : 1.0)

                Image(systemName: isTargeted ? "arrow.down.circle.fill" : "photo.stack")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(isTargeted ? Color.white : Color.primary)
                    .frame(width: 82, height: 82)
                    .glassEffect(
                        isTargeted ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                        in: .circle
                    )
                    .scaleEffect(isTargeted ? 1.06 : 1.0)
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.8), value: isTargeted)

            VStack(spacing: 7) {
                Text(isTargeted ? L10n.tr("dropstage.release_to_import") : L10n.tr("dropstage.drag_or_paste"))
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.3)

                Text(
                    preferences.qualityMode == .smart
                        ? L10n.tr("dropstage.subtitle_smart")
                        : L10n.tr("dropstage.subtitle_lossless")
                )
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }

            // Output Destination Switcher with guaranteed crisp white-on-blue contrast
            HStack(spacing: 6) {
                ForEach(OutputSaveMode.allCases) { mode in
                    let active = preferences.saveMode == mode
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                            if mode == .customFolder && preferences.customOutputDirPath.isEmpty {
                                onPickOutputFolder()
                            }
                            if mode == .overwriteOriginal
                                && preferences.backupStrategy == .customDir
                                && !preferences.hasValidCustomBackupFolder
                            {
                                onPickBackupFolder()
                            }
                            preferences.saveMode = mode
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode.iconName)
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                            Text(mode.shortTitle)
                                .font(.system(size: 12, weight: active ? .semibold : .medium))
                        }
                        .foregroundStyle(active ? Color.white : Color.primary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6.5)
                        .background(
                            Capsule()
                                .fill(active ? Color.accentColor : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .glassEffect(.regular, in: .capsule)

            HStack(spacing: 12) {
                Button(action: onBrowse) {
                    Label(L10n.tr("dropstage.choose_files"), systemImage: "folder")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)

                Button(action: onPaste) {
                    Label(L10n.tr("dropstage.paste_clipboard"), systemImage: "doc.on.clipboard")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.05) : Color.primary.opacity(0.018))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(
                            isTargeted ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.07),
                            lineWidth: isTargeted ? 1.8 : 1.0
                        )
                )
                .padding(20)
        )
        .padding(8)
    }
}

// MARK: - Completion Liquid Glass Hero Pod

private struct CompletionGlassHeroCard: View {
    let summary: BatchCompletionSummary
    let onReveal: () -> Void
    let onUndoBatch: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: summary.optimizedCount > 0 ? "checkmark.circle.fill" : "info.circle.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(summary.optimizedCount > 0 ? Color(nsColor: .systemGreen) : Color.accentColor)

            VStack(alignment: .leading, spacing: 3) {
                if summary.optimizedCount > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(L10n.tr("hero.done"))
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()

                        Text("-\(PithFormatters.bytes(summary.savedBytes)) (-\(PithFormatters.percent(summary.savedPercent)))")
                            .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color(nsColor: .systemGreen))
                            .lineLimit(1)
                            .fixedSize()
                    }

                    Text(
                        L10n.fmt(
                            "hero.done_detail",
                            summary.optimizedCount,
                            PithFormatters.bytes(summary.originalBytes),
                            PithFormatters.bytes(summary.newBytes),
                            summary.saveMode.shortTitle
                        )
                    )
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                } else if summary.skippedCount > 0 && summary.failedCount == 0 {
                    Text(L10n.tr("hero.already_optimal"))
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(L10n.fmt("hero.already_optimal_detail", summary.skippedCount))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(L10n.fmt("hero.finished_with_failures", summary.failedCount))
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                if summary.primaryOutputURL != nil && summary.failedCount < summary.totalFiles {
                    Button(action: onReveal) {
                        Label(L10n.tr("action.finder"), systemImage: "folder")
                            .fixedSize()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }

                if summary.canRestoreBatch {
                    Button(action: onUndoBatch) {
                        Label(L10n.tr("action.restore"), systemImage: "arrow.uturn.backward")
                            .fixedSize()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
            }
            .fixedSize()

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(5)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .glassEffect(
            summary.optimizedCount > 0
                ? .regular.tint(Color(nsColor: .systemGreen).opacity(0.25))
                : .regular,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }
}

// MARK: - Tactile Asset Row (with Direct Drag-Out & Clipboard Copy)

private struct AssetTaskCardRow: View {
    let item: ImageTaskItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onInspect: () -> Void
    let onReveal: () -> Void
    let onRestore: () -> Void
    let onRecompress: () -> Void
    let onRemove: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        HStack(spacing: 13) {
            ThumbnailView(url: item.displayURL, revision: item.revision)
                .draggable(item.displayURL)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.fileName)
                        .font(.system(size: 13.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(item.formatBadge)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill(Color.primary.opacity(0.07))
                        )
                }

                if case .failed(let reason) = item.state {
                    Text(reason)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                } else {
                    Text(item.destinationLabel)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 12)

            sizeReadout
                .fixedSize()

            statusPill
                .fixedSize()

            actionCluster
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(0.11)
                        : (isHovered ? Color.primary.opacity(0.05) : Color.primary.opacity(0.025))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.06),
                    lineWidth: isSelected ? 1.2 : 0.8
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(count: 2, perform: onInspect)
        .onTapGesture(count: 1, perform: onSelect)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button(action: onCopy) {
                Label(L10n.tr("action.copy_image"), systemImage: "doc.on.doc")
            }
            Button(action: onInspect) {
                Label(L10n.tr("action.compare_1to1"), systemImage: "slider.horizontal.below.rectangle")
            }
            Button(action: onReveal) {
                Label(L10n.tr("action.reveal_in_finder"), systemImage: "folder")
            }
            if item.canRestore {
                Button(action: onRestore) {
                    Label(L10n.tr("action.restore_original"), systemImage: "arrow.uturn.backward")
                }
            }
            Button(action: onRecompress) {
                Label(L10n.tr("action.recompress"), systemImage: "arrow.clockwise")
            }
            .disabled(item.state.isRunningOrQueued)
            Divider()
            Button(role: .destructive, action: onRemove) {
                Label(L10n.tr("action.remove"), systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private var sizeReadout: some View {
        if item.state == .optimized {
            HStack(spacing: 5) {
                Text(PithFormatters.bytes(item.originalSize))
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.tertiary)
                Text(PithFormatters.bytes(item.newSize))
                    .fontWeight(.semibold)
            }
            .font(.system(size: 12).monospacedDigit())
        } else {
            Text(PithFormatters.bytes(item.originalSize))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch item.state {
        case .queued:
            Text(L10n.tr("status.queued"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

        case .processing(let p):
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("\(Int(p * 100))%")
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

        case .optimized:
            Text("-\(PithFormatters.percent(item.savedPercent))")
                .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(Color(nsColor: .systemGreen))
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(
                    Capsule().fill(Color(nsColor: .systemGreen).opacity(0.14))
                )

        case .skipped:
            Text(L10n.tr("status.optimal"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.06)))

        case .restored:
            Text(L10n.tr("status.restored"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.accentColor.opacity(0.13)))

        case .cancelled:
            Text(L10n.tr("status.stopped"))
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)

        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private var actionCluster: some View {
        HStack(spacing: 2) {
            if item.canRestore {
                Button(action: onRestore) {
                    Text(L10n.tr("action.restore"))
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help(L10n.tr("action.restore_original"))
            }

            if item.state.isFinished {
                Button(action: onInspect) {
                    HStack(spacing: 3) {
                        Image(systemName: "slider.horizontal.below.square.filled.and.square")
                            .font(.system(size: 10.5))
                        Text(L10n.tr("action.compare"))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help(L10n.tr("action.compare.help"))

                IconGhostButton(icon: "doc.on.doc", help: L10n.tr("action.copy_image"), action: onCopy)
            }

            IconGhostButton(icon: "folder", help: L10n.tr("action.reveal_in_finder"), action: onReveal)
        }
    }
}

private struct IconGhostButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovered ? Color.primary : Color.secondary)
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(hovered ? Color.primary.opacity(0.09) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
    }
}

// MARK: - Floating Bottom Liquid Glass Capsule Bar (`.safeAreaBar`)

private struct FloatingWorkspaceCapsuleBar: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        HStack(spacing: 14) {
            if viewModel.isProcessing {
                ProgressView()
                    .controlSize(.small)
                Text(
                    L10n.fmt(
                        "bar.processing",
                        viewModel.completedCount,
                        viewModel.totalCount,
                        PithFormatters.bytes(viewModel.totalSavedBytes)
                    )
                )
                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(viewModel.totalSavedBytes > 0 ? Color(nsColor: .systemGreen) : .secondary)

                Text(
                    L10n.fmt(
                        "bar.summary",
                        viewModel.completedCount,
                        PithFormatters.bytes(viewModel.totalOriginalBytes),
                        PithFormatters.bytes(viewModel.totalOriginalBytes - viewModel.totalSavedBytes),
                        PithFormatters.bytes(viewModel.totalSavedBytes),
                        PithFormatters.percent(viewModel.totalSavedPercent)
                    )
                )
                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
            }

            Spacer()

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 6) {
                    if viewModel.isProcessing {
                        Button(role: .destructive) {
                            viewModel.stopAll()
                        } label: {
                            Label(L10n.tr("action.stop"), systemImage: "stop.fill")
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    } else {
                        if viewModel.canUndo {
                            Button {
                                viewModel.undoLastBatch()
                            } label: {
                                Label(L10n.tr("action.undo"), systemImage: "arrow.uturn.backward")
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                        }

                        Button(L10n.tr("action.recompress_short")) {
                            viewModel.recompressAll()
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)

                        Button(L10n.tr("action.clear")) {
                            viewModel.clearList()
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
    }
}

// MARK: - Compression Config Popover & Content Subheader Bar

private struct CompressionConfigPopover: View {
    @ObservedObject var preferences: PithPreferences
    let onSelectSaveMode: (OutputSaveMode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("popover.quality_mode"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Picker("", selection: $preferences.qualityMode) {
                    ForEach(CompressionQualityMode.allCases) { qm in
                        Text(qm.title).tag(qm)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)

                Text(
                    preferences.qualityMode == .smart
                        ? L10n.tr("popover.quality_smart_desc")
                        : L10n.tr("popover.quality_lossless_desc")
                )
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("popover.preset"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Picker("", selection: $preferences.preset) {
                    ForEach(CompressionPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("popover.default_output"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    "",
                    selection: Binding(
                        get: { preferences.saveMode },
                        set: { onSelectSaveMode($0) }
                    )
                ) {
                    ForEach(OutputSaveMode.allCases) { mode in
                        Text(mode.shortTitle).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            Divider()

            Toggle(L10n.tr("popover.ask_before_compress"), isOn: $preferences.askBeforeCompress)
                .font(.system(size: 12))
        }
        .padding(16)
        .frame(width: 330)
    }
}

private struct CollectionSubheaderBar: View {
    let title: String
    let totalCount: Int
    let filteredCount: Int
    @Binding var query: String
    let placeholder: String
    let focusNonce: Int
    @Binding var layoutMode: ItemLayoutMode

    @FocusState private var isSearchFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))

                Text(
                    query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "\(totalCount)"
                        : "\(filteredCount)/\(totalCount)"
                )
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField(placeholder, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($isSearchFocused)
                    .onExitCommand {
                        query = ""
                        isSearchFocused = false
                    }

                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(width: 192)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSearchFocused ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.07),
                        lineWidth: isSearchFocused ? 1.1 : 0.7
                    )
            )

            Picker(L10n.tr("menu.view"), selection: $layoutMode) {
                ForEach(ItemLayoutMode.allCases) { layout in
                    Image(systemName: layout.iconName)
                        .help(layout.title)
                        .tag(layout)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 64)
            .help(L10n.tr("subheader.toggle_layout.help"))
        }
        .onChange(of: focusNonce) { _, _ in
            isSearchFocused = true
        }
    }
}

private struct AssetTaskGridCard: View {
    let item: ImageTaskItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onInspect: () -> Void
    let onReveal: () -> Void
    let onRestore: () -> Void
    let onRecompress: () -> Void
    let onRemove: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                GridPreviewThumbnailView(url: item.displayURL, revision: item.revision)
                    .draggable(item.displayURL)

                VStack {
                    HStack {
                        Text(item.formatBadge)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Color.black.opacity(0.56)))

                        Spacer()

                        gridStatusBadge
                    }

                    Spacer()

                    if (isHovered || isSelected) && item.state.isFinished {
                        HStack {
                            Spacer()
                            GridOverlayActionCluster(
                                showCompare: true,
                                onInspect: onInspect,
                                onCopy: onCopy,
                                onReveal: onReveal
                            )
                        }
                        .transition(.opacity)
                    }
                }
                .padding(7)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.fileName)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 4) {
                    if item.state == .optimized {
                        Text("\(PithFormatters.bytes(item.originalSize)) → \(PithFormatters.bytes(item.newSize))")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if case .failed(let err) = item.state {
                        Text(err)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .lineLimit(1)
                    } else {
                        Text(PithFormatters.bytes(item.originalSize))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Text(item.saveMode.shortTitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(0.11)
                        : (isHovered ? Color.primary.opacity(0.05) : Color.primary.opacity(0.025))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor.opacity(0.48) : Color.primary.opacity(0.07),
                    lineWidth: isSelected ? 1.2 : 0.8
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(count: 2, perform: onInspect)
        .onTapGesture(count: 1, perform: onSelect)
        .onHover { hovered in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovered
            }
        }
        .contextMenu {
            Button(action: onInspect) {
                Label(L10n.tr("action.compare_quality"), systemImage: "slider.horizontal.below.square.filled.and.square")
            }
            Button(action: onCopy) {
                Label(L10n.tr("action.copy_image"), systemImage: "doc.on.doc")
            }
            Button(action: onReveal) {
                Label(L10n.tr("action.reveal_in_finder"), systemImage: "folder")
            }
            if item.canRestore {
                Button(action: onRestore) {
                    Label(L10n.tr("action.restore_original"), systemImage: "arrow.uturn.backward")
                }
            }
            Button(action: onRecompress) {
                Label(L10n.tr("action.recompress"), systemImage: "arrow.clockwise")
            }
            .disabled(item.state.isRunningOrQueued)
            Divider()
            Button(role: .destructive, action: onRemove) {
                Label(L10n.tr("action.remove"), systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private var gridStatusBadge: some View {
        switch item.state {
        case .queued:
            Text(L10n.tr("status.queued"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.black.opacity(0.58)))

        case .processing(let p):
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                Text("\(Int(p * 100))%")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(Color.black.opacity(0.64)))

        case .optimized:
            Text("-\(PithFormatters.percent(item.savedPercent))")
                .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(Color(red: 0.35, green: 0.96, blue: 0.62))
                .padding(.horizontal, 7.5)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.black.opacity(0.68)))

        case .skipped:
            Text(L10n.tr("status.optimal"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.9))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.black.opacity(0.58)))

        case .restored:
            Text(L10n.tr("status.restored"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.accentColor))

        case .cancelled:
            Text(L10n.tr("status.stopped"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.8))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.black.opacity(0.56)))

        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Color.red)
                .padding(4)
                .background(Circle().fill(Color.black.opacity(0.62)))
        }
    }
}

private struct GridOverlayActionCluster: View {
    let showCompare: Bool
    let onInspect: () -> Void
    let onCopy: () -> Void
    let onReveal: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if showCompare {
                Button(action: onInspect) {
                    Text(L10n.tr("action.compare"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                }
                .buttonStyle(.plain)
                .help(L10n.tr("action.compare_quality"))
            }

            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 23, height: 23)
            }
            .buttonStyle(.plain)
            .help(L10n.tr("action.copy_image"))

            Button(action: onReveal) {
                Image(systemName: "folder")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 23, height: 23)
            }
            .buttonStyle(.plain)
            .help(L10n.tr("action.reveal_in_finder"))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.black.opacity(0.68)))
    }
}

// MARK: - History Detail Canvas

private struct HistoryDetailView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var preferences: PithPreferences

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.history.isEmpty {
                CollectionSubheaderBar(
                    title: L10n.tr("section.history"),
                    totalCount: viewModel.history.count,
                    filteredCount: viewModel.filteredHistory.count,
                    query: $viewModel.historySearchText,
                    placeholder: L10n.tr("history.search_placeholder"),
                    focusNonce: viewModel.searchFocusNonce,
                    layoutMode: $preferences.itemLayoutMode
                )
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 6)
            }

            if viewModel.filteredHistory.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(viewModel.history.isEmpty ? L10n.tr("history.empty") : L10n.tr("history.no_match"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    switch preferences.itemLayoutMode {
                    case .list:
                        LazyVStack(spacing: 8) {
                            ForEach(viewModel.filteredHistory) { record in
                                HistoryGlassRow(
                                    record: record,
                                    isSelected: viewModel.selectedHistoryID == record.id,
                                    onSelect: { viewModel.selectedHistoryID = record.id },
                                    onCopy: { viewModel.copyImageToClipboard(record.outputURL) },
                                    onInspect: { viewModel.inspectHistoryRecord(record) },
                                    onReveal: { viewModel.revealURLInFinder(record.outputURL) },
                                    onRestore: { viewModel.restoreHistoryRecord(record) },
                                    onRemove: { viewModel.removeHistoryRecord(record) }
                                )
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)

                    case .grid:
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 184, maximum: 236), spacing: 14)],
                            spacing: 14
                        ) {
                            ForEach(viewModel.filteredHistory) { record in
                                HistoryGridCard(
                                    record: record,
                                    isSelected: viewModel.selectedHistoryID == record.id,
                                    onSelect: { viewModel.selectedHistoryID = record.id },
                                    onCopy: { viewModel.copyImageToClipboard(record.outputURL) },
                                    onInspect: { viewModel.inspectHistoryRecord(record) },
                                    onReveal: { viewModel.revealURLInFinder(record.outputURL) },
                                    onRestore: { viewModel.restoreHistoryRecord(record) },
                                    onRemove: { viewModel.removeHistoryRecord(record) }
                                )
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                    }
                }
            }
        }
        .safeAreaBar(edge: .bottom) {
            if !viewModel.history.isEmpty {
                HStack(spacing: 10) {
                    Text(L10n.fmt("history.summary", viewModel.history.count, PithFormatters.bytes(viewModel.lifetimeSavedBytes)))
                        .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    Spacer()
                    if viewModel.missingHistoryCount > 0 {
                        Button(L10n.fmt("history.clean_missing", viewModel.missingHistoryCount)) {
                            viewModel.pruneMissingHistoryRecords()
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }
                    Button(L10n.tr("history.clear_all")) {
                        viewModel.clearHistory()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
        }
    }
}

private struct HistoryGlassRow: View {
    let record: HistoryRecord
    let isSelected: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onInspect: () -> Void
    let onReveal: () -> Void
    let onRestore: () -> Void
    let onRemove: () -> Void

    var body: some View {
        let exists = record.outputExists

        HStack(spacing: 12) {
            ThumbnailView(url: record.outputURL, revision: record.isRestored ? 1 : 0)
                .opacity(exists ? 1.0 : 0.42)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(record.fileName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(exists ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(record.format.uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))

                    if !exists {
                        Text(L10n.tr("status.missing_file"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.orange)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.orange.opacity(0.14)))
                    }

                    Text(PithFormatters.timestamp(record.timestamp))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize()
                }

                Text("\(record.saveMode.shortTitle) · \(record.outputDisplayPath)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 10)

            if record.status == "optimized" && !record.isRestored {
                Text("\(PithFormatters.bytes(record.originalSize)) → \(PithFormatters.bytes(record.newSize))")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()

                Text("-\(PithFormatters.percent(record.savedPercent))")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color(nsColor: .systemGreen).opacity(exists ? 1.0 : 0.6))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(nsColor: .systemGreen).opacity(exists ? 0.14 : 0.08)))
            } else if record.isRestored {
                Text(L10n.tr("status.restored"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .fixedSize()
            } else {
                Text(record.status == "skipped" ? L10n.tr("status.optimal") : L10n.tr("status.failed"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(record.status == "skipped" ? Color.secondary : Color.red)
                    .fixedSize()
            }

            HStack(spacing: 3) {
                if record.canRestore {
                    Button(action: onRestore) {
                        Text(L10n.tr("action.restore"))
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help(L10n.tr("action.restore_original"))
                }

                Button(action: onInspect) {
                    Text(L10n.tr("action.compare"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(exists ? Color.primary : Color.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help(exists ? L10n.tr("action.compare.help") : L10n.tr("action.file_missing.help"))

                IconGhostButton(icon: "doc.on.doc", help: L10n.tr("action.copy_image"), action: onCopy)
                IconGhostButton(icon: "folder", help: L10n.tr("action.reveal_in_finder"), action: onReveal)

                if !exists {
                    IconGhostButton(icon: "xmark", help: L10n.tr("action.remove_missing.help"), action: onRemove)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.11) : Color.primary.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.05), lineWidth: 0.8)
        )
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onTapGesture(count: 2, perform: onInspect)
        .onTapGesture(count: 1, perform: onSelect)
        .contextMenu {
            Button(action: onInspect) {
                Label(L10n.tr("action.compare_quality"), systemImage: "slider.horizontal.below.square.filled.and.square")
            }
            Button(action: onCopy) {
                Label(L10n.tr("action.copy_image"), systemImage: "doc.on.doc")
            }
            Button(action: onReveal) {
                Label(L10n.tr("action.reveal_in_finder"), systemImage: "folder")
            }
            if record.canRestore {
                Button(action: onRestore) {
                    Label(L10n.tr("action.restore_original"), systemImage: "arrow.uturn.backward")
                }
            }
            Divider()
            Button(role: .destructive, action: onRemove) {
                Label(L10n.tr("action.remove_from_history"), systemImage: "trash")
            }
        }
    }
}

private struct HistoryGridCard: View {
    let record: HistoryRecord
    let isSelected: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onInspect: () -> Void
    let onReveal: () -> Void
    let onRestore: () -> Void
    let onRemove: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        let exists = record.outputExists

        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                GridPreviewThumbnailView(url: record.outputURL, revision: record.isRestored ? 1 : 0)
                    .opacity(exists ? 1.0 : 0.42)

                VStack {
                    HStack(spacing: 4) {
                        Text(record.format.uppercased())
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Color.black.opacity(0.56)))

                        if !exists {
                            Text(L10n.tr("status.removed_short"))
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Color.orange.opacity(0.92)))
                        }

                        Spacer()

                        if record.status == "optimized" && !record.isRestored {
                            Text("-\(PithFormatters.percent(record.savedPercent))")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(Color(red: 0.35, green: 0.96, blue: 0.62))
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Color.black.opacity(0.68)))
                        } else if record.isRestored {
                            Text(L10n.tr("status.restored"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Color.accentColor))
                        } else {
                            Text(record.status == "skipped" ? L10n.tr("status.optimal") : L10n.tr("status.failed"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Color.black.opacity(0.58)))
                        }
                    }

                    Spacer()

                    if isHovered || isSelected {
                        HStack {
                            Spacer()
                            GridOverlayActionCluster(
                                showCompare: true,
                                onInspect: onInspect,
                                onCopy: onCopy,
                                onReveal: onReveal
                            )
                        }
                        .transition(.opacity)
                    }
                }
                .padding(7)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(record.fileName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(exists ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 4) {
                    Text("\(PithFormatters.bytes(record.originalSize)) → \(PithFormatters.bytes(record.newSize))")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(PithFormatters.timestamp(record.timestamp))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(0.11)
                        : (isHovered ? Color.primary.opacity(0.05) : Color.primary.opacity(0.025))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor.opacity(0.48) : Color.primary.opacity(0.07),
                    lineWidth: isSelected ? 1.2 : 0.8
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(count: 2, perform: onInspect)
        .onTapGesture(count: 1, perform: onSelect)
        .onHover { hovered in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovered
            }
        }
        .contextMenu {
            Button(action: onInspect) {
                Label(L10n.tr("action.compare_quality"), systemImage: "slider.horizontal.below.square.filled.and.square")
            }
            Button(action: onCopy) {
                Label(L10n.tr("action.copy_image"), systemImage: "doc.on.doc")
            }
            Button(action: onReveal) {
                Label(L10n.tr("action.reveal_in_finder"), systemImage: "folder")
            }
            if record.canRestore {
                Button(action: onRestore) {
                    Label(L10n.tr("action.restore_original"), systemImage: "arrow.uturn.backward")
                }
            }
            Divider()
            Button(role: .destructive, action: onRemove) {
                Label(L10n.tr("action.remove_from_history"), systemImage: "trash")
            }
        }
    }
}

// MARK: - Compact Liquid Glass Drop Confirmation Sheet

private struct DropConfirmSheet: View {
    let request: PendingDropRequest
    @ObservedObject var preferences: PithPreferences
    let onChooseOutputFolder: () -> Void
    let onChooseBackupFolder: () -> Void
    let onConfirm: (OutputSaveMode, CompressionQualityMode, CompressionPreset, Bool) -> Void
    let onCancel: () -> Void

    @State private var selectedMode: OutputSaveMode = .copyWithSuffix
    @State private var selectedQualityMode: CompressionQualityMode = .smart
    @State private var selectedPreset: CompressionPreset = .standard
    @State private var dontAskAgain: Bool = false
    @State private var probeProfile: BatchImageProbeProfile?

    private var currentEstimate: BatchCompressionEstimate? {
        probeProfile?.estimate(
            qualityMode: selectedQualityMode,
            preset: selectedPreset,
            stripMetadata: preferences.stripMetadata
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                ThumbnailView(url: request.urls[0], revision: 0)

                VStack(alignment: .leading, spacing: 3) {
                    Text(request.summaryTitle)
                        .font(.system(size: 14.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if let est = currentEstimate {
                        HStack(spacing: 6) {
                            Text(
                                L10n.fmt(
                                    "sheet.estimate_range",
                                    PithFormatters.bytes(est.totalInputBytes),
                                    PithFormatters.bytes(est.estimatedMinBytes),
                                    PithFormatters.bytes(est.estimatedMaxBytes)
                                )
                            )
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                            if est.isNearlyOptimal {
                                Text(L10n.tr("sheet.nearly_optimal"))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                            } else {
                                Text(
                                    L10n.fmt(
                                        "sheet.estimated_savings",
                                        Int(est.minSavedPercent.rounded()),
                                        Int(est.maxSavedPercent.rounded())
                                    )
                                )
                                .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(Color(nsColor: .systemGreen))
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(nsColor: .systemGreen).opacity(0.14)))
                            }
                        }
                    } else if request.totalPreviewBytes > 0 {
                        Text(PithFormatters.bytes(request.totalPreviewBytes))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            HStack(spacing: 10) {
                Picker("", selection: $selectedQualityMode) {
                    ForEach(CompressionQualityMode.allCases) { qm in
                        Text(qm.title).tag(qm)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)

                Picker("", selection: $selectedPreset) {
                    ForEach(CompressionPreset.allCases) { p in
                        Text(p.title).tag(p)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            VStack(spacing: 8) {
                ForEach(OutputSaveMode.allCases) { mode in
                    ConfirmModeCard(
                        mode: mode,
                        isSelected: selectedMode == mode,
                        preferences: preferences,
                        onSelect: {
                            selectedMode = mode
                            if mode == .customFolder && preferences.customOutputDirPath.isEmpty {
                                onChooseOutputFolder()
                            }
                        },
                        onPickOutputFolder: onChooseOutputFolder,
                        onPickBackupFolder: onChooseBackupFolder
                    )
                }
            }

            HStack {
                Toggle(L10n.tr("sheet.remember_choice"), isOn: $dontAskAgain)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                Spacer()

                Button(L10n.tr("action.cancel"), role: .cancel, action: onCancel)
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)

                Button {
                    onConfirm(selectedMode, selectedQualityMode, selectedPreset, dontAskAgain)
                } label: {
                    Text(L10n.tr("sheet.start_compress"))
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 2)
        }
        .padding(20)
        .frame(width: 540)
        .onAppear {
            selectedMode = preferences.saveMode
            selectedQualityMode = preferences.qualityMode
            selectedPreset = preferences.preset
        }
        .task(id: request.id) {
            let urls = request.urls
            let analyzed = await Task.detached(priority: .userInitiated) {
                BatchImageProbeProfile.analyze(urls: urls)
            }.value
            withAnimation(.easeOut(duration: 0.16)) {
                probeProfile = analyzed
            }
        }
    }
}

private struct ConfirmModeCard: View {
    let mode: OutputSaveMode
    let isSelected: Bool
    @ObservedObject var preferences: PithPreferences
    let onSelect: () -> Void
    let onPickOutputFolder: () -> Void
    let onPickBackupFolder: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .font(.system(size: 14, weight: .semibold))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.title)
                            .font(.system(size: 13, weight: .semibold))
                        Text(mode.subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isSelected && mode == .copyWithSuffix {
                HStack(spacing: 6) {
                    Text(L10n.tr("sheet.suffix"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    TextField("_min", text: $preferences.copySuffix)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 84)
                        .font(.system(size: 11.5).monospaced())
                }
                .padding(.leading, 24)
            }

            if isSelected && mode == .customFolder {
                HStack(spacing: 8) {
                    Text(
                        preferences.customOutputDirPath.isEmpty
                            ? L10n.tr("sheet.no_folder_selected")
                            : (preferences.customOutputDirPath as NSString).abbreviatingWithTildeInPath
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(preferences.customOutputDirPath.isEmpty ? Color.orange : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                    Button(L10n.tr("action.choose_ellipsis"), action: onPickOutputFolder)
                        .controlSize(.small)
                }
                .padding(.leading, 24)
            }

            if isSelected && mode == .overwriteOriginal {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(L10n.tr("sheet.backup"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)

                        Picker("", selection: $preferences.backupStrategy) {
                            ForEach(BackupStrategy.allCases) { s in
                                Text(s.title).tag(s)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(minWidth: 248, maxWidth: 340)
                        .onChange(of: preferences.backupStrategy) { _, next in
                            if next == .customDir && !preferences.hasValidCustomBackupFolder {
                                onPickBackupFolder()
                            }
                        }
                    }

                    if preferences.backupStrategy == .customDir {
                        HStack(spacing: 8) {
                            Text(
                                preferences.customBackupDirPath.isEmpty
                                    ? L10n.tr("sheet.no_backup_dir")
                                    : (preferences.customBackupDirPath as NSString).abbreviatingWithTildeInPath
                            )
                            .font(.system(size: 11.5))
                            .foregroundStyle(preferences.hasValidCustomBackupFolder ? Color.primary : Color.orange)
                            .lineLimit(1)
                            .truncationMode(.middle)

                            Button(L10n.tr("action.choose_ellipsis"), action: onPickBackupFolder)
                                .controlSize(.small)
                        }
                    }
                }
                .padding(.leading, 24)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.09) : Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08),
                    lineWidth: isSelected ? 1.2 : 0.8
                )
        )
    }
}

// MARK: - Floating Toast / Error Pill

private struct FloatingAlertPill: View {
    enum AlertStyle {
        case success
        case warning
        case error

        var icon: String {
            switch self {
            case .success: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.circle.fill"
            case .error: return "exclamationmark.triangle.fill"
            }
        }

        var tint: Color {
            switch self {
            case .success: return Color(nsColor: .systemGreen)
            case .warning: return Color.orange
            case .error: return Color.red
            }
        }
    }

    let message: String
    let style: AlertStyle
    let onDismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: style.icon)
                .foregroundStyle(style.tint)
                .font(.system(size: 13, weight: .semibold))

            Text(message)
                .font(.system(size: 12.5, weight: .medium))

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
        .glassEffect(.regular, in: .capsule)
    }
}
