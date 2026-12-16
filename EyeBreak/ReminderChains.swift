import AppKit
import Combine

struct ReminderChainStep: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    /// 距上一步的实际分钟数；所有步骤最终锚定在本轮主提醒的计划时间。
    var intervalMinutes = 5
}

struct ReminderChain: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var hour = 8
    var minute = 0
    var isEnabled = true
    var steps: [ReminderChainStep] = []

    var totalIntervalMinutes: Int {
        steps.reduce(0) { total, step in
            let result = total.addingReportingOverflow(step.intervalMinutes)
            return result.overflow ? Int.max : result.partialValue
        }
    }

    fileprivate var basicValidationMessage: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(localized: "请输入主提醒内容。")
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else {
            return String(localized: "请选择有效的主提醒时间。")
        }
        guard Set(steps.map(\.id)).count == steps.count else {
            return String(localized: "提醒步骤重复，请重新添加。")
        }
        var total = 0
        for step in steps {
            if step.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return String(localized: "请输入每一步的提醒内容。")
            }
            guard step.intervalMinutes > 0, step.intervalMinutes < 1440 else {
                return String(localized: "每一步的间隔须为 1–1439 分钟。")
            }
            let addition = total.addingReportingOverflow(step.intervalMinutes)
            guard !addition.overflow, addition.partialValue < 1440 else {
                return String(localized: "累计间隔必须小于下一次主提醒的间隔。")
            }
            total = addition.partialValue
        }
        return nil
    }

    func nextMainDate(after date: Date, calendar: Calendar = .current) -> Date? {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        var day = calendar.startOfDay(for: date)
        // 从本地日开头找第一次匹配，避免在夏令时回拨的重复小时中间启用时
        // nextDate(after: 当前时刻) 意外返回当天第二个同名时刻。
        for _ in 0..<3 {
            guard let candidate = calendar.nextDate(
                after: day.addingTimeInterval(-1),
                matching: DateComponents(hour: hour, minute: minute, second: 0),
                matchingPolicy: .nextTime, repeatedTimePolicy: .first
            ) else { return nil }
            if candidate > date { return candidate }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day), nextDay > day else { return nil }
            day = nextDay
        }
        return nil
    }

    func validationMessage(calendar: Calendar = .current, now: Date = Date()) -> String? {
        if let message = basicValidationMessage { return message }
        // 普通日的 1440 分钟上限已经由 basicValidationMessage 检查过。
        // 只有时区偏移变化才可能缩短相邻主时间的间隔，检查切换前后即可。
        // 同时检查切换日的下一轮，覆盖主时间本身在跳过的小时中，被顺延到 03:00 的情况。
        guard !steps.isEmpty else { return nil }
        let totalSeconds = TimeInterval(totalIntervalMinutes) * 60
        var cursor = now.addingTimeInterval(-2 * 86400)
        guard let horizon = calendar.date(byAdding: .day, value: 372, to: cursor) else {
            return String(localized: "无法计算下一次主提醒，请检查系统日期。")
        }
        while let change = calendar.timeZone.nextDaylightSavingTimeTransition(after: cursor), change <= horizon {
            guard change > cursor,
                  var start = nextMainDate(after: change.addingTimeInterval(-2 * 86400), calendar: calendar) else {
                return String(localized: "无法计算下一次主提醒，请检查系统日期。")
            }
            while start <= change.addingTimeInterval(86400) {
                guard let end = nextMainDate(after: start, calendar: calendar), end > start else {
                    return String(localized: "无法计算下一次主提醒，请检查系统日期。")
                }
                if totalSeconds >= end.timeIntervalSince(start) {
                    let minutes = Int(end.timeIntervalSince(start) / 60)
                    return String(localized: "当前时区存在不足 24 小时的提醒周期，累计间隔须少于 \(minutes) 分钟。")
                }
                start = end
            }
            cursor = change
        }
        return nil
    }

    fileprivate func cycle(containing date: Date, calendar: Calendar) -> (start: Date, end: Date)? {
        let day = calendar.startOfDay(for: date)
        guard let today = nextMainDate(after: day.addingTimeInterval(-1), calendar: calendar) else { return nil }
        let start: Date
        if today <= date {
            start = today
        } else {
            guard let previousDay = calendar.date(byAdding: .day, value: -1, to: day),
                  let previous = nextMainDate(after: previousDay.addingTimeInterval(-1), calendar: calendar),
                  previous <= date else { return nil }
            start = previous
        }
        guard let end = nextMainDate(after: start, calendar: calendar), start <= date, date < end else { return nil }
        return (start, end)
    }
}

struct ReminderChainValidationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class ReminderChainStore: ObservableObject {
    fileprivate struct Entry: Codable, Equatable {
        var chain: ReminderChain
        var revision: UUID
        /// 只提醒计划时间晚于此时刻的步骤：保存、修改或重新启用后，本轮剩余步骤仍会提醒。
        var startsAfter: Date
    }

    private struct Archive: Codable {
        var version = 1
        var entries: [Entry]
    }

    static let storageKey = "reminderChains.v1"
    static let recoveryBackupKey = "reminderChains.recoveryBackup.v1"
    @Published private(set) var chains: [ReminderChain] = []
    @Published private(set) var loadError: String?
    fileprivate private(set) var entries: [Entry] = []
    fileprivate let changes = PassthroughSubject<Void, Never>()
    private let defaults: UserDefaults
    private let now: () -> Date
    private let calendar: () -> Calendar
    private var unreadableValue: Any?

    init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        calendar: @escaping () -> Calendar = { .current }
    ) {
        self.defaults = defaults
        self.now = now
        self.calendar = calendar
        reload()
    }

    /// 语言重新打开时，新进程可能早于旧进程最后一次保存创建本对象。
    func reload() {
        guard let storedValue = defaults.object(forKey: Self.storageKey) else {
            entries = []
            unreadableValue = nil
            loadError = nil
            publish()
            return
        }
        guard let data = storedValue as? Data,
              let archive = try? JSONDecoder().decode(Archive.self, from: data),
              archive.version == 1 else {
            entries = []
            unreadableValue = storedValue
            loadError = String(localized: "连环提醒数据无法读取。新建提醒时会先保留原数据备份。")
            publish()
            return
        }
        unreadableValue = nil
        loadError = nil
        var seen = Set<UUID>()
        entries = archive.entries.filter { seen.insert($0.chain.id).inserted }
        publish()
    }

    func save(_ chain: ReminderChain) throws {
        let date = now()
        if let message = chain.validationMessage(calendar: calendar(), now: date) {
            throw ReminderChainValidationError(message: message)
        }
        var cleaned = chain
        cleaned.title = cleaned.title.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.steps = cleaned.steps.map { step in
            var step = step
            step.title = step.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return step
        }
        if let index = entries.firstIndex(where: { $0.chain.id == cleaned.id }) {
            guard entries[index].chain != cleaned else { return }
            entries[index] = Entry(chain: cleaned, revision: UUID(), startsAfter: date)
        } else {
            entries.append(Entry(chain: cleaned, revision: UUID(), startsAfter: date))
        }
        persistAndPublish()
    }

    func delete(id: UUID) {
        entries.removeAll { $0.chain.id == id }
        persistAndPublish()
    }

    func setEnabled(_ enabled: Bool, id: UUID) throws {
        guard let index = entries.firstIndex(where: { $0.chain.id == id }),
              entries[index].chain.isEnabled != enabled else { return }
        if enabled {
            var chain = entries[index].chain
            chain.isEnabled = true
            try save(chain)
        } else {
            // 损坏或过时的计划也必须可以关闭。
            entries[index].chain.isEnabled = false
            entries[index].revision = UUID()
            entries[index].startsAfter = now()
            persistAndPublish()
        }
    }

    private func persistAndPublish() {
        if let data = try? JSONEncoder().encode(Archive(entries: entries)) {
            if let unreadableValue {
                defaults.set(unreadableValue, forKey: Self.recoveryBackupKey)
                self.unreadableValue = nil
                loadError = nil
            }
            defaults.set(data, forKey: Self.storageKey)
        }
        publish()
    }

    private func publish() {
        chains = entries.map(\.chain)
        // 在 @Published 的 willSet 结束后发送，调度器能同步读到新配置。
        changes.send()
    }
}

struct ReminderChainOccurrence: Identifiable, Codable, Equatable {
    var id: String
    var chainID: UUID
    var chainTitle: String
    var title: String
    var scheduledAt: Date
    var cycleStart: Date
    var cycleEnd: Date
    /// 确认时使用展示的主提醒所属日期，避免切换时区后反推到另一轮。
    var localDay: Int?
}

@MainActor
final class ReminderChainScheduler: ObservableObject {
    private struct CycleDelivery: Codable, Equatable {
        var cycleStart: Date
        var lastDeliveredAt: Date
        // 旧归档没有以下两项，启动时从原计划时间和待确认队列补齐。
        var localDay: Int?
        var needsConfirmation: Bool?

        /// 同一版本中每步偏移严格递增。跨时区时，主时间的绝对值会变，偏移不变。
        var deliveredOffset: TimeInterval { lastDeliveredAt.timeIntervalSince(cycleStart) }
    }

    private struct DeliveryState: Codable, Equatable {
        var revision: UUID
        // 按处理顺序保留最近 400 轮；误调未来日期不会压住当前日期的后续提醒。
        var cycles: [CycleDelivery] = []
    }

    private struct Archive: Codable {
        var version = 1
        var deliveries: [String: DeliveryState]
        var pending: [ReminderChainOccurrence]
    }

    static let storageKey = "reminderChainRuntime.v1"
    @Published private(set) var pending: [ReminderChainOccurrence] = []
    var onReminder: (() -> Void)?
    private let store: ReminderChainStore
    private let defaults: UserDefaults
    private let now: () -> Date
    private let calendar: () -> Calendar
    private let usesSystemTimer: Bool
    private var deliveries: [String: DeliveryState] = [:]
    private var timer: Timer?
    private(set) var timerDate: Date?
    private var configurationSubscription: AnyCancellable?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var timeObservers: [NSObjectProtocol] = []
    private var isRunning = false

    var activeTimerCount: Int { timer?.isValid == true ? 1 : 0 }
    private(set) var timerStartCount = 0

    init(
        store: ReminderChainStore,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        calendar: @escaping () -> Calendar = { .current },
        usesSystemTimer: Bool = true
    ) {
        self.store = store
        self.defaults = defaults
        self.now = now
        self.calendar = calendar
        self.usesSystemTimer = usesSystemTimer
        configurationSubscription = store.changes.sink { [weak self] in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func start() {
        guard !isRunning else { return }
        store.reload()
        if let data = defaults.data(forKey: Self.storageKey),
           let archive = try? JSONDecoder().decode(Archive.self, from: data), archive.version == 1 {
            deliveries = archive.deliveries
            let calendar = calendar()
            for (key, var state) in archive.deliveries where state.cycles.contains(where: { $0.localDay == nil }) {
                let pending = archive.pending.first { $0.chainID.uuidString == key }
                state.cycles = Self.migrate(state.cycles, pending: pending, calendar: calendar)
                deliveries[key] = state
            }
            if deliveries != archive.deliveries { persist(pending: archive.pending) }
        } else {
            deliveries = [:]
        }
        isRunning = true
        tick()
        guard usesSystemTimer else { return }
        observeSystemEvents()
    }

    /// 旧版切换时区后同一天可能已经记过多轮。只保留进度最远的一轮，
    /// 偏移相同时保留仍待用户确认的那条。
    private static func migrate(
        _ cycles: [CycleDelivery], pending: ReminderChainOccurrence?, calendar: Calendar
    ) -> [CycleDelivery] {
        var result: [CycleDelivery] = []
        var indices: [Int: Int] = [:]
        for var cycle in cycles {
            guard let day = cycle.localDay ?? localDay(of: cycle.cycleStart, calendar: calendar) else { continue }
            cycle.localDay = day
            if cycle.needsConfirmation == nil {
                cycle.needsConfirmation = pending?.cycleStart == cycle.cycleStart
                    && pending?.scheduledAt == cycle.lastDeliveredAt
            }
            if let i = indices[day] {
                let previous = result[i]
                if cycle.deliveredOffset > previous.deliveredOffset
                    || (cycle.deliveredOffset == previous.deliveredOffset && cycle.needsConfirmation == true) {
                    result[i] = cycle
                }
            } else {
                indices[day] = result.count
                result.append(cycle)
            }
        }
        return result
    }

    func shutdown() {
        guard isRunning else { return }
        persist(pending: pending)
        isRunning = false
        timer?.invalidate()
        timer = nil
        timerDate = nil
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        timeObservers.forEach { NotificationCenter.default.removeObserver($0) }
        workspaceObservers.removeAll()
        timeObservers.removeAll()
    }

    func acknowledge(id: String) {
        guard let item = pending.first(where: { $0.id == id }) else { return }
        let key = item.chainID.uuidString
        if let index = deliveries[key]?.cycles.firstIndex(where: { $0.localDay == item.localDay }) {
            deliveries[key]?.cycles[index].needsConfirmation = false
        }
        let remaining = pending.filter { $0.id != id }
        persist(pending: remaining)
        pending = remaining
    }

    func systemTimeDidChange() {
        // 单次 Timer 使用相对等待时长；即使下个 Date 没变，墙钟调整后也须重新装表。
        timer?.invalidate()
        timer = nil
        timerDate = nil
        tick()
    }

    func tick() {
        guard isRunning else { return }
        let date = now()
        let calendar = calendar()
        let previousDeliveries = deliveries
        var validIDs = Set<String>()
        var nextPending: [ReminderChainOccurrence] = []
        var shouldPlaySound = false
        for entry in store.entries {
            let chain = entry.chain
            let key = chain.id.uuidString
            validIDs.insert(key)
            var state = deliveries[key] ?? DeliveryState(revision: entry.revision)
            if state.revision != entry.revision { state = DeliveryState(revision: entry.revision) }
            defer { deliveries[key] = state }
            guard chain.isEnabled, chain.basicValidationMessage == nil,
                  let cycle = chain.cycle(containing: date, calendar: calendar),
                  let day = Self.localDay(of: cycle.start, calendar: calendar),
                  TimeInterval(chain.totalIntervalMinutes) * 60 < cycle.end.timeIntervalSince(cycle.start) else { continue }

            // 进入新一轮才清除旧轮未确认项。回拨到未到点时只隐藏，重新到点时静默恢复。
            for i in state.cycles.indices where state.cycles[i].needsConfirmation == true
                && (state.cycles[i].localDay ?? day) < day {
                state.cycles[i].needsConfirmation = false
            }
            guard let latest = occurrences(for: entry, start: cycle.start, end: cycle.end, day: day)
                .last(where: { $0.scheduledAt <= date }) else { continue }
            let offset = latest.scheduledAt.timeIntervalSince(cycle.start)
            let index = state.cycles.firstIndex { $0.localDay == day }
            let previous = index.map { state.cycles[$0] }
            if let previous, offset <= previous.deliveredOffset {
                guard offset == previous.deliveredOffset, previous.needsConfirmation == true else { continue }
            } else {
                // 保存或启用时已过去的步骤不补；本轮尚未到的步骤照常提醒。
                guard latest.scheduledAt > entry.startsAfter else { continue }
                shouldPlaySound = true
            }
            let delivery = CycleDelivery(
                cycleStart: cycle.start, lastDeliveredAt: latest.scheduledAt, localDay: day, needsConfirmation: true
            )
            if delivery != previous {
                if let index { state.cycles.remove(at: index) }
                state.cycles.append(delivery)
                if state.cycles.count > 400 { state.cycles.removeFirst(state.cycles.count - 400) }
            }
            nextPending.append(latest)
        }
        deliveries = deliveries.filter { validIDs.contains($0.key) }
        nextPending.sort {
            $0.scheduledAt == $1.scheduledAt ? $0.id < $1.id : $0.scheduledAt < $1.scheduledAt
        }
        if deliveries != previousDeliveries || nextPending != pending {
            persist(pending: nextPending)
            if nextPending != pending { pending = nextPending }
        }
        scheduleNextTimer(after: date, calendar: calendar)
        if shouldPlaySound { onReminder?() }
    }

    /// 轮次按主提醒所属的当地日期识别，跨午夜的子步骤仍属于前一天的主提醒。
    private static func localDay(of start: Date, calendar: Calendar) -> Int? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        // ordinality(of: .day, in: .era) 在 macOS 可能按 UTC 换日，必须显式取当地年月日。
        let parts = gregorian.dateComponents([.year, .month, .day], from: start)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return year * 10_000 + month * 100 + day
    }

    private func occurrences(for entry: ReminderChainStore.Entry, start: Date, end: Date, day: Int) -> [ReminderChainOccurrence] {
        let chain = entry.chain
        let prefix = "\(chain.id.uuidString)/\(entry.revision.uuidString)/\(day)"
        var result = [ReminderChainOccurrence(
            id: prefix + "/main", chainID: chain.id, chainTitle: chain.title,
            title: chain.title, scheduledAt: start, cycleStart: start, cycleEnd: end, localDay: day
        )]
        var minutes = 0
        for step in chain.steps {
            minutes += step.intervalMinutes // 调用前已校验总和 < 1440。
            result.append(ReminderChainOccurrence(
                id: prefix + "/" + step.id.uuidString, chainID: chain.id, chainTitle: chain.title,
                title: step.title, scheduledAt: start.addingTimeInterval(TimeInterval(minutes) * 60),
                cycleStart: start, cycleEnd: end, localDay: day
            ))
        }
        return result
    }

    private func persist(pending: [ReminderChainOccurrence]) {
        guard let data = try? JSONEncoder().encode(Archive(deliveries: deliveries, pending: pending)) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    /// 只为最近一步或下一轮装一个单次计时器；无启用计划时不唤醒主线程。
    private func scheduleNextTimer(after date: Date, calendar: Calendar) {
        guard usesSystemTimer else { return }
        var next: Date?
        for entry in store.entries where entry.chain.isEnabled && entry.chain.basicValidationMessage == nil {
            let chain = entry.chain
            // 换区后，已经投递但尚未确认的步骤可能移到保存时刻之前。
            // 回拨时仍要按新时区唤醒，是否属于新投递由 tick 的进度检查决定。
            let awaitingConfirmation = deliveries[chain.id.uuidString]?.cycles.contains { $0.needsConfirmation == true } ?? false
            let after = awaitingConfirmation ? date : max(date, entry.startsAfter)
            if let main = chain.nextMainDate(after: after, calendar: calendar) {
                next = min(next ?? main, main)
            }
            if let cycle = chain.cycle(containing: date, calendar: calendar),
               let day = Self.localDay(of: cycle.start, calendar: calendar),
               TimeInterval(chain.totalIntervalMinutes) * 60 < cycle.end.timeIntervalSince(cycle.start),
               let step = occurrences(for: entry, start: cycle.start, end: cycle.end, day: day)
                .first(where: { $0.scheduledAt > after }) {
                next = min(next ?? step.scheduledAt, step.scheduledAt)
            }
        }
        if next == timerDate, timer?.isValid == true { return }
        timer?.invalidate()
        timer = nil
        timerDate = next
        guard let next else { return }
        let timer = Timer(timeInterval: max(0.1, next.timeIntervalSince(date)), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.timer = nil
                self?.timerDate = nil
                self?.tick()
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        timerStartCount += 1
    }

    private func observeSystemEvents() {
        workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemTimeDidChange() }
        })
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged] {
            timeObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemTimeDidChange() }
            })
        }
    }
}
