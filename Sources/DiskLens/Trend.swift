import SwiftUI
import Charts

// 磁盘用量趋势:容量监控每隔几小时记一个点,存成 JSON,弹窗里画成折线图。
// 另外:定时扫描的计划(每天 / 每周),见 Schedule.swift。

struct UsageSample: Codable, Equatable, Sendable {
    var t: Double          // 自 1970 年起的秒数
    var total: Int64
    var used: Int64        // 实际占用(不含可清除)
    var purgeable: Int64
    var free: Int64
    var available: Int64 { free + purgeable }

    init(date: Date, usage u: VolumeUsage) {
        t = date.timeIntervalSince1970
        total = u.total; used = u.used; purgeable = u.purgeable; free = u.free
    }
    init(t: Double, total: Int64, used: Int64, purgeable: Int64, free: Int64) {
        self.t = t; self.total = total; self.used = used; self.purgeable = purgeable; self.free = free
    }
    var date: Date { Date(timeIntervalSince1970: t) }
}

enum TrendRange: CaseIterable, Hashable {
    case week, month, quarter, year, all

    var title: String {
        switch self {
        case .week: return tr("7 天", "7 days")
        case .month: return tr("30 天", "30 days")
        case .quarter: return tr("90 天", "90 days")
        case .year: return tr("1 年", "1 year")
        case .all: return tr("全部", "All")
        }
    }
    var days: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        case .year: return 365
        case .all: return nil
        }
    }
}

enum UsageHistory {
    /// 两次记录之间至少隔这么久(一天 8 个点,2 年也只有几千个点)
    static let minInterval: TimeInterval = 3 * 3600
    static let maxSamples = 8 * 365 * 2

    /// 要不要现在记一个点。系统时间被往回拨过时(now < last)也记,免得一直不记
    static func shouldRecord(last: Double?, now: Double) -> Bool {
        guard let last else { return true }
        return now < last || now - last >= minInterval
    }

    /// 追加一个点,超过上限时丢掉最早的
    static func appending(_ s: UsageSample, to samples: [UsageSample], limit: Int = maxSamples) -> [UsageSample] {
        var out = samples
        out.append(s)
        if out.count > limit { out.removeFirst(out.count - limit) }
        return out
    }

    /// 取最近 `range` 内的点,并按时间升序。
    /// 系统时间被回拨后,新点会插在数组末尾但时间更早;不排序的话折线和「这段变化了多少」会把首尾接反。
    static func window(_ samples: [UsageSample], range: TrendRange, now: Date = Date()) -> [UsageSample] {
        let filtered: [UsageSample]
        if let d = range.days {
            let cutoff = now.timeIntervalSince1970 - Double(d) * 86400
            filtered = samples.filter { $0.t >= cutoff }
        } else {
            filtered = samples
        }
        return filtered.sorted { $0.t < $1.t }
    }

    /// 这一段的变化:已用空间和可用空间各多了 / 少了多少(需要至少两个点)
    static func change(_ samples: [UsageSample]) -> (used: Int64, available: Int64, span: TimeInterval)? {
        guard let a = samples.first, let b = samples.last, samples.count >= 2, b.t > a.t else { return nil }
        return (b.used - a.used, b.available - a.available, b.t - a.t)
    }

    // MARK: 存盘

    private static let lock = NSLock()
    static var fileURL: URL { ScanStore.directory.appendingPathComponent("usage-history.json") }

    static func load() -> [UsageSample] {
        lock.lock(); defer { lock.unlock() }
        return loadUnlocked()
    }

    private static func loadUnlocked() -> [UsageSample] {
        guard let data = try? Data(contentsOf: fileURL),
              let arr = try? JSONDecoder().decode([UsageSample].self, from: data) else { return [] }
        return arr.sorted { $0.t < $1.t }
    }

    /// 读出、追加、写回(整个过程加锁;文件很小)。写盘失败返回 false,调用方可以重试。
    @discardableResult
    static func record(_ s: UsageSample) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let next = appending(s, to: loadUnlocked())
        guard let data = try? JSONEncoder().encode(next) else { return false }
        do {
            try FileManager.default.createDirectory(at: ScanStore.directory, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - 趋势弹窗

struct TrendView: View {
    @State private var range: TrendRange = .month
    @State private var all: [UsageSample] = []
    @State private var loaded = false

    private var usedColor: Color { tc(0.58, 0.6, 0.85) }
    private var availColor: Color { tc(0.38, 0.6, 0.72) }

    var body: some View {
        let pts = UsageHistory.window(all, range: range)
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("磁盘用量趋势", "Disk Usage Trend")).font(.headline)
            Picker("", selection: $range) {
                ForEach(TrendRange.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if !loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            } else if pts.count < 2 {
                Text(tr("数据还在积累中:DiskLens 运行时每隔几小时记录一次磁盘用量,稍后再来看。",
                        "Still collecting data: DiskLens records disk usage every few hours while it runs. Check back later."))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            } else {
                chart(pts)
                summary(pts)
            }
        }
        .padding(14)
        .frame(width: 460)
        .task {
            let data = await runBlocking(qos: .utility) { UsageHistory.load() }
            all = data
            loaded = true
        }
    }

    private func chart(_ pts: [UsageSample]) -> some View {
        let usedName = tr("已用", "Used")
        let availName = tr("可用", "Available")
        return Chart {
            ForEach(pts, id: \.t) { p in
                LineMark(x: .value("t", p.date), y: .value("GB", Double(p.used) / 1e9),
                         series: .value("s", usedName))
                    .foregroundStyle(by: .value("s", usedName))
                LineMark(x: .value("t", p.date), y: .value("GB", Double(p.available) / 1e9),
                         series: .value("s", availName))
                    .foregroundStyle(by: .value("s", availName))
            }
        }
        .chartForegroundStyleScale([usedName: usedColor, availName: availColor])
        .chartYAxisLabel("GB")
        .chartLegend(position: .bottom)
        .frame(height: 200)
    }

    private func signed(_ bytes: Int64) -> String {
        (bytes >= 0 ? "+" : "−") + formatSize(abs(bytes))
    }

    private func summary(_ pts: [UsageSample]) -> some View {
        Group {
            if let c = UsageHistory.change(pts) {
                let days = max(1, Int((c.span / 86400).rounded()))
                Text(tr("这 \(days) 天:已用 \(signed(c.used)),可用 \(signed(c.available))。想知道是哪些文件夹变大了,用「对比扫描」。",
                        "Over these \(days) days: used \(signed(c.used)), available \(signed(c.available)). To see which folders grew, use Compare."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
