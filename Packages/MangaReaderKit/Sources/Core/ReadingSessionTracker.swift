import Foundation

public struct TrackingUpdateResult: Sendable, Equatable {
    public let progress: ReadingProgress
    public let emittedEvents: [ReadingEvent]

    public init(progress: ReadingProgress, emittedEvents: [ReadingEvent]) {
        self.progress = progress
        self.emittedEvents = emittedEvents
    }
}

/// Enforces strict active-reading detection rules:
/// - Opening a volume emits `Opened` without starting active reading (`isStarted` remains false).
/// - Viewing the second page (`pageIndex >= 1`) sets `isStarted = true` and emits `ValidReadStarted`.
/// - Reaching the last page emits `Completed`.
public enum ReadingSessionTracker {
    public static func onVolumeOpened(
        volumeId: UUID,
        existingProgress: ReadingProgress?,
        totalPages: Int,
        at now: Date = Date(),
        deviceId: String = "local-device"
    ) -> TrackingUpdateResult {
        let base = existingProgress ?? ReadingProgress(
            volumeId: volumeId,
            lastPageIndex: 0,
            highestPageReached: 0,
            totalPages: totalPages,
            completionPercent: totalPages > 0 ? completionPercent(pageIndex: 0, totalPages: totalPages) : 0,
            isStarted: false,
            firstValidReadAtUtc: nil,
            lastReadAtUtc: nil,
            sync: SyncMetadata(updatedAtUtc: now, lastModifiedByDeviceId: deviceId)
        )

        let event = ReadingEvent(
            volumeId: volumeId,
            eventType: .opened,
            pageIndex: base.lastPageIndex,
            occurredAtUtc: now,
            deviceId: deviceId
        )

        return TrackingUpdateResult(progress: base, emittedEvents: [event])
    }

    public static func onPageViewed(
        volumeId: UUID,
        pageIndex: Int,
        totalPages: Int,
        currentProgress: ReadingProgress,
        at now: Date = Date(),
        deviceId: String = "local-device"
    ) -> TrackingUpdateResult {
        let safeTotal = max(totalPages, 1)
        let clampedIndex = min(max(pageIndex, 0), safeTotal - 1)

        var updated = currentProgress
        var events: [ReadingEvent] = []

        updated.totalPages = totalPages
        updated.lastPageIndex = clampedIndex
        updated.highestPageReached = max(updated.highestPageReached, clampedIndex)
        updated.completionPercent = completionPercent(pageIndex: updated.highestPageReached, totalPages: totalPages)
        updated.sync.updatedAtUtc = now
        updated.sync.lastModifiedByDeviceId = deviceId
        updated.sync.syncVersion += 1

        if clampedIndex >= 1 {
            if !updated.isStarted {
                updated.isStarted = true
                updated.firstValidReadAtUtc = now
                events.append(ReadingEvent(
                    volumeId: volumeId,
                    eventType: .validReadStarted,
                    pageIndex: clampedIndex,
                    occurredAtUtc: now,
                    deviceId: deviceId
                ))
            }
            updated.lastReadAtUtc = now
        }

        events.append(ReadingEvent(
            volumeId: volumeId,
            eventType: .pageChanged,
            pageIndex: clampedIndex,
            occurredAtUtc: now,
            deviceId: deviceId
        ))

        if totalPages > 0 && clampedIndex >= totalPages - 1 {
            events.append(ReadingEvent(
                volumeId: volumeId,
                eventType: .completed,
                pageIndex: clampedIndex,
                occurredAtUtc: now,
                deviceId: deviceId
            ))
        }

        return TrackingUpdateResult(progress: updated, emittedEvents: events)
    }

    public static func completionPercent(pageIndex: Int, totalPages: Int) -> Double {
        guard totalPages > 0 else { return 0 }
        let humanPage = min(max(pageIndex + 1, 0), totalPages)
        return (Double(humanPage) / Double(totalPages)) * 100.0
    }
}
