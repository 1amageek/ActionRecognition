public enum RecognitionDecision: Sendable, Hashable {
    case noMatch(actorID: ActorID)
    case recognized(RecognitionObservation)
    case ambiguous(actorID: ActorID, candidates: [RecognitionObservation])
}
