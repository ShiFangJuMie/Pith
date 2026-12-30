import AppKit
import SwiftUI

final class PithAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppLanguage.syncAppleLanguagesOverride(PithPreferences.shared.appLanguage)
        NSApp.setActivationPolicy(.regular)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        NotificationCenter.default.post(name: .pithBringMainWindowToFront, object: nil)
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
        }
        Task { @MainActor in
            AppViewModel.shared.handleIncomingURLs(urls)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NotificationCenter.default.post(name: .pithBringMainWindowToFront, object: nil)
            for window in sender.windows {
                window.makeKeyAndOrderFront(self)
            }
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppViewModel.shared.shutdownWorker()
        }
    }
}

private struct MainWindowRootView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var preferences: PithPreferences
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ContentView(viewModel: viewModel, preferences: preferences)
            .id(preferences.resolvedLanguageCode)
            .environment(\.locale, preferences.resolvedLocale)
            .onReceive(NotificationCenter.default.publisher(for: .pithBringMainWindowToFront)) { _ in
                openWindow(id: "main")
            }
    }
}

@main
struct PithApp: App {
    @NSApplicationDelegateAdaptor(PithAppDelegate.self) private var appDelegate
    @StateObject private var viewModel = AppViewModel.shared
    @StateObject private var preferences = PithPreferences.shared

    var body: some Scene {
        let _ = preferences.resolvedLanguageCode

        Window("Pith", id: "main") {
            MainWindowRootView(viewModel: viewModel, preferences: preferences)
        }
        .defaultSize(width: 1020, height: 640)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L10n.tr("menu.open")) {
                    viewModel.presentOpenPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }

            CommandGroup(replacing: .pasteboard) {
                Button(L10n.tr("menu.copy_result")) {
                    viewModel.copySelectedToClipboard()
                }
                .keyboardShortcut("c", modifiers: [.command])
                .disabled(!viewModel.hasComparableSelection)

                Button(L10n.tr("menu.paste_compress")) {
                    viewModel.pasteFromClipboard()
                }
                .keyboardShortcut("v", modifiers: [.command])
            }

            CommandGroup(replacing: .undoRedo) {
                Button(L10n.tr("menu.undo_overwrite")) {
                    viewModel.undoLastBatch()
                }
                .keyboardShortcut("z", modifiers: [.command])
                .disabled(!viewModel.canUndo)
            }

            CommandMenu(L10n.tr("menu.view")) {
                Button(ItemLayoutMode.list.title) {
                    preferences.itemLayoutMode = .list
                }

                Button(ItemLayoutMode.grid.title) {
                    preferences.itemLayoutMode = .grid
                }

                Divider()

                Button(L10n.tr("menu.search")) {
                    viewModel.toggleSearchBar()
                }
                .keyboardShortcut("f", modifiers: [.command])

                Button(viewModel.activeComparison != nil ? L10n.tr("menu.close_compare") : L10n.tr("menu.open_compare")) {
                    viewModel.toggleComparisonForSelected()
                }
                .keyboardShortcut("i", modifiers: [.command])
                .disabled(!viewModel.hasComparableSelection)

                Divider()

                Button(WorkspaceSection.workspace.title) {
                    viewModel.selectedSection = .workspace
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button(WorkspaceSection.history.title) {
                    viewModel.selectedSection = .history
                }
                .keyboardShortcut("2", modifiers: [.command])
            }

            CommandMenu(L10n.tr("menu.tasks")) {
                Button(L10n.tr("menu.recompress_all")) {
                    viewModel.recompressAll()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(viewModel.items.isEmpty || viewModel.isProcessing)

                Button(L10n.tr("menu.stop_current")) {
                    viewModel.stopAll()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!viewModel.isProcessing)

                Divider()

                Button(L10n.tr("menu.clear_workspace")) {
                    viewModel.clearList()
                }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(viewModel.items.isEmpty)
            }
        }

        Settings {
            SettingsView(preferences: preferences)
                .environment(\.locale, preferences.resolvedLocale)
        }
    }
}
