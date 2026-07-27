import OpenVision

public enum PointingEvidenceKind: Sendable, Hashable {
    case arm
    case indexFinger
}

public struct PointingObservation: Sendable, Hashable {
    public enum Handedness: Sendable, Hashable {
        case left
        case right
    }

    public let actorID: ActorID
    public let origin: NormalizedPoint
    public let direction: NormalizedDirection2D
    public let handedness: Handedness
    public let evidenceKind: PointingEvidenceKind
    public let confidence: Float
    public let angularUncertaintyRadians: Float
    public let startTimestamp: VisionTimestamp
    public let latestTimestamp: VisionTimestamp
    public let provenance: VisionObservationProvenance
    public let recognizerRevision: UInt64

    public init(
        actorID: ActorID,
        origin: NormalizedPoint,
        direction: NormalizedDirection2D,
        handedness: Handedness,
        evidenceKind: PointingEvidenceKind,
        confidence: Float,
        angularUncertaintyRadians: Float,
        startTimestamp: VisionTimestamp,
        latestTimestamp: VisionTimestamp,
        provenance: VisionObservationProvenance,
        recognizerRevision: UInt64
    ) throws(ActionRecognitionError) {
        guard confidence.isFinite, (0 ... 1).contains(confidence) else {
            throw .invalidConfidence(confidence)
        }
        guard angularUncertaintyRadians.isFinite,
              angularUncertaintyRadians >= 0 else {
            throw .invalidDirection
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
        self.origin = origin
        self.direction = direction
        self.handedness = handedness
        self.evidenceKind = evidenceKind
        self.confidence = confidence
        self.angularUncertaintyRadians = angularUncertaintyRadians
        self.startTimestamp = startTimestamp
        self.latestTimestamp = latestTimestamp
        self.provenance = provenance
        self.recognizerRevision = recognizerRevision
    }
}
