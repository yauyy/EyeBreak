import AppKit
import Combine

/// 提醒音的可选项，都是系统自带声音，无需额外音频文件
enum ReminderSound: String, CaseIterable, Identifiable {
    case off
    case glass
    case purr
    case pop
    case tink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return String(localized: "关闭")
        case .glass: return String(localized: "清脆")
        case .purr: return String(localized: "轻柔")
        case .pop: return String(localized: "啵")
        case .tink: return String(localized: "叮")
        }
    }

    /// 系统声音名；关闭时为 nil
    var systemName: String? {
        switch self {
        case .off: return nil
        case .glass: return "Glass"
        case .purr: return "Purr"
        case .pop: return "Pop"
        case .tink: return "Tink"
        }
    }
}

@MainActor
protocol ReminderAudio: AnyObject {
    func play() -> Bool
    func stop() -> Bool
}

extension NSSound: ReminderAudio {}

/// 提醒与休息完成的提示音。提醒本身由常驻悬浮面板承担，不发送系统通知，
/// 因此 App 不需要申请通知权限。
@MainActor
final class ReminderSounds: ObservableObject, ReminderDelivering {
    /// 提醒音；选择「关闭」时，提醒和休息完成都不出声
    @Published var choice: ReminderSound {
        didSet {
            if choice == .off {
                cancelPendingReminders()
                _ = chainSound?.stop()
                chainSound = nil
            }
            onChoiceChanged?(choice)
        }
    }
    var onChoiceChanged: ((ReminderSound) -> Void)?

    private var sound: (any ReminderAudio)?
    private var chainSound: (any ReminderAudio)?
    private let makeSound: (String) -> (any ReminderAudio)?

    init(
        choice: ReminderSound = .glass,
        // named: 会缓存同名声音。即使两类提醒选择同一个音效也要有独立的播放实例。
        makeSound: @escaping (String) -> (any ReminderAudio)? = { NSSound(named: $0)?.copy() as? NSSound }
    ) {
        self.choice = choice
        self.makeSound = makeSound
    }

    func deliverReminder(restDuration: TimeInterval) {
        guard let name = choice.systemName else { return }
        sound = play(name, replacing: sound)
    }

    func deliverChainReminder() {
        guard let name = choice.systemName else { return }
        chainSound = play(name, replacing: chainSound)
    }

    func cancelPendingReminders() {
        _ = sound?.stop()
        sound = nil
    }

    func playBreakComplete() {
        guard choice != .off else { return }
        sound = play("Hero", replacing: sound)
    }

    /// 在设置里切换时试听
    func preview(_ option: ReminderSound) {
        guard let name = option.systemName else {
            cancelPendingReminders()
            return
        }
        sound = play(name, replacing: sound)
    }

    /// 失败时退回系统提示音，不影响后续流程
    private func play(_ name: String, replacing previous: (any ReminderAudio)?) -> (any ReminderAudio)? {
        _ = previous?.stop()
        let next = makeSound(name)
        if next?.play() != true {
            NSSound.beep()
        }
        return next
    }
}
