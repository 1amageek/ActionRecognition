import OpenVision

public struct ActionObservation: Sendable, Hashable {
    public let actorID: ActorID
    public let identifier: ActionIdentifier
    public let phase: GesturePhase
    public let confidence: Float
    public let startTimestamp: VisionTimestamp
    public let latestTimestamp: VisionTimestamp
    public let provenance: VisionObservationProvenance
    public let recognizerRevision: UInt64

    public init(
        actorID: ActorID,
        identifier: ActionIdentifier,
        phase: GesturePhase,
        confidence: Float,
        startTimestamp: VisionTimestamp,
        latestTimestamp: VisionTimestamp,
        provenance: VisionObservationProvenance,
        recognizerRevision: UInt64
    ) throws(ActionRecognitionError) {
        guard confidence.isFinite, (0 ... 1).contains(confidence) else {
            throw .invalidConfidence(confidence)
        }
        guard startTimestamp.clockDomain == latestTimestamp.clockDomain else {
            throw .incompatibleObservationClockDomains
        }
        guard latestTimestamp.time >= startTimestamp.time else {
            throw .invalidObservationTimeRange
        }
        guard provenance.timestamp == latestTimestamp else {
            throw .incompatibleObservationProvenance
        }
        self.actorID = actorID
        self.identifier = identifier
        self.phase = phase
        self.confidence = confidence
        self.startTimestamp = startTimestamp
        self.latestTimestamp = latestTimestamp
        self.provenance = provenance
        self.recognizerRevision = recognizerRevision
    }
}
