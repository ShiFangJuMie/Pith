import AppKit
import SwiftUI

final class PithAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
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
        Window("Pith", id: "main") {
            MainWindowRootView(viewModel: viewModel, preferences: preferences)
        }
        .defaultSize(width: 1020, height: 640)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开图片或文件夹…") {
                    viewModel.presentOpenPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }

            CommandGroup(replacing: .pasteboard) {
                Button("复制压缩结果图片") {
                    viewModel.copySelectedToClipboard()
                }
                .keyboardShortcut("c", modifiers: [.command])
                .disabled(!viewModel.hasComparableSelection)

                Button("粘贴剪贴板图片压缩") {
                    viewModel.pasteFromClipboard()
                }
                .keyboardShortcut("v", modifiers: [.command])
            }

            CommandGroup(replacing: .undoRedo) {
                Button("撤销上次覆盖压缩") {
                    viewModel.undoLastBatch()
                }
                .keyboardShortcut("z", modifiers: [.command])
                .disabled(!viewModel.canUndo)
            }

            CommandMenu("视图") {
                Button("列表视图") {
                    preferences.itemLayoutMode = .list
                }

                Button("缩略图视图") {
                    preferences.itemLayoutMode = .grid
                }

                Divider()

                Button("搜索当前列表…") {
                    viewModel.toggleSearchBar()
                }
                .keyboardShortcut("f", modifiers: [.command])

                Button(viewModel.activeComparison != nil ? "关闭画质对比" : "打开压缩前后画质对比") {
                    viewModel.toggleComparisonForSelected()
                }
                .keyboardShortcut("i", modifiers: [.command])
                .disabled(!viewModel.hasComparableSelection)

                Divider()

                Button("工作台") {
                    viewModel.selectedSection = .workspace
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button("历史记录") {
                    viewModel.selectedSection = .history
                }
                .keyboardShortcut("2", modifiers: [.command])
            }

            CommandMenu("任务") {
                Button("重新压缩全部…") {
                    viewModel.recompressAll()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(viewModel.items.isEmpty || viewModel.isProcessing)

                Button("停止当前任务") {
                    viewModel.stopAll()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!viewModel.isProcessing)

                Divider()

                Button("清空工作台") {
                    viewModel.clearList()
                }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(viewModel.items.isEmpty)
            }
        }

        Settings {
            SettingsView(preferences: preferences)
        }
    }
}
