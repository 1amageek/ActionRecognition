import OpenVision

public struct PoseObservation: Sendable, Hashable {
    public let actorID: ActorID
    public let identifier: PoseIdentifier
    public let confidence: Float
    public let timestamp: VisionTimestamp
    public let provenance: VisionObservationProvenance
    public let recognizerRevision: UInt64

    public init(
        actorID: ActorID,
        identifier: PoseIdentifier,
        confidence: Float,
        timestamp: VisionTimestamp,
        provenance: VisionObservationProvenance,
        recognizerRevision: UInt64
    ) throws(ActionRecognitionError) {
        guard confidence.isFinite, (0 ... 1).contains(confidence) else {
            throw .invalidConfidence(confidence)
        }
        guard provenance.timestamp == timestamp else {
            throw .incompatibleObservationProvenance
        }
        self.actorID = actorID
        self.identifier = identifier
        self.confidence = confidence
        self.timestamp = timestamp
        self.provenance = provenance
        self.recognizerRevision = recognizerRevision
    }
}
