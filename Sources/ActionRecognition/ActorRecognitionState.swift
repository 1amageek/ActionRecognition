struct ActorRecognitionState: Sendable {
    var window: BoundedTemporalWindow
    var swipeRecognizer: HorizontalSwipeRecognizer

    init(budget: RecognitionBudgetProfile) {
        window = BoundedTemporalWindow(capacity: budget.maximumSamplesPerActor)
        swipeRecognizer = HorizontalSwipeRecognizer(budget: budget)
    }
}
