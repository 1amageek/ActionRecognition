import OpenVision

/// One wrist position on the swipe trajectory, flattened to the fields the
/// excursion scan actually reads so the scan stays a linear pass over
/// contiguous storage.
struct SwipeTrajectorySample: Sendable, Hashable {
    let timestamp: VisionTimestamp
    let timeSeconds: Double
    let x: Float
    let y: Float
    let confidence: Float
    /// Shoulder span at this frame, in normalized image units. `nil` when
    /// either shoulder was below the confidence floor.
    let shoulderSpan: Float?

    init(
        timestamp: VisionTimestamp,
        wrist: CompactJointSample,
        shoulderSpan: Float?
    ) {
        self.timestamp = timestamp
        timeSeconds = timestamp.time.seconds
        x = wrist.location.x
        y = wrist.location.y
        confidence = wrist.confidence
        self.shoulderSpan = shoulderSpan
    }
}
