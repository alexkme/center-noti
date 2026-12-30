import Foundation

public final class SnoozeScheduler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.centernoti.snooze.scheduler", qos: .userInitiated)
    private var entries: [String: SnoozedNotification] = [:]
    private var timers: [String: DispatchSourceTimer] = [:]
    private let onFire: @Sendable (SnoozedNotification) -> Void

    public init(onFire: @escaping @Sendable (SnoozedNotification) -> Void) {
        self.onFire = onFire
    }

    deinit {
        cancelAll()
    }

    @discardableResult
    public func schedule(item: NotificationItem, minutes: Int, now: Date = Date()) -> SnoozedNotification {
        let clampedMinutes = max(1, min(minutes, 120))
        let delay = TimeInterval(clampedMinutes * 60)
        return schedule(item: item, delaySeconds: delay, displayMinutes: clampedMinutes, now: now)
    }

    @discardableResult
    public func schedule(item: NotificationItem, delaySeconds: TimeInterval, displayMinutes: Int, now: Date = Date()) -> SnoozedNotification {
        let safeDelay = max(0.05, delaySeconds)
        let entry = SnoozedNotification(
            item: item,
            fireAt: now.addingTimeInterval(safeDelay),
            snoozeMinutes: displayMinutes
        )

        queue.sync {
            entries[entry.id] = entry
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + safeDelay, leeway: .milliseconds(100))
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                let fired = self.entries.removeValue(forKey: entry.id)
                self.timers.removeValue(forKey: entry.id)?.cancel()
                if let fired {
                    self.onFire(fired)
                }
            }
            timers[entry.id] = timer
            timer.resume()
        }

        return entry
    }

    public func cancel(id: String) {
        queue.sync {
            entries.removeValue(forKey: id)
            timers.removeValue(forKey: id)?.cancel()
        }
    }

    public func cancelAll() {
        queue.sync {
            entries.removeAll()
            for (_, timer) in timers {
                timer.cancel()
            }
            timers.removeAll()
        }
    }

    public func pending() -> [SnoozedNotification] {
        queue.sync {
            entries.values.sorted { $0.fireAt < $1.fireAt }
        }
    }
}
