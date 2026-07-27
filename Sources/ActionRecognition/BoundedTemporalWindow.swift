import OpenCoreMedia
import OpenVision

struct BoundedTemporalWindow: Sendable {
    private var storage: ContiguousArray<CompactPoseSample?>
    private var nextIndex = 0
    private(set) var count = 0

    let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
        storage = ContiguousArray(repeating: nil, count: capacity)
    }

    mutating func append(_ sample: CompactPoseSample) {
        storage[nextIndex] = sample
        nextIndex = (nextIndex + 1) % capacity
        count = min(count + 1, capacity)
    }

    mutating func removeSamples(
        olderThan minimumTimestampSeconds: Double
    ) {
        while let oldest, oldest.timestamp.time.seconds < minimumTimestampSeconds {
            let oldestIndex = (nextIndex - count + capacity) % capacity
            storage[oldestIndex] = nil
            count -= 1
        }
    }

    var oldest: CompactPoseSample? {
        guard count > 0 else { return nil }
        let index = (nextIndex - count + capacity) % capacity
        return storage[index]
    }

    var latest: CompactPoseSample? {
        guard count > 0 else { return nil }
        let index = (nextIndex - 1 + capacity) % capacity
        return storage[index]
    }
}
