import OpenVision

public struct RecognitionUpdate: Sendable, Hashable {
    public let frameID: VisionFrameID
    public let timestamp: VisionTimestamp
    public let associations: [ActorAssociation]
    public let decisions: [RecognitionDecision]

    public init(
        frameID: VisionFrameID,
        timestamp: VisionTimestamp,
        associations: [ActorAssociation],
        decisions: [RecognitionDecision]
    ) {
        self.frameID = frameID
        self.timestamp = timestamp
        self.associations = associations
        self.decisions = decisions
    }
}
