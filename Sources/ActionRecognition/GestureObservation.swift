import OpenVision

public struct GestureObservation: Sendable, Hashable {
    public let actorID: ActorID
    public let identifier: GestureIdentifier
    public let phase: GesturePhase
    public let confidence: Float
    public let parameters: GestureParameters
    public let startTimestamp: VisionTimestamp
    public let latestTimestamp: VisionTimestamp
    public let correlationID: GestureCorrelationID
    public let recognizerRevision: UInt64

    public init(
        actorID: ActorID,
        identifier: GestureIdentifier,
        phase: GesturePhase,
        confidence: Float,
        parameters: GestureParameters,
        startTimestamp: VisionTimestamp,
        latestTimestamp: VisionTimestamp,
        correlationID: GestureCorrelationID,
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
        guard parameters.isValid else {
            throw .invalidGestureParameters
        }
        self.actorID = actorID
        self.identifier = identifier
        self.phase = phase
        self.confidence = confidence
        self.parameters = parameters
        self.startTimestamp = startTimestamp
        self.latestTimestamp = latestTimestamp
        self.correlationID = correlationID
        self.recognizerRevision = recognizerRevision
    }
}

private extension GestureParameters {
    var isValid: Bool {
        switch self {
        case .horizontalSwipe(_, let displacement, let velocity):
            displacement.isFinite && displacement >= 0 &&
                velocity.isFinite && velocity >= 0
        case .rotaryManipulation(_, let angularDelta, let angularVelocity):
            angularDelta.isFinite && angularDelta >= 0 &&
                angularVelocity.isFinite && angularVelocity >= 0
        case .cancel:
            true
        }
    }
}
