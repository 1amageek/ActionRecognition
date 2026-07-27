import OpenVision

public struct ActorAssociation: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case created
        case continued
        case reassociated
    }

    public let actorID: ActorID
    public let trackID: VisionTrackID
    public let kind: Kind
    public let confidence: Float

    public init(
        actorID: ActorID,
        trackID: VisionTrackID,
        kind: Kind,
        confidence: Float
    ) {
        self.actorID = actorID
        self.trackID = trackID
        self.kind = kind
        self.confidence = confidence
    }
}
