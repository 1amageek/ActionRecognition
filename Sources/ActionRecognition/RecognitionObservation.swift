public enum RecognitionObservation: Sendable, Hashable {
    case pose(PoseObservation)
    case action(ActionObservation)
    case gesture(GestureObservation)
    case pointing(PointingObservation)

    public var actorID: ActorID {
        switch self {
        case .pose(let observation):
            observation.actorID
        case .action(let observation):
            observation.actorID
        case .gesture(let observation):
            observation.actorID
        case .pointing(let observation):
            observation.actorID
        }
    }

    public var confidence: Float {
        switch self {
        case .pose(let observation):
            observation.confidence
        case .action(let observation):
            observation.confidence
        case .gesture(let observation):
            observation.confidence
        case .pointing(let observation):
            observation.confidence
        }
    }
}
