import SwiftUI
import AppKit

// 和 Finder / 系统的集成:把文件夹拖到 Dock 图标上、「打开方式」、Finder 右键的「服务」都能直接扫描它;
// 另外补全菜单栏里的快捷键。

enum FolderOpening {
    /// 从一组 URL 里取第一个文件夹(应用包也是文件夹,可以扫描);都不是文件夹就是 nil
    static func firstFolder(in urls: [URL]) -> URL? {
        for u in urls where u.isFileURL {
            let r = u.resolvingSymlinksInPath()
            if (try? r.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return r }
        }
        return nil
    }
}

extension ViewModel {
    /// 弹出「选择文件夹」面板并扫描所选文件夹(工具栏按钮和 ⌘O 共用)
    func chooseFolderAndScan() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = tr("扫描", "Scan")
        if p.runModal() == .OK, let u = p.url { scan(u) }
    }

    /// ⌘F:切到「大文件」页并把光标放进搜索框
    func focusSearch() {
        viewMode = .big
        // 切页后搜索框才出现,稍等一下再要焦点
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.searchFocusTick += 1
        }
    }
}

// MARK: - 菜单栏命令和快捷键

struct AppCommands: Commands {
    /// 命令在窗口之外(菜单栏)触发,ViewModel 由 RootView 登记在 AppDelegate 上
    private func act(_ f: @escaping @MainActor (ViewModel) -> Void) {
        Task { @MainActor in
            if let vm = AppDelegate.shared?.viewModel { f(vm) }
        }
    }

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button(tr("选择文件夹…", "Choose Folder…")) { act { $0.chooseFolderAndScan() } }
                .keyboardShortcut("o")
            Button(tr("扫描整个磁盘", "Scan Whole Disk")) { act { $0.scan(URL(fileURLWithPath: "/")) } }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button(tr("扫描个人文件夹", "Scan Home Folder")) {
                act { $0.scan(FileManager.default.homeDirectoryForCurrentUser) }
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])
            Divider()
            Button(tr("重新扫描", "Rescan")) { act { if !$0.scanning { $0.scan($0.target) } } }
                .keyboardShortcut("r")
            Button(tr("停止扫描", "Stop Scan")) { act { $0.stopScan() } }
                .keyboardShortcut(".")
        }
        CommandMenu(tr("跳转", "Go")) {
            Button(tr("上一级", "Up One Level")) { act { $0.goUp() } }
                .keyboardShortcut(.upArrow)
            Divider()
            ForEach(Array(ViewMode.allCases.enumerated()), id: \.offset) { i, mode in
                Button(mode.title) { act { $0.viewMode = mode } }
                    .keyboardShortcut(KeyEquivalent(Character(String(i + 1))))
            }
            Divider()
            Button(tr("搜索文件", "Search Files")) { act { $0.focusSearch() } }
                .keyboardShortcut("f")
            Button(tr("对比扫描", "Compare Scans")) { act { if $0.root != nil { $0.showDiff = true } } }
                .keyboardShortcut("c", modifiers: [.command, .option])
        }
    }
}
