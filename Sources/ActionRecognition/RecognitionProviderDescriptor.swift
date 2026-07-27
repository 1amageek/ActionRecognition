public struct RecognitionProviderDescriptor: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case ruleBased
        case modelBacked
        case hybrid
    }

    public let identifier: String
    public let revision: UInt64
    public let kind: Kind
    public let capabilities: RecognitionCapabilitySet

    public init(
        identifier: String,
        revision: UInt64,
        kind: Kind,
        capabilities: RecognitionCapabilitySet
    ) throws(ActionRecognitionError) {
        guard !identifier.isEmpty else { throw .invalidSemanticIdentifier }
        self.identifier = identifier
        self.revision = revision
        self.kind = kind
        self.capabilities = capabilities
    }
}
