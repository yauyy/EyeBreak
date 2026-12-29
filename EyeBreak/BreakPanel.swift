import AppKit
import Combine
import SwiftUI

/// 休息提醒的悬浮面板：专注结束后一直停留在屏幕右上角，直到用户开始休息或跳过；
/// 休息中按设置显示倒计时，休息完成后撒花庆祝，然后自动收起。
@MainActor
final class BreakPanelController {
    final class State: ObservableObject {
        @Published var celebrating = false
        @Published var isPresented = false
    }

    static let panelSize = NSSize(width: 300, height: 264)
    private static let celebrationDuration: UInt64 = 2_800_000_000

    private let model: EyeBreakModel
    private let stats: TomatoStats
    private let defaults: UserDefaults
    private let presentation: BreakPanelPresentation
    private let state = State()
    private var panel: NSPanel?
    private var cancellables: Set<AnyCancellable> = []
    private var celebrationTask: Task<Void, Never>?
    /// 面板是否应当显示；淡出动画期间再次显示时据此取消收起
    private var wantsVisible = false

    init(model: EyeBreakModel, stats: TomatoStats, defaults: UserDefaults = .standard) {
        self.model = model
        self.stats = stats
        self.defaults = defaults
        presentation = BreakPanelPresentation(model: model)
        model.$phase
            .removeDuplicates()
            .sink { [weak self] phase in
                MainActor.assumeIsolated { self?.phaseChanged(to: phase) }
            }
            .store(in: &cancellables)
        model.breakCompleted
            .sink { [weak self] in
                MainActor.assumeIsolated { self?.celebrate() }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: defaults)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.model.phase == .resting else { return }
                    self.updateCountdownPanel()
                }
            }
            .store(in: &cancellables)
    }

    private func phaseChanged(to phase: EyeBreakModel.Phase) {
        // phase 在 willSet 发布；首次创建宿主时也必须采用正在发送的新阶段。
        presentation.synchronizePhase(phase)
        switch phase {
        case .awaitingBreak:
            cancelCelebration()
            show()
            // 只在进入等待休息时播报一次；倒计时更新不触发主动播报。
            NSAccessibility.post(
                element: NSApp as Any,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: model.isLongBreak ? String(localized: "起来活动一下吧") : String(localized: "休息一下眼睛吧"),
                    .priority: NSAccessibilityPriorityLevel.medium.rawValue
                ]
            )
        case .resting:
            cancelCelebration()
            updateCountdownPanel()
        case .idle, .working, .paused, .away, .offHours:
            // 休息自然结束时 breakCompleted 先于阶段切换发出，此时正在撒花，稍后再收起
            if !state.celebrating { hide() }
        }
    }

    private func updateCountdownPanel() {
        let showCountdown = defaults.object(forKey: EyeBreakConfig.showBreakCountdownPanelKey) as? Bool ?? true
        if showCountdown {
            if !wantsVisible { show() }
        } else if state.isPresented {
            // 立即收起提醒，避免淡出时闪现休息倒计时。
            wantsVisible = false
            panel?.orderOut(nil)
            state.isPresented = false
        }
    }

    private func celebrate() {
        state.celebrating = true
        show()
        celebrationTask?.cancel()
        celebrationTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.celebrationDuration)
            guard !Task.isCancelled, let self else { return }
            self.state.celebrating = false
            if !self.model.isOnBreak { self.hide() }
        }
    }

    private func cancelCelebration() {
        celebrationTask?.cancel()
        celebrationTask = nil
        state.celebrating = false
    }

    private func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        wantsVisible = true
        state.isPresented = true
        guard !panel.isVisible else {
            panel.alphaValue = 1
            return
        }
        position(panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            panel.animator().alphaValue = 1
        }
    }

    private func hide() {
        wantsVisible = false
        guard let panel, panel.isVisible else {
            state.isPresented = false
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // 动画期间可能又需要显示（例如刚跳过又重新计时到点），此时不要收起
                guard let self, !self.wantsVisible else { return }
                panel.orderOut(nil)
                // orderOut 不保证触发 SwiftUI 的 onDisappear，淡出结束后主动卸载内容来取消所有时间线。
                self.state.isPresented = false
            }
        })
    }

    /// 多显示器时出现在鼠标所在的屏幕上，也就是用户正在看的那块
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let frame = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: frame.maxX - Self.panelSize.width - 16, y: frame.maxY - Self.panelSize.height - 12))
    }

    private func makePanel() -> NSPanel {
        let panel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        // 所有桌面空间、全屏应用之上都能看到
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.onEscape = { [weak model] in
            guard let model else { return }
            switch model.phase {
            case .awaitingBreak: model.snooze()
            case .resting: model.skipBreak()
            case .idle, .working, .paused, .away, .offHours: break
            }
        }
        panel.contentView = NSHostingView(rootView: BreakPanelView(model: model, state: state, stats: stats, presentation: presentation))
        return panel
    }
}

/// 不抢焦点的面板，但仍允许点击其中的按钮
private final class FloatingPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        // 仅处理面板已经获焦后的 Esc，显示面板本身仍不激活 App 或抢焦点。
        if isKeyWindow, event.type == .keyDown, event.keyCode == 53 {
            onEscape?()
            return
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

/// 面板外壳只观察阶段和配置；秒数更新留给下面两个很小的倒计时视图。
@MainActor
final class BreakPanelPresentation: ObservableObject {
    struct Configuration: Equatable {
        var phase: EyeBreakModel.Phase
        var exercise: RestExercise
        var isLongBreak: Bool
        /// 这次休息会用的时长：长休息用长休息设置，否则用眺望时长
        var breakDuration: TimeInterval
    }

    @Published private(set) var configuration: Configuration
    private var subscription: AnyCancellable?

    init(model: EyeBreakModel) {
        configuration = Configuration(
            phase: model.phase, exercise: model.exercise, isLongBreak: model.isLongBreak, breakDuration: model.plannedBreakDuration
        )
        subscription = Publishers.CombineLatest(
            Publishers.CombineLatest4(model.$phase, model.$exerciseIndex, model.$restDuration, model.$isLongBreak),
            model.$longBreak
        )
            .map { basics, longBreak in
                let (phase, index, restDuration, isLongBreak) = basics
                return Configuration(
                    phase: phase, exercise: RestExercise.at(max(0, index)), isLongBreak: isLongBreak,
                    breakDuration: isLongBreak ? longBreak.duration : restDuration
                )
            }
            .removeDuplicates()
            .sink { [weak self] configuration in
                MainActor.assumeIsolated {
                    guard let self, self.configuration != configuration else { return }
                    self.configuration = configuration
                }
            }
    }

    func synchronizePhase(_ phase: EyeBreakModel.Phase) {
        guard configuration.phase != phase else { return }
        configuration.phase = phase
    }
}

struct BreakPanelView: View {
    let model: EyeBreakModel
    @ObservedObject var state: BreakPanelController.State
    @ObservedObject var stats: TomatoStats
    var animationTime: TimeInterval? = nil
    @StateObject private var presentation: BreakPanelPresentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var replayID = 0

    init(
        model: EyeBreakModel, state: BreakPanelController.State, stats: TomatoStats,
        animationTime: TimeInterval? = nil, presentation: BreakPanelPresentation? = nil
    ) {
        self.model = model
        self.state = state
        self.stats = stats
        self.animationTime = animationTime
        _presentation = StateObject(wrappedValue: presentation ?? BreakPanelPresentation(model: model))
    }

    var body: some View {
        Group {
            if state.isPresented { panelContent }
        }
        .frame(width: BreakPanelController.panelSize.width, height: BreakPanelController.panelSize.height)
    }

    private var panelContent: some View {
        ZStack {
            PolkaDots()

            Group {
                if state.celebrating {
                    CelebrationContent(todayCount: stats.today, unlocked: stats.justUnlocked, isSnapshot: animationTime != nil)
                } else if presentation.configuration.phase == .resting {
                    resting
                } else {
                    awaiting
                }
            }
            .padding(.top, 22)
            .padding([.horizontal, .bottom], Theme.Spacing.panel)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))

            if state.celebrating && !reduceMotion && animationTime == nil {
                ConfettiView()
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: state.celebrating)
        .animation(.easeInOut(duration: 0.25), value: presentation.configuration.phase)
        .frame(width: BreakPanelController.panelSize.width, height: BreakPanelController.panelSize.height)
        .background(Theme.cream)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                .strokeBorder(Theme.creamDeep, lineWidth: 2)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            if inside && !isHovered && model.phase == .awaitingBreak && !state.celebrating {
                replayID += 1
            }
            isHovered = inside
        }
        .onDisappear { isHovered = false }
    }

    private var awaiting: some View {
        VStack(spacing: 0) {
            TomatoCharacter(motion: presentation.configuration.exercise.motion, size: 76, time: animationTime, loops: 2, replayID: replayID)
            Text(verbatim: presentation.configuration.isLongBreak ? String(localized: "起来活动一下吧") : String(localized: "休息一下眼睛吧"))
                .font(Theme.font(19, .bold))
                .foregroundStyle(Theme.ink)
                .padding(.top, 10)
            Text(verbatim: Self.breakHint(
                instruction: presentation.configuration.exercise.instruction, duration: presentation.configuration.breakDuration
            ))
                .font(Theme.font(13))
                .foregroundStyle(Theme.inkSoft)
                .padding(.top, 4)
            Spacer(minLength: 12)
            BreakChoices(model: model)
        }
    }

    private var resting: some View {
        VStack(spacing: 0) {
            RestCountdownRing(model: model)
                .frame(width: 124, height: 124)
                .overlay {
                    // 番茄仔与秒级圆环是兄弟视图，圆环刷新不会重建角色或其播放任务。
                    TomatoCharacter(motion: presentation.configuration.exercise.motion, size: 82, time: animationTime, loops: 2)
                }
            Text(presentation.configuration.exercise.title)
                .font(Theme.font(18, .bold))
                .foregroundStyle(Theme.ink)
                .padding(.top, 12)
            RestCountdownText(model: model)
                .padding(.top, 2)
            Spacer(minLength: 6)
            Button("提前结束", action: model.skipBreak)
                .buttonStyle(PillButtonStyle(kind: .plain))
        }
    }

    /// 提醒面板的一句说明：整分钟的长休息说「放松 N 分钟」，其余按秒。
    static func breakHint(instruction: String, duration: TimeInterval) -> String {
        let seconds = Int(duration)
        if seconds >= 60, seconds % 60 == 0 {
            return String(localized: "\(instruction)，放松 \(seconds / 60) 分钟")
        }
        return String(localized: "\(instruction)，放松 \(seconds) 秒")
    }

    /// 休息倒计时文字：长休息超过一分钟时显示分和秒。
    static func remainingText(seconds: Int) -> String {
        seconds >= 60 ? String(localized: "还剩 \(seconds / 60) 分 \(seconds % 60) 秒") : String(localized: "还剩 \(seconds) 秒")
    }

    static func remainingAccessibilityText(seconds: Int) -> String {
        seconds >= 60
            ? String(localized: "休息中，剩余 \(seconds / 60) 分 \(seconds % 60) 秒")
            : String(localized: "休息中，剩余 \(seconds) 秒")
    }
}

private struct RestCountdownRing: View {
    @ObservedObject var model: EyeBreakModel

    var body: some View {
        RingView(
            remaining: 1 - model.progress, color: Theme.leaf, lineWidth: 10,
            phase: model.phase, duration: model.currentBreakDuration
        ) { Color.clear }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: BreakPanelView.remainingAccessibilityText(seconds: model.remainingSeconds)))
    }
}

private struct RestCountdownText: View {
    @ObservedObject var model: EyeBreakModel

    var body: some View {
        Text(verbatim: BreakPanelView.remainingText(seconds: model.remainingSeconds))
            .font(Theme.font(13, .medium))
            .monospacedDigit()
            .foregroundStyle(Theme.inkSoft)
    }
}

/// 等待休息时的三个选择：底部一排两个胶囊按钮（与面板圆角同心），跳过作为次要的文字按钮放在上方
struct BreakChoices: View {
    @ObservedObject var model: EyeBreakModel

    var body: some View {
        VStack(spacing: 8) {
            Button("跳过这次", action: model.skipBreak)
                .buttonStyle(PillButtonStyle(kind: .plain))
            HStack(spacing: 10) {
                Button(action: model.snooze) { Text(verbatim: snoozeTitle) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                Button("开始休息", action: model.startBreak)
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var snoozeTitle: String {
        let seconds = Int(model.effectiveSnoozeInterval)
        return seconds >= 60 ? String(localized: "\(seconds / 60) 分钟后") : String(localized: "\(seconds) 秒后")
    }
}

/// 休息完成：番茄仔弹出来 + 一句话
private struct CelebrationContent: View {
    var todayCount: Int
    var unlocked: [Achievement]
    var isSnapshot = false
    @State private var popped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            TomatoAvatar(size: 84)
                .scaleEffect(reduceMotion || isSnapshot || popped ? 1 : 0.3)
                .rotationEffect(.degrees(reduceMotion || isSnapshot || popped ? 0 : -25))
            Text("休息完成！")
                .font(Theme.font(22, .bold))
                .foregroundStyle(Theme.ink)
            Text("今天第 \(todayCount) 个番茄")
                .font(Theme.font(13, .medium))
                .foregroundStyle(Theme.tomato)
            if let achievement = unlocked.last {
                Text("解锁成就：\(achievement.title)")
                    .font(Theme.font(12, .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Theme.leafFill))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if reduceMotion || isSnapshot {
                popped = true
            } else {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.5)) { popped = true }
            }
        }
    }
}

/// 与图标呼应的白色波点底纹
struct PolkaDots: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 26
            var row = 0
            var y: CGFloat = 12
            while y < size.height {
                var x: CGFloat = row.isMultiple(of: 2) ? 12 : 12 + spacing / 2
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(Theme.dot))
                    x += spacing
                }
                y += spacing
                row += 1
            }
        }
        // 静止 Canvas 会复用绘制结果，外观变化时单独重建底纹，不重启角色动作或倒计时。
        .id(colorScheme)
        .background(LinearGradient(colors: [Theme.cream, Theme.creamDeep], startPoint: .top, endPoint: .bottom))
    }
}
