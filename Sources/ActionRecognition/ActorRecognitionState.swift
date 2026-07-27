struct ActorRecognitionState: Sendable {
    var window: BoundedTemporalWindow
    var swipeRecognizer: HorizontalSwipeRecognizer
    var pointingRecognizer: PointingRecognizer
    var rotaryRecognizer: RotaryManipulationRecognizer
    var cancelRecognizer: ExplicitCancelPoseRecognizer

    init(
        budget: RecognitionBudgetProfile,
        configuration: ReferenceRecognizerConfiguration
    ) {
        window = BoundedTemporalWindow(capacity: budget.maximumSamplesPerActor)
        swipeRecognizer = HorizontalSwipeRecognizer(
            budget: budget,
            profile: configuration.swipe
        )
        pointingRecognizer = PointingRecognizer(
            budget: budget,
            configuration: configuration
        )
        rotaryRecognizer = RotaryManipulationRecognizer(
            budget: budget,
            configuration: configuration
        )
        cancelRecognizer = ExplicitCancelPoseRecognizer(
            budget: budget,
            configuration: configuration
        )
    }
}
