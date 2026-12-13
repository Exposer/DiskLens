import SwiftUI
import AppKit

// 在应用里运行占用大户页推荐的清理命令(brew cleanup、npm cache clean……)。
//
// 安全原则:
//  - 命令只来自 HogCatalog 里写死的 runCommand,不接受任何别处传来的命令字符串;
//  - 运行前必须在界面里确认,确认框里写明完整命令和警告;
//  - 需要交互确认的命令都用了非交互写法(如 docker system prune -f),标准输入接空设备,不会卡在提示上;
//  - 所有命令都不带 sudo,不会提权;运行中可以随时停止。

/// 进程树:「停止」必须连命令派生的子进程一起结束。只给 zsh 发信号的话,brew、docker 这类命令启动的子进程会继续跑
/// (还握着输出管道,界面永远停在“运行中”)。
enum ProcessTree {
    /// 解析 `ps -axo pid=,ppid=` 的输出 → [进程号: 父进程号]
    static func parse(_ text: String) -> [Int32: Int32] {
        var t: [Int32: Int32] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if f.count == 2, let pid = Int32(f[0]), let ppid = Int32(f[1]) { t[pid] = ppid }
        }
        return t
    }

    /// `root` 的所有后代(不含它自己),离 root 近的在前
    static func descendants(of root: Int32, in table: [Int32: Int32]) -> [Int32] {
        var children: [Int32: [Int32]] = [:]
        for (pid, ppid) in table { children[ppid, default: []].append(pid) }
        var out: [Int32] = []
        var queue = [root]
        var seen: Set<Int32> = [root]
        while !queue.isEmpty {
            let p = queue.removeFirst()
            for c in (children[p] ?? []).sorted() where seen.insert(c).inserted {
                out.append(c)
                queue.append(c)
            }
        }
        return out
    }

    /// 读出当前的进程表
    static func currentTable() -> [Int32: Int32] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,ppid="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// 结束 `root` 和它的全部后代。先拍下后代名单再发信号:root 一死,孩子就变成孤儿(父进程变成 1),就找不到了。
    /// 先发 SIGTERM,几秒后还活着的再 SIGKILL
    static func terminate(root: Int32) {
        let pids = [root] + descendants(of: root, in: currentTable())
        for pid in pids { kill(pid, SIGTERM) }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) {
            // kill(pid, 0) 返回 EPERM 也算活着:属于别的用户的进程收不到信号,不能反复补 SIGKILL
            for pid in pids where kill(pid, 0) == 0 || errno == EPERM { kill(pid, SIGKILL) }
        }
    }
}

/// 管道一次读到的字节可能把一个多字节字符(比如中文)从中间切开;直接按块解码会得到 �。
/// 这里把末尾不完整的那几个字节留到下一块再解码。
final class Utf8Chunker: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [UInt8] = []

    /// 喂入新读到的字节,返回现在可以安全解码的文字
    func feed(_ data: Data) -> String {
        lock.lock(); defer { lock.unlock() }
        pending.append(contentsOf: data)
        let cut = Self.completeLength(of: pending)
        let text = String(decoding: pending[..<cut], as: UTF8.self)
        pending.removeFirst(cut)
        return text
    }

    /// 输出结束:剩下的字节(如果有)按原样解码
    func flush() -> String {
        lock.lock(); defer { lock.unlock() }
        let text = String(decoding: pending, as: UTF8.self)
        pending = []
        return text
    }

    /// 末尾如果是被截断的多字节字符,返回它之前的长度;否则返回全长
    static func completeLength(of bytes: [UInt8]) -> Int {
        let n = bytes.count
        var back = 1
        while back <= 3, back <= n {
            let b = bytes[n - back]
            if b & 0xC0 == 0x80 { back += 1; continue }       // 续字节:再往前找起始字节
            if b < 0xC0 { return n }                          // ASCII:没有被截断的字符
            let need = b >= 0xF0 ? 4 : (b >= 0xE0 ? 3 : 2)
            return need > back ? n - back : n
        }
        return n
    }
}

/// 在 GUI 应用里,PATH 只有 /usr/bin:/bin 这几个,找不到 Homebrew、Cargo 等装的工具,这里补上常见位置
enum ShellRunner {
    static var extraPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/local/sbin",
                home + "/.cargo/bin", home + "/go/bin", home + "/.local/bin", home + "/.bun/bin",
                "/Applications/Docker.app/Contents/Resources/bin", home + "/.docker/bin"].joined(separator: ":")
    }

    /// 持有正在运行的进程,以便从别的线程取消。取消发生在进程启动之前也算数
    final class Handle: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private(set) var cancelled = false

        func attach(_ p: Process) {
            lock.lock(); defer { lock.unlock() }
            process = p
            if cancelled, p.isRunning { ProcessTree.terminate(root: p.processIdentifier) }
        }

        func cancel() {
            lock.lock(); defer { lock.unlock() }
            cancelled = true
            if let p = process, p.isRunning { ProcessTree.terminate(root: p.processIdentifier) }
        }
    }

    /// 阻塞地运行一条命令(用登录 shell,这样能读到用户的 PATH),把合并后的输出一段一段交给 `onOutput`(在后台线程调用)。
    /// 返回退出码;启动失败返回 -1;被取消返回 -2
    static func run(_ command: String, handle: Handle, onOutput: @escaping @Sendable (String) -> Void) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-l", "-c", command]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = extraPath + ":" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        env["NO_COLOR"] = "1"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice      // 命令想提问时直接读到 EOF,不会一直等
        let chunker = Utf8Chunker()
        // 处理器在后台队列读管道。进程结束后如果先摘掉它再 readDataToEndOfFile,
        // 已经派发出去的那一次回调会把最后一块读走,这边就读到空,结尾的输出会丢。
        // 用门闩保证:要么回调把字节读走,要么由下面的收尾来读,不会两边同时读。
        let inflight = DispatchGroup()
        let gate = NSLock()
        var acceptReads = true
        pipe.fileHandleForReading.readabilityHandler = { h in
            gate.lock()
            if !acceptReads {
                gate.unlock()
                return
            }
            inflight.enter()
            gate.unlock()
            defer { inflight.leave() }
            let d = h.availableData
            if d.isEmpty {
                // 读到 EOF:不摘掉处理器的话,它会在进程退出前一直空转地被反复调用
                h.readabilityHandler = nil
                return
            }
            let text = chunker.feed(d)
            if !text.isEmpty { onOutput(text) }
        }
        do { try p.run() } catch {
            gate.lock(); acceptReads = false; gate.unlock()
            pipe.fileHandleForReading.readabilityHandler = nil
            inflight.wait()
            onOutput("\(error.localizedDescription)\n")
            return -1
        }
        handle.attach(p)
        p.waitUntilExit()
        gate.lock(); acceptReads = false; gate.unlock()
        pipe.fileHandleForReading.readabilityHandler = nil
        inflight.wait()
        if handle.cancelled {
            // 已取消:不再等管道读完(万一还有进程握着它,会一直卡住),直接关掉
            try? pipe.fileHandleForReading.close()
            return -2
        }
        let rest = chunker.feed(pipe.fileHandleForReading.readDataToEndOfFile()) + chunker.flush()
        if !rest.isEmpty { onOutput(rest) }
        return p.terminationStatus
    }
}

/// 让后台线程里的回调能弱引用地回到 HogCommandRun(窗口关掉后它就可以释放)
final class WeakRun: @unchecked Sendable {
    weak var value: HogCommandRun?
    init(_ v: HogCommandRun) { value = v }
}

/// 一次清理命令的运行:输出、状态、清理前的大小
@MainActor
final class HogCommandRun: ObservableObject, Identifiable {
    let item: HogItem
    let command: String
    let sizeBefore: Int64
    @Published var output = ""
    @Published var status: Int32?        // nil = 还在运行
    private let handle = ShellRunner.Handle()
    /// 输出只留最后这么多字符,免得某些命令刷屏占内存
    static let maxOutput = 200_000

    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
    var running: Bool { status == nil }

    init(item: HogItem, command: String) {
        self.item = item
        self.command = command
        self.sizeBefore = item.size
    }

    func start(onFinish: @escaping @MainActor () -> Void) {
        let handle = self.handle
        let command = self.command
        let me = WeakRun(self)
        Task.detached(priority: .utility) {
            let code = await runBlocking(qos: .utility) {
                ShellRunner.run(command, handle: handle) { chunk in
                    Task { @MainActor in me.value?.append(chunk) }
                }
            }
            await me.value?.finish(code, onFinish)
        }
    }

    func cancel() { handle.cancel() }

    private func append(_ s: String) {
        output += s
        // String.count 要遍历整个字符串,每来一块输出都算一遍太慢;utf8.count 是 O(1)。
        // 超过上限的 2 倍(字节)才裁剪,所以裁剪是偶尔一次,不是每块一次
        if output.utf8.count > Self.maxOutput * 2 { output = String(output.suffix(Self.maxOutput)) }
    }

    private func finish(_ code: Int32, _ onFinish: @MainActor () -> Void) {
        status = code
        onFinish()
    }
}

extension ViewModel {
    /// 运行一个占用大户的清理命令(调用前界面已经让用户确认过)。同时只能有一个在运行
    func runHogCommand(_ item: HogItem) {
        guard hogRun?.running != true, let cmd = item.def.runCommand else { return }
        let run = HogCommandRun(item: item, command: cmd)
        hogRun = run
        run.start { [weak self] in
            // 清理完了:重新统计这一项(和包含它的位置),让列表显示新的大小
            self?.refreshHogs(affecting: [item.url])
        }
    }
}

// MARK: - 运行窗口

struct HogCommandSheet: View {
    @ObservedObject var vm: ViewModel
    @ObservedObject var run: HogCommandRun

    /// 重新统计后这一项现在的大小;已经清空(列表里没有了)就是 0
    private var sizeNow: Int64? {
        guard !run.running, !vm.hogsLoading else { return nil }
        return vm.hogs.first(where: { $0.id == run.item.id })?.size ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(run.item.title).font(.headline)
            Text(run.command)
                .font(.caption.monospaced())
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(.quaternary))
                .textSelection(.enabled)

            ScrollViewReader { proxy in
                ScrollView {
                    Text(run.output.isEmpty
                         ? (run.running ? tr("正在运行…", "Running…") : tr("(没有输出)", "(no output)"))
                         : run.output)
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .id("end")
                }
                .frame(height: 220)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                .onChange(of: run.output) { _ in proxy.scrollTo("end", anchor: .bottom) }
            }

            HStack(spacing: 8) {
                if run.running {
                    ProgressView().controlSize(.small)
                    Text(tr("运行中,可以随时停止", "Running — you can stop it any time"))
                        .foregroundStyle(.secondary)
                } else if run.status == -2 {
                    Image(systemName: "stop.circle").foregroundStyle(appWarn)
                    Text(tr("已停止", "Stopped"))
                } else if run.status == 0 {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(result)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(appWarn)
                    Text(failure)
                }
                Spacer()
                if run.running {
                    Button(tr("停止", "Stop")) { run.cancel() }
                } else {
                    Button(tr("完成", "Done")) { vm.hogRun = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .font(.callout)
        }
        .padding(16)
        .frame(width: 520)
        .interactiveDismissDisabled(run.running)
    }

    private var result: String {
        guard let now = sizeNow else { return tr("完成,正在重新统计大小…", "Done — measuring the new size…") }
        let freed = run.sizeBefore - now
        return freed > 0
            ? tr("完成:\(formatSize(run.sizeBefore)) → \(formatSize(now)),释放了约 \(formatSize(freed))",
                 "Done: \(formatSize(run.sizeBefore)) → \(formatSize(now)), freed about \(formatSize(freed))")
            : tr("完成,大小没有明显变化(\(formatSize(now)))。",
                 "Done — the size didn't change much (\(formatSize(now))).")
    }

    private var failure: String {
        let code = run.status ?? 0
        if code == 127 {
            return tr("找不到这个命令:这个工具可能没安装,或不在 DiskLens 能找到的位置。",
                      "Command not found: the tool may not be installed or isn't somewhere DiskLens can find it.")
        }
        return tr("命令失败(退出码 \(code)),请看上面的输出。", "The command failed (exit code \(code)); see the output above.")
    }
}
