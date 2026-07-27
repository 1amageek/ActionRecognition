import OpenVision

public protocol ActionRecognitionProviderSession: Sendable {
    var id: RecognitionSessionID { get }
    var budget: RecognitionBudgetProfile { get }

    func process(
        _ update: HumanBodyPoseTrackingUpdate
    ) async throws(ActionRecognitionError) -> RecognitionUpdate

    func diagnostics() async throws(ActionRecognitionError)
        -> RecognitionSessionDiagnostics

    func reset() async throws(ActionRecognitionError)
    func shutdown() async
}
