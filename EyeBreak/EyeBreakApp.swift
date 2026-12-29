import Combine
import SwiftUI
import os

@main
struct EyeBreakApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // 菜单栏图标在启动时就插入。1.5.2 曾用 isInserted 绑定延迟插入，但 App 场景不会观察
        // AppDelegate 的发布值，导致图标始终不出现；语言切换重新打开时允许新旧图标短暂并存。
        MenuBarExtra {
            MenuContentView(
                model: appDelegate.model, launchAtLogin: appDelegate.launchAtLogin,
                stats: appDelegate.stats, sounds: appDelegate.sounds,
                updates: appDelegate.updates, schedule: appDelegate.schedule,
                openSettings: { appDelegate.openSettings(achievements: $0) },
                menuWindowChanged: { appDelegate.menuWindow = $0 }
            )
        } label: {
            MenuBarLabel(model: appDelegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// 计时模型、提示音和休息面板由 AppDelegate 持有，生命周期等同于进程，
/// 与菜单面板是否打开无关——关闭面板不会停止计时。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let appearance: AppearanceSettings
    let language: LanguageSettings
    let model: EyeBreakModel
    let sounds: ReminderSounds
    let schedule: WorkScheduleSettings
    let launchAtLogin: LaunchAtLogin
    let stats: TomatoStats
    let updates: AppUpdater
    let reminderChains: ReminderChainStore
    let chainScheduler: ReminderChainScheduler
    weak var menuWindow: NSWindow?
    private let shouldShowOnboarding: Bool
    private var settingsWindow: SettingsWindowController?
    private var onboardingWindow: OnboardingWindowController?
    private var shortcutMonitor: Any?
    private var breakPanel: BreakPanelController?
    private var chainPanel: ReminderChainPanelController?
    private var startupTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    override init() {
        // 必须先读持久域：后续状态对象与 Sparkle 的初始化可能写入偏好。
        let defaults = UserDefaults.standard
        let domain = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        shouldShowOnboarding = OnboardingPolicy.shouldPresent(persistentDomain: domain)
        appearance = AppearanceSettings(defaults: defaults)
        language = LanguageSettings(defaults: defaults)
        if !shouldShowOnboarding, !EyeBreakConfig.isRunningTests {
            defaults.set(true, forKey: OnboardingPolicy.seenKey)
        }
        launchAtLogin = LaunchAtLogin()
        stats = TomatoStats()
        updates = AppUpdater()
        let schedule = WorkScheduleSettings()
        let sounds = ReminderSounds(choice: EyeBreakConfig.reminderSound)
        sounds.onChoiceChanged = { EyeBreakConfig.reminderSound = $0 }
        let model = EyeBreakModel(
            workInterval: EyeBreakConfig.workInterval,
            restDuration: EyeBreakConfig.restDuration,
            reminder: sounds,
            isWorkTime: { [weak schedule] in schedule?.schedule.contains(Date()) ?? true },
            nextWorkTime: { [weak schedule] date in schedule?.schedule.nextStart(after: date) },
            exerciseIndex: EyeBreakConfig.exerciseIndex,
            enabledExercises: EyeBreakConfig.enabledExercises,
            longBreak: EyeBreakConfig.longBreak
        )
        model.onPreferencesChanged = { work, rest in
            EyeBreakConfig.save(workInterval: work, restDuration: rest)
        }
        model.onEnabledExercisesChanged = { EyeBreakConfig.enabledExercises = $0 }
        model.onLongBreakChanged = { EyeBreakConfig.longBreak = $0 }
        schedule.onScheduleChanged = { [weak model] in model?.workScheduleDidChange() }
        self.model = model
        IntentHub.shared.model = model
        self.sounds = sounds
        self.schedule = schedule
        let reminderChains = ReminderChainStore(defaults: defaults)
        self.reminderChains = reminderChains
        chainScheduler = ReminderChainScheduler(store: reminderChains, defaults: defaults)
        super.init()
        language.beforeReopen = { [weak model] in
            guard let model else { return }
            EyeBreakConfig.saveSnapshot(model.snapshot())
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 单元测试以本 App 为宿主运行，不要在测试中弹出面板
        guard !EyeBreakConfig.isRunningTests else { return }
        if let previousPID = RelaunchHandoff.previousProcessID(
            in: ProcessInfo.processInfo.arguments,
            currentProcessID: ProcessInfo.processInfo.processIdentifier
        ) {
            // 先完成 App 启动，旧实例才能收到 NSWorkspace 的成功回调并退出。
            // 退出之前不恢复快照、不启动 Sparkle，避免读到旧实例尚未写完的计时状态。
            startupTask = Task { [weak self] in
                let exited = await RelaunchHandoff.waitForExit(processID: previousPID) { pid in
                    guard let previous = NSRunningApplication(processIdentifier: pid), !previous.isTerminated else { return false }
                    return previous.bundleURL?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
                }
                guard !Task.isCancelled, let self else { return }
                guard exited else {
                    // 旧进程未正常退出时撤销接管，新实例退出，避免长期留下第二个菜单栏图标。
                    NSApp.terminate(nil)
                    return
                }
                RelaunchHandoff.synchronizePreferences()
                self.stats.reloadFromDefaults()
                self.model.refreshExerciseIndexBeforeRestoring(EyeBreakConfig.exerciseIndex)
                self.finishLaunching()
            }
        } else {
            finishLaunching()
        }
    }

    private func finishLaunching() {
        // 先记账再创建面板：两者都订阅 breakCompleted，按订阅顺序收到，庆祝画面才能显示最新数量
        model.breakCompleted
            .sink { [stats] in MainActor.assumeIsolated { stats.recordBreak() } }
            .store(in: &cancellables)
        model.$exerciseIndex
            .dropFirst()
            .sink { EyeBreakConfig.exerciseIndex = $0 }
            .store(in: &cancellables)
        breakPanel = BreakPanelController(model: model, stats: stats)
        chainPanel = ReminderChainPanelController(scheduler: chainScheduler)
        chainScheduler.onReminder = { [weak sounds] in sounds?.deliverChainReminder() }
        chainScheduler.start()
        if EyeBreakConfig.autoStart {
            model.startAutomatically()
        } else if let snapshot = EyeBreakConfig.loadSnapshot() {
            model.restore(snapshot)
        }
        // 先恢复再开始保存，避免启动时的初始状态覆盖掉上次的快照
        model.onSnapshot = { EyeBreakConfig.saveSnapshot($0) }
        updates.start()
        installShortcuts()
        if shouldShowOnboarding { showOnboarding() }
        // 专注模式在启动前就已开启时，系统不会再调用过滤条件，这里主动读一次当前状态
        Task { [model] in
            if let filter = try? await EyeBreakFocusFilter.current {
                model.setFocusHold(filter.pauseReminders)
            }
        }
        // 日期、时钟或时区变化后，打开的菜单也应立即显示本地日期对应的统计。
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: RunLoop.main)
                .sink { [stats] _ in MainActor.assumeIsolated { stats.refresh() } }
                .store(in: &cancellables)
        }
        #if DEBUG
        Logger(subsystem: "EyeBreak", category: "debug")
            .notice("Idle seconds at launch: \(SystemIdle.seconds(), format: .fixed(precision: 1)), away threshold: \(EyeBreakConfig.awayThreshold), login item enabled: \(self.launchAtLogin.isEnabled), audio devices: \(MeetingDetector.audioDevices().count), running audio devices: \(MeetingDetector.audioDevices().filter(MeetingDetector.isAudioDeviceRunning).count), mic in use: \(MeetingDetector.isMicrophoneInUse()), visible windows: \((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]])?.count ?? -1), frontmost fullscreen: \(FullscreenDetector.isFrontmostAppFullscreen())")
        #endif
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !language.isReopening,
              launchAtLogin.shouldKeepRunning(for: NSAppleEventManager.shared().currentAppleEvent) else {
            return .terminateNow
        }
        Logger(subsystem: "EyeBreak", category: "login-item")
            .notice("App Intents finished its background task, keeping the login item running")
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        startupTask?.cancel()
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
        model.shutdown()
        chainScheduler.shutdown()
        chainPanel?.shutdown()
        if language.isReopening {
            // shutdown 的最后一份快照可能晚于启动新进程，再同步一次供其接管。
            RelaunchHandoff.synchronizePreferences()
        }
    }

    func openSettings(achievements: Bool = false) {
        menuWindow?.close()
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(
                model: model, launchAtLogin: launchAtLogin, stats: stats,
                sounds: sounds, updates: updates, schedule: schedule,
                appearance: appearance, language: language,
                reminderChains: reminderChains,
                onReplayOnboarding: { [weak self] in self?.showOnboarding() }
            )
        }
        settingsWindow?.show(section: achievements ? .achievements : nil)
    }

    private func showOnboarding() {
        menuWindow?.close()
        if onboardingWindow == nil {
            onboardingWindow = OnboardingWindowController(model: model)
        }
        onboardingWindow?.present()
    }

    /// LSUIElement 没有可见主菜单，用应用内事件监听保证快捷键有效；不监听其他应用。
    private func installShortcuts() {
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self,
                      event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
                      event.charactersIgnoringModifiers == ",",
                      self.menuWindow?.isVisible == true || NSApp.keyWindow != nil else { return false }
                self.openSettings()
                return true
            }
            return handled ? nil : event
        }
    }
}

struct MenuBarLabel: View {
    let model: EyeBreakModel
    @AppStorage(EyeBreakConfig.showMenuBarTimeKey) private var showTime = false
    @AppStorage(EyeBreakConfig.showBreakCountdownPanelKey) private var showBreakCountdownPanel = true

    private var timeDisplay: MenuBarLabelState.TimeDisplay {
        if showTime { return .always }
        return showBreakCountdownPanel ? .hidden : .breaksOnly
    }

    var body: some View {
        MenuBarLabelContent(model: model, timeDisplay: timeDisplay)
    }
}

/// 偏好由外层读取，使测试的 defaultAppStorage 和设置窗口的修改都能正常传入。
private struct MenuBarLabelContent: View {
    @StateObject private var state: MenuBarLabelState
    let timeDisplay: MenuBarLabelState.TimeDisplay

    init(model: EyeBreakModel, timeDisplay: MenuBarLabelState.TimeDisplay) {
        _state = StateObject(wrappedValue: MenuBarLabelState(model: model, timeDisplay: timeDisplay))
        self.timeDisplay = timeDisplay
    }

    var body: some View {
        Image(nsImage: MenuBarIcon.compose(assetName: state.presentation.assetName, text: state.presentation.text))
            .accessibilityLabel(state.presentation.accessibility)
            .onChange(of: timeDisplay) { state.timeDisplay = $0 }
    }
}
