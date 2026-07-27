public struct RecognitionSessionDiagnostics: Sendable, Hashable {
    public let actorCount: Int
    public let retainedSampleCount: Int
    public let maximumRetainedSampleCount: Int
    public let estimatedRetainedFeatureBytes: Int

    public init(
        actorCount: Int,
        retainedSampleCount: Int,
        maximumRetainedSampleCount: Int,
        estimatedRetainedFeatureBytes: Int
    ) {
        self.actorCount = actorCount
        self.retainedSampleCount = retainedSampleCount
        self.maximumRetainedSampleCount = maximumRetainedSampleCount
        self.estimatedRetainedFeatureBytes = estimatedRetainedFeatureBytes
    }
}
