public enum RecognitionDecision: Sendable, Hashable {
    case noMatch(actorID: ActorID)
    case recognized(GestureObservation)
    case ambiguous(actorID: ActorID, candidates: [GestureObservation])
}
