import OpenVision

struct ExplicitCancelPoseRecognizer: Sendable {
    private struct Holding: Sendable {
        let startTimestamp: VisionTimestamp
        var sampleCount: Int
        var confidence: Float
        var latestTimestampSeconds: Double
    }

    private enum State: Sendable {
        case idle
        case holding(Holding)
        case emittedUntilReleased
    }

    private var state: State = .idle
    private let budget: RecognitionBudgetProfile
    private let configuration: ReferenceRecognizerConfiguration

    init(
        budget: RecognitionBudgetProfile,
        configuration: ReferenceRecognizerConfiguration
    ) {
        self.budget = budget
        self.configuration = configuration
    }

    mutating func process(
        sample: RecognitionFrameSample,
        actorID: ActorID,
        nextCorrelationID: () -> GestureCorrelationID
    ) throws(ActionRecognitionError) -> GestureObservation? {
        guard let confidence = cancelPoseConfidence(sample) else {
            state = .idle
            return nil
        }
        switch state {
        case .idle:
            state = .holding(
                Holding(
                    startTimestamp: sample.timestamp,
                    sampleCount: 1,
                    confidence: confidence,
                    latestTimestampSeconds: sample.timestamp.time.seconds
                )
            )
            return nil
        case .holding(var holding):
            let inputGap = sample.timestamp.time.seconds
                - holding.latestTimestampSeconds
            guard inputGap <= budget.maximumInputGapSeconds else {
                state = .holding(
                    Holding(
                        startTimestamp: sample.timestamp,
                        sampleCount: 1,
                        confidence: confidence,
                        latestTimestampSeconds: sample.timestamp.time.seconds
                    )
                )
                return nil
            }
            holding.sampleCount += 1
            holding.confidence = min(holding.confidence, confidence)
            holding.latestTimestampSeconds = sample.timestamp.time.seconds
            guard holding.sampleCount >= configuration.minimumCancelHoldSamples else {
                state = .holding(holding)
                return nil
            }
            state = .emittedUntilReleased
            return try GestureObservation(
                actorID: actorID,
                identifier: .cancel,
                phase: .ended,
                confidence: holding.confidence,
                parameters: .cancel(reason: .explicitPose),
                startTimestamp: holding.startTimestamp,
                latestTimestamp: sample.timestamp,
                correlationID: nextCorrelationID(),
                recognizerRevision: 1
            )
        case .emittedUntilReleased:
            return nil
        }
    }

    mutating func reset() {
        state = .idle
    }

    private func cancelPoseConfidence(
        _ sample: RecognitionFrameSample
    ) -> Float? {
        guard let left = sample.leftArm, let right = sample.rightArm else {
            return nil
        }
        let leftToOpposite = squaredDistance(
            left.wrist.location,
            right.shoulder.location
        )
        let rightToOpposite = squaredDistance(
            right.wrist.location,
            left.shoulder.location
        )
        let maximumDistance =
            configuration.maximumCancelWristToOppositeShoulderDistance
        guard leftToOpposite <= maximumDistance * maximumDistance,
              rightToOpposite <= maximumDistance * maximumDistance else {
            return nil
        }
        return min(left.confidence, right.confidence)
    }

    private func squaredDistance(
        _ first: NormalizedPoint,
        _ second: NormalizedPoint
    ) -> Float {
        let x = first.x - second.x
        let y = first.y - second.y
        return x * x + y * y
    }
}
