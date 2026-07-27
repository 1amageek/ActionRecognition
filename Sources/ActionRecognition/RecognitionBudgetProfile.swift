public struct RecognitionBudgetProfile: Sendable, Hashable {
    public let minimumPrecision: Double
    public let minimumRecall: Double
    public let maximumFalsePositiveRate: Double
    public let maximumRecognitionLatencyMilliseconds: Double
    public let maximumActors: Int
    public let maximumHistoryDurationSeconds: Double
    public let maximumSamplesPerActor: Int
    public let maximumFeatureBytesPerActor: Int
    public let maximumAllocationsPerFrame: Int
    public let minimumJointConfidence: Float
    public let minimumHorizontalDisplacement: Float
    public let maximumVerticalDrift: Float
    public let maximumGestureDurationSeconds: Double
    public let maximumInputGapSeconds: Double
    public let confirmationSampleCount: Int
    public let cooldownSeconds: Double

    public init(
        minimumPrecision: Double,
        minimumRecall: Double,
        maximumFalsePositiveRate: Double,
        maximumRecognitionLatencyMilliseconds: Double,
        maximumActors: Int,
        maximumHistoryDurationSeconds: Double,
        maximumSamplesPerActor: Int,
        maximumFeatureBytesPerActor: Int,
        maximumAllocationsPerFrame: Int,
        minimumJointConfidence: Float,
        minimumHorizontalDisplacement: Float,
        maximumVerticalDrift: Float,
        maximumGestureDurationSeconds: Double,
        maximumInputGapSeconds: Double,
        confirmationSampleCount: Int,
        cooldownSeconds: Double
    ) throws(ActionRecognitionError) {
        let rates = [minimumPrecision, minimumRecall, maximumFalsePositiveRate]
        guard rates.allSatisfy({ $0.isFinite && (0 ... 1).contains($0) }) else {
            throw .invalidBudget(.qualityRate)
        }
        guard maximumRecognitionLatencyMilliseconds.isFinite,
              maximumRecognitionLatencyMilliseconds > 0 else {
            throw .invalidBudget(.latency)
        }
        guard maximumActors > 0 else {
            throw .invalidBudget(.actorCount)
        }
        guard maximumHistoryDurationSeconds.isFinite,
              maximumHistoryDurationSeconds > 0,
              maximumSamplesPerActor > 1 else {
            throw .invalidBudget(.history)
        }
        guard maximumFeatureBytesPerActor > 0,
              maximumAllocationsPerFrame >= 0 else {
            throw .invalidBudget(.memory)
        }
        guard minimumJointConfidence.isFinite,
              (0 ... 1).contains(minimumJointConfidence),
              minimumHorizontalDisplacement.isFinite,
              minimumHorizontalDisplacement > 0,
              minimumHorizontalDisplacement <= 1,
              maximumVerticalDrift.isFinite,
              maximumVerticalDrift >= 0,
              maximumVerticalDrift <= 1 else {
            throw .invalidBudget(.gestureGeometry)
        }
        guard maximumGestureDurationSeconds.isFinite,
              maximumGestureDurationSeconds > 0,
              maximumInputGapSeconds.isFinite,
              maximumInputGapSeconds > 0,
              maximumInputGapSeconds <= maximumGestureDurationSeconds,
              confirmationSampleCount > 0,
              cooldownSeconds.isFinite,
              cooldownSeconds >= 0 else {
            throw .invalidBudget(.gestureTiming)
        }
        self.minimumPrecision = minimumPrecision
        self.minimumRecall = minimumRecall
        self.maximumFalsePositiveRate = maximumFalsePositiveRate
        self.maximumRecognitionLatencyMilliseconds = maximumRecognitionLatencyMilliseconds
        self.maximumActors = maximumActors
        self.maximumHistoryDurationSeconds = maximumHistoryDurationSeconds
        self.maximumSamplesPerActor = maximumSamplesPerActor
        self.maximumFeatureBytesPerActor = maximumFeatureBytesPerActor
        self.maximumAllocationsPerFrame = maximumAllocationsPerFrame
        self.minimumJointConfidence = minimumJointConfidence
        self.minimumHorizontalDisplacement = minimumHorizontalDisplacement
        self.maximumVerticalDrift = maximumVerticalDrift
        self.maximumGestureDurationSeconds = maximumGestureDurationSeconds
        self.maximumInputGapSeconds = maximumInputGapSeconds
        self.confirmationSampleCount = confirmationSampleCount
        self.cooldownSeconds = cooldownSeconds
    }

    public static func lumeProofV1() throws(ActionRecognitionError) -> Self {
        try Self(
            minimumPrecision: 0.95,
            minimumRecall: 0.80,
            maximumFalsePositiveRate: 0.001,
            maximumRecognitionLatencyMilliseconds: 12,
            maximumActors: 4,
            maximumHistoryDurationSeconds: 2,
            maximumSamplesPerActor: 64,
            maximumFeatureBytesPerActor: 8_192,
            maximumAllocationsPerFrame: 1,
            minimumJointConfidence: 0.20,
            minimumHorizontalDisplacement: 0.08,
            maximumVerticalDrift: 0.12,
            maximumGestureDurationSeconds: 1.5,
            maximumInputGapSeconds: 0.25,
            confirmationSampleCount: 2,
            cooldownSeconds: 0.35
        )
    }
}
