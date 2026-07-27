public struct ActionIdentifier: Sendable, Hashable {
    public let rawValue: String

    public init(_ rawValue: String) throws(ActionRecognitionError) {
        guard !rawValue.isEmpty else { throw .invalidSemanticIdentifier }
        self.rawValue = rawValue
    }
}
