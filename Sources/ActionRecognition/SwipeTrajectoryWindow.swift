import OpenVision

/// Fixed-capacity ordered window of wrist positions.
///
/// Unlike `BoundedTemporalWindow`, this exposes indexed oldest-to-newest access
/// because the swipe model is a scan over the whole window rather than a
/// comparison against a remembered anchor. Storage is allocated once at
/// construction and reused; appending past capacity overwrites the oldest slot.
struct SwipeTrajectoryWindow: Sendable {
    private var storage: ContiguousArray<SwipeTrajectorySample?>
    private var headIndex = 0
    private(set) var count = 0

    let capacity: Int

    init(capacity: Int) {
        self.capacity = max(capacity, 1)
        storage = ContiguousArray(repeating: nil, count: self.capacity)
    }

    /// Oldest-to-newest access. Slots at or beyond `count` are never
    /// initialized, so callers must bound their own iteration by `count`.
    subscript(index: Int) -> SwipeTrajectorySample {
        guard let sample = storage[(headIndex + index) % capacity] else {
            preconditionFailure(
                "SwipeTrajectoryWindow read beyond count at index \(index)"
            )
        }
        return sample
    }

    var latest: SwipeTrajectorySample? {
        count > 0 ? self[count - 1] : nil
    }

    var oldest: SwipeTrajectorySample? {
        count > 0 ? self[0] : nil
    }

    mutating func append(_ sample: SwipeTrajectorySample) {
        if count == capacity {
            storage[headIndex] = sample
            headIndex = (headIndex + 1) % capacity
        } else {
            storage[(headIndex + count) % capacity] = sample
            count += 1
        }
    }

    mutating func removeSamples(before minimumTimeSeconds: Double) {
        while count > 0, self[0].timeSeconds < minimumTimeSeconds {
            storage[headIndex] = nil
            headIndex = (headIndex + 1) % capacity
            count -= 1
        }
    }

    mutating func removeAll() {
        for index in storage.indices {
            storage[index] = nil
        }
        headIndex = 0
        count = 0
    }
}
