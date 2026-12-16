import Combine
import Foundation

/// 番茄收集：每完整休息一次收集一个番茄，按天记录在本机
@MainActor
final class TomatoStats: ObservableObject {
    /// 今天收集的番茄数
    @Published private(set) var today = 0
    /// 连续有休息记录的天数；今天还没休息时从昨天算起，避免零点一过就清零
    @Published private(set) var streak = 0
    /// 最近 7 天（含今天，按时间先后）每天收集的番茄
    @Published private(set) var lastSevenDays: [Day] = []
    /// 累计收集的番茄（单独保存，不受每日记录只保留一年的影响）
    @Published private(set) var total = 0
    /// 已解锁的成就
    @Published private(set) var unlocked: Set<Achievement> = []
    /// 最近一次休息新解锁的成就（用于庆祝画面）；下次休息时清空
    @Published private(set) var justUnlocked: [Achievement] = []

    struct Day: Equatable, Identifiable {
        let date: Date
        let count: Int
        /// 公历 weekday：1 是周日，7 是周六
        let weekday: Int
        let isToday: Bool
        var id: Date { date }
    }

    private static let storageKey = "tomatoCounts"
    private static let legacyBackupKey = "tomatoCounts.beforeGregorian.v1"
    private static let streakPrefixKey = "tomatoStreakBeforeHistory.v1"
    private static let totalKey = "tomatoTotal"
    private static let achievementsKey = "achievements"
    private static let keepDays = 400

    private let defaults: UserDefaults
    private let now: () -> Date
    private let localCalendar: Calendar
    /// 用户切换历法时日期键不变，跨时区时仍以所在地的零点为准。
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = localCalendar.timeZone
        return result
    }
    /// "yyyy-MM-dd" → 当天收集数
    private var counts: [String: Int] = [:]
    private var legacyCounts: [String: Int]?
    /// 最多一项，保存明细截断前最后一天及截至当天的连续天数。
    private var streakPrefix: [String: Int] = [:]

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init, calendar: Calendar = .autoupdatingCurrent) {
        self.defaults = defaults
        self.now = now
        self.localCalendar = calendar
        reloadFromDefaults()
    }

    /// 语言重开交接后重新读取旧实例的最终记账，避免启动等待期间完成的番茄被旧缓存覆盖。
    func reloadFromDefaults() {
        counts = defaults.dictionary(forKey: Self.storageKey) as? [String: Int] ?? [:]
        streakPrefix = defaults.dictionary(forKey: Self.streakPrefixKey) as? [String: Int] ?? [:]
        total = defaults.object(forKey: Self.totalKey) as? Int ?? counts.values.reduce(0, +)
        // 不在初始化时写入偏好，语言重启交接期间旧进程仍可能更新统计。
        legacyCounts = defaults.object(forKey: Self.legacyBackupKey) == nil ? counts : nil
        if let legacyCounts, !legacyCounts.isEmpty { migrateLegacyDates(legacyCounts) }
        unlocked = Set((defaults.stringArray(forKey: Self.achievementsKey) ?? []).compactMap(Achievement.init(rawValue:)))
        justUnlocked = []
        refresh()
    }

    func recordBreak() {
        let date = now()
        let calendar = calendar
        if let legacyCounts {
            // 首次按公历写入前原样备份。空字典也可标记新安装已使用公历，防止重复迁移。
            defaults.set(legacyCounts, forKey: Self.legacyBackupKey)
            self.legacyCounts = nil
        }
        counts[key(for: date, calendar: calendar), default: 0] += 1
        total += 1
        prune(on: date, calendar: calendar)
        defaults.set(counts, forKey: Self.storageKey)
        defaults.set(total, forKey: Self.totalKey)
        refresh(on: date, calendar: calendar)

        let newlyMet = Achievement.allCases.filter {
            !unlocked.contains($0) && $0.isMet(today: today, streak: streak, total: total)
        }
        justUnlocked = newlyMet
        if !newlyMet.isEmpty {
            unlocked.formUnion(newlyMet)
            defaults.set(unlocked.map(\.rawValue).sorted(), forKey: Self.achievementsKey)
        }
    }

    /// 重新计算今日数量和连续天数（跨过零点后打开菜单时调用）
    func refresh() {
        refresh(on: now(), calendar: calendar)
    }

    private func refresh(on todayDate: Date, calendar: Calendar) {
        today = counts[key(for: todayDate, calendar: calendar)] ?? 0
        let lastDay = today > 0 ? todayDate : calendar.date(byAdding: .day, value: -1, to: todayDate)!
        streak = consecutiveDays(ending: lastDay, calendar: calendar)

        lastSevenDays = (0..<7).reversed().map { offset in
            let date = calendar.date(byAdding: .day, value: -offset, to: todayDate)!
            return Day(
                date: calendar.startOfDay(for: date),
                count: counts[key(for: date, calendar: calendar)] ?? 0,
                weekday: calendar.component(.weekday, from: date),
                isToday: offset == 0
            )
        }
    }

    private func key(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// 旧版未记录历法，升级前用户可能已经切回公历。只检查实际存在的非公历候选键，
    /// 保留期内的公历键始终原样保留，同日其他历法记录只累加一次。
    private func migrateLegacyDates(_ stored: [String: Int]) {
        let calendar = calendar
        let date = now()
        // 昨天为止的 401 天旧数据也要纳入，供今天完成休息时衔接连续天数。
        guard let oldest = calendar.date(byAdding: .day, value: -(Self.keepDays + 1), to: date) else { return }
        let dates = key(for: oldest, calendar: calendar)...key(for: date, calendar: calendar)
        let candidates = stored.filter { !dates.contains($0.key) }
        guard !candidates.isEmpty else { return }
        var identifiers: Set<Calendar.Identifier> = [.buddhist, .republicOfChina]
        if localCalendar.identifier != .gregorian && localCalendar.identifier != .iso8601 {
            identifiers.insert(localCalendar.identifier)
        }
        let sources = identifiers.map { id in
            var source = Calendar(identifier: id)
            source.timeZone = calendar.timeZone
            return source
        }
        for (oldKey, count) in candidates {
            let parts = oldKey.split(separator: "-")
            guard oldKey.utf8.count == 10, parts.count == 3,
                  let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { continue }
            var matches = Set<String>()
            for source in sources {
                var parts = DateComponents(era: source.component(.era, from: date), year: year, month: month, day: day, hour: 12)
                // 旧键没有闰月标记，若两个日期都能对应则不猜测归属。
                for leap in source.identifier == .chinese ? [false, true] : [false] {
                    parts.isLeapMonth = leap
                    guard let day = source.date(from: parts), key(for: day, calendar: source) == oldKey else { continue }
                    let target = key(for: day, calendar: calendar)
                    if dates.contains(target) { matches.insert(target) }
                }
            }
            guard matches.count == 1, let target = matches.first else { continue }
            counts.removeValue(forKey: oldKey)
            counts[target, default: 0] += count
        }
    }

    private func consecutiveDays(ending date: Date, calendar: Calendar) -> Int {
        var day = date
        var days = 0
        while true {
            let dayKey = key(for: day, calendar: calendar)
            // 只有向前逐日数到截断处才能接上旧段，中间断了一天则自然归零。
            if let prefix = streakPrefix[dayKey] { return days + prefix }
            guard (counts[dayKey] ?? 0) > 0,
                  let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return days }
            days += 1
            day = previous
        }
    }

    private func prune(on date: Date, calendar: Calendar) {
        guard let cutoff = calendar.date(byAdding: .day, value: -Self.keepDays, to: date),
              let previous = calendar.date(byAdding: .day, value: -1, to: cutoff) else { return }
        let cutoffKey = key(for: cutoff, calendar: calendar)
        let retained = counts.filter { $0.key >= cutoffKey }
        guard retained.count != counts.count else { return }
        let days = consecutiveDays(ending: previous, calendar: calendar)
        streakPrefix = days > 0 ? [key(for: previous, calendar: calendar): days] : [:]
        defaults.set(streakPrefix, forKey: Self.streakPrefixKey)
        counts = retained
    }
}
