public struct GestureIdentifier: Sendable, Hashable {
    public let rawValue: String

    public init(_ rawValue: String) throws(ActionRecognitionError) {
        guard !rawValue.isEmpty else {
            throw .invalidSemanticIdentifier
        }
        self.rawValue = rawValue
    }

    private init(validatedRawValue: String) {
        rawValue = validatedRawValue
    }

    public static let horizontalSwipe = GestureIdentifier(
        validatedRawValue: "horizontalSwipe"
    )
}
