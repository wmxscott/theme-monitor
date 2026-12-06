import Foundation
import Testing

@testable import ThemeMonitorCore

@Suite @MainActor struct AppearanceMonitorTests {
    @Test func reportsTheInitialAppearanceOnStart() throws {
        let scratch = try ScratchDefaults()
        scratch.defaults.set("Dark", forKey: Appearance.interfaceStyleKey)
        var reported: [Appearance] = []
        let monitor = AppearanceMonitor(defaults: scratch.defaults) { reported.append($0) }

        monitor.start()
        defer { monitor.stop() }

        #expect(reported == [.dark])
    }

    @Test func reportsEachChangeThroughKVO() throws {
        let scratch = try ScratchDefaults()
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)
        var reported: [Appearance] = []
        let monitor = AppearanceMonitor(defaults: scratch.defaults) { reported.append($0) }

        monitor.start()
        defer { monitor.stop() }
        scratch.defaults.set("Dark", forKey: Appearance.interfaceStyleKey)
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)

        #expect(reported == [.light, .dark, .light])
        #expect(monitor.current == .light)
    }

    @Test func ignoresWritesThatDoNotChangeTheAppearance() throws {
        let scratch = try ScratchDefaults()
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)
        var reported: [Appearance] = []
        let monitor = AppearanceMonitor(defaults: scratch.defaults) { reported.append($0) }

        monitor.start()
        defer { monitor.stop() }
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)
        scratch.defaults.set("Anything", forKey: Appearance.interfaceStyleKey)

        #expect(reported == [.light])
    }

    @Test func pollingCatchesAChangeKVOMissed() throws {
        let scratch = try ScratchDefaults()
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)
        var reported: [Appearance] = []
        let monitor = AppearanceMonitor(
            defaults: scratch.defaults, pollInterval: 0.05, notificationCenter: NotificationCenter(),
            observesKeyValue: false
        ) { reported.append($0) }

        monitor.start()
        defer { monitor.stop() }
        scratch.defaults.set("Dark", forKey: Appearance.interfaceStyleKey)
        #expect(reported == [.light])

        spinMainRunLoop(until: { reported.count == 2 })
        #expect(reported == [.light, .dark])
    }

    @Test func themeChangedNotificationTriggersARefresh() throws {
        let scratch = try ScratchDefaults()
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)
        let center = NotificationCenter()
        var reported: [Appearance] = []
        let monitor = AppearanceMonitor(
            defaults: scratch.defaults, pollInterval: 3600, notificationCenter: center, observesKeyValue: false
        ) { reported.append($0) }

        monitor.start()
        defer { monitor.stop() }
        scratch.defaults.set("Dark", forKey: Appearance.interfaceStyleKey)
        #expect(reported == [.light])

        center.post(name: AppearanceMonitor.themeChangedNotification, object: nil)
        #expect(reported == [.light, .dark])
    }

    @Test func reportsAChangeOnceWhenEverySourceNoticesIt() throws {
        let scratch = try ScratchDefaults()
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)
        let center = NotificationCenter()
        var reported: [Appearance] = []
        let monitor = AppearanceMonitor(
            defaults: scratch.defaults, pollInterval: 0.05, notificationCenter: center, observesKeyValue: true
        ) { reported.append($0) }

        monitor.start()
        defer { monitor.stop() }
        scratch.defaults.set("Dark", forKey: Appearance.interfaceStyleKey)
        center.post(name: AppearanceMonitor.themeChangedNotification, object: nil)
        spinMainRunLoop(for: 0.3)

        #expect(reported == [.light, .dark])
    }

    @Test func stopsReportingAfterStop() throws {
        let scratch = try ScratchDefaults()
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)
        let center = NotificationCenter()
        var reported: [Appearance] = []
        let monitor = AppearanceMonitor(
            defaults: scratch.defaults, pollInterval: 0.05, notificationCenter: center, observesKeyValue: true
        ) { reported.append($0) }

        monitor.start()
        monitor.stop()
        scratch.defaults.set("Dark", forKey: Appearance.interfaceStyleKey)
        center.post(name: AppearanceMonitor.themeChangedNotification, object: nil)
        spinMainRunLoop(for: 0.3)

        #expect(reported == [.light])
    }

    @Test func startAndStopAreIdempotent() throws {
        let scratch = try ScratchDefaults()
        scratch.defaults.set("Light", forKey: Appearance.interfaceStyleKey)
        var reported: [Appearance] = []
        let monitor = AppearanceMonitor(defaults: scratch.defaults) { reported.append($0) }

        monitor.start()
        monitor.start()
        monitor.stop()
        monitor.stop()

        #expect(reported == [.light])
    }
}

@MainActor
private func spinMainRunLoop(for duration: TimeInterval) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
}

@MainActor
private func spinMainRunLoop(until done: () -> Bool, timeout: TimeInterval = 5) {
    let deadline = Date(timeIntervalSinceNow: timeout)
    while !done() && Date() < deadline {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }
}
