public protocol ActionRecognitionProvider: Sendable {
    var descriptor: RecognitionProviderDescriptor { get }

    func makeSession(
        id: RecognitionSessionID,
        budget: RecognitionBudgetProfile
    ) async throws(ActionRecognitionError)
        -> any ActionRecognitionProviderSession

    func shutdown() async
}
