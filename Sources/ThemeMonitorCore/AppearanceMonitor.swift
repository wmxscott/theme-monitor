import Foundation

/// Reports the current appearance once on `start()`, then again on every change.
///
/// Three independent sources trigger a re-read of `AppleInterfaceStyle`, and a
/// change is reported once whichever notices it first:
///
/// - key-value observing on the global defaults,
/// - the `AppleInterfaceThemeChangedNotification` distributed notification,
/// - a timer on the main run loop that re-reads the value every `pollInterval` seconds.
///
/// Key-value observing of another process's defaults domain relies on cfprefsd
/// and can stop silently in a long-running process, so it is not trusted alone.
/// `NSApp.effectiveAppearance` is not used: it stops updating for non-GUI
/// processes on macOS 26 and later.
public final class AppearanceMonitor: NSObject {
    public static let themeChangedNotification = Notification.Name("AppleInterfaceThemeChangedNotification")

    public private(set) var current: Appearance

    private let defaults: UserDefaults
    private let pollInterval: TimeInterval
    private let notificationCenter: NotificationCenter
    private let observesKeyValue: Bool
    private let onChange: (Appearance) -> Void
    private var observing = false
    private var timer: Timer?

    public convenience init(
        defaults: UserDefaults = .global,
        pollInterval: TimeInterval = 5,
        onChange: @escaping (Appearance) -> Void
    ) {
        self.init(
            defaults: defaults,
            pollInterval: pollInterval,
            notificationCenter: DistributedNotificationCenter.default(),
            observesKeyValue: true,
            onChange: onChange
        )
    }

    init(
        defaults: UserDefaults,
        pollInterval: TimeInterval,
        notificationCenter: NotificationCenter,
        observesKeyValue: Bool,
        onChange: @escaping (Appearance) -> Void
    ) {
        self.defaults = defaults
        self.pollInterval = pollInterval
        self.notificationCenter = notificationCenter
        self.observesKeyValue = observesKeyValue
        self.onChange = onChange
        self.current = Appearance.current(in: defaults)
        super.init()
    }

    deinit {
        stop()
    }

    public func start() {
        guard !observing else { return }
        observing = true
        current = Appearance.current(in: defaults)
        onChange(current)
        if observesKeyValue {
            defaults.addObserver(self, forKeyPath: Appearance.interfaceStyleKey, options: [.new], context: nil)
        }
        notificationCenter.addObserver(
            self, selector: #selector(themeChanged(_:)), name: Self.themeChangedNotification, object: nil)
        let timer = Timer(
            timeInterval: pollInterval, target: PollTarget(self), selector: #selector(PollTarget.fire(_:)),
            userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        guard observing else { return }
        observing = false
        timer?.invalidate()
        timer = nil
        notificationCenter.removeObserver(self, name: Self.themeChangedNotification, object: nil)
        if observesKeyValue {
            defaults.removeObserver(self, forKeyPath: Appearance.interfaceStyleKey)
        }
    }

    override public func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard keyPath == Appearance.interfaceStyleKey else {
            super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
            return
        }
        refresh()
    }

    @objc private func themeChanged(_ notification: Notification) {
        refresh()
    }

    fileprivate func poll() {
        // A change KVO missed may also have left the in-process cache stale;
        // synchronizing re-reads the domain from cfprefsd.
        defaults.synchronize()
        refresh()
    }

    /// Re-reads the appearance and reports it only if it changed. Every source
    /// can fire for writes that leave the value the same, and several can fire
    /// for one change.
    func refresh() {
        let latest = Appearance.current(in: defaults)
        guard latest != current else { return }
        current = latest
        onChange(latest)
    }
}

/// Timers retain their target, so the timer holds this rather than the monitor.
private final class PollTarget: NSObject {
    weak var monitor: AppearanceMonitor?

    init(_ monitor: AppearanceMonitor) {
        self.monitor = monitor
    }

    @objc func fire(_ timer: Timer) {
        monitor?.poll()
    }
}
