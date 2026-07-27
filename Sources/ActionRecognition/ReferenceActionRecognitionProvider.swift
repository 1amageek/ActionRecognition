public struct ReferenceActionRecognitionProvider:
    ActionRecognitionProvider,
    Sendable
{
    public let descriptor: RecognitionProviderDescriptor
    public let configuration: ReferenceRecognizerConfiguration
    private let lifecycle: ReferenceProviderLifecycle

    public init(
        configuration: ReferenceRecognizerConfiguration = .lumeProofV1
    ) {
        self.configuration = configuration
        descriptor = RecognitionProviderDescriptor.reference
        lifecycle = ReferenceProviderLifecycle()
    }

    public func makeSession(
        id: RecognitionSessionID,
        budget: RecognitionBudgetProfile
    ) async throws(ActionRecognitionError)
        -> any ActionRecognitionProviderSession {
        try await lifecycle.requireActive()
        return RecognitionSession(
            id: id,
            budget: budget,
            configuration: configuration
        )
    }

    public func shutdown() async {
        await lifecycle.shutdown()
    }
}

extension RecognitionSession: ActionRecognitionProviderSession {}

private extension RecognitionProviderDescriptor {
    static let reference = RecognitionProviderDescriptor(
        validatedIdentifier: "actionrecognition.reference",
        revision: 1,
        kind: .ruleBased,
        capabilities: RecognitionCapabilitySet.pointing
            .union(.horizontalSwipe)
            .union(.rotaryManipulation)
            .union(.explicitCancel)
    )

    init(
        validatedIdentifier: String,
        revision: UInt64,
        kind: Kind,
        capabilities: RecognitionCapabilitySet
    ) {
        identifier = validatedIdentifier
        self.revision = revision
        self.kind = kind
        self.capabilities = capabilities
    }
}
