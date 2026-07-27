public struct GestureCorrelationID: Sendable, Hashable {
    public let sessionID: RecognitionSessionID
    public let sequence: UInt64

    public init(sessionID: RecognitionSessionID, sequence: UInt64) {
        self.sessionID = sessionID
        self.sequence = sequence
    }
}
