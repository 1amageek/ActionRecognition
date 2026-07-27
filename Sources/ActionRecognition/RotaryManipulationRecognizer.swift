import OpenVision

enum RotaryRecognitionResult: Sendable {
    case noMatch
    case recognized(GestureObservation)
    case ambiguous(GestureObservation, GestureObservation)
}

private struct RotaryHandGeometry: Sendable {
    let center: NormalizedPoint
    let radius: Float
    let vectorX: Float
    let vectorY: Float
    let confidence: Float
}

struct RotaryManipulationRecognizer: Sendable {
    private var left: SingleHandRotaryRecognizer
    private var right: SingleHandRotaryRecognizer
    private let configuration: ReferenceRecognizerConfiguration

    init(
        budget: RecognitionBudgetProfile,
        configuration: ReferenceRecognizerConfiguration
    ) {
        left = SingleHandRotaryRecognizer(
            budget: budget,
            configuration: configuration
        )
        right = SingleHandRotaryRecognizer(
            budget: budget,
            configuration: configuration
        )
        self.configuration = configuration
    }

    mutating func process(
        sample: RecognitionFrameSample,
        actorID: ActorID,
        nextCorrelationID: () -> GestureCorrelationID
    ) throws(ActionRecognitionError) -> RotaryRecognitionResult {
        let leftObservation = try left.process(
            geometry: geometry(sample.leftHand),
            actorID: actorID,
            timestamp: sample.timestamp,
            nextCorrelationID: nextCorrelationID
        )
        let rightObservation = try right.process(
            geometry: geometry(sample.rightHand),
            actorID: actorID,
            timestamp: sample.timestamp,
            nextCorrelationID: nextCorrelationID
        )
        return result(left: leftObservation, right: rightObservation)
    }

    mutating func cancel(
        actorID: ActorID,
        timestamp: VisionTimestamp
    ) throws(ActionRecognitionError) -> RotaryRecognitionResult {
        let leftObservation = try left.cancel(
            actorID: actorID,
            timestamp: timestamp
        )
        let rightObservation = try right.cancel(
            actorID: actorID,
            timestamp: timestamp
        )
        return result(left: leftObservation, right: rightObservation)
    }

    var isActive: Bool {
        left.isActive || right.isActive
    }

    /// The stronger of the two hands' in-flight evidence, or `nil` when neither
    /// hand holds any.
    var inFlightEvidenceRatio: Float? {
        switch (left.inFlightEvidenceRatio, right.inFlightEvidenceRatio) {
        case (.some(let left), .some(let right)):
            max(left, right)
        case (.some(let left), nil):
            left
        case (nil, .some(let right)):
            right
        case (nil, nil):
            nil
        }
    }

    mutating func reset() {
        left.reset()
        right.reset()
    }

    private func geometry(_ hand: CompactHandSample?) -> RotaryHandGeometry? {
        guard let hand,
              let middle = hand.middleMetacarpophalangeal else {
            return nil
        }
        let vectorX = middle.location.x - hand.wrist.location.x
        let vectorY = middle.location.y - hand.wrist.location.y
        let radius = (vectorX * vectorX + vectorY * vectorY).squareRoot()
        guard radius >= configuration.minimumRotaryHandAxisLength else {
            return nil
        }
        return RotaryHandGeometry(
            center: hand.wrist.location,
            radius: radius,
            vectorX: vectorX / radius,
            vectorY: vectorY / radius,
            confidence: min(hand.wrist.confidence, middle.confidence)
        )
    }

    private func result(
        left: GestureObservation?,
        right: GestureObservation?
    ) -> RotaryRecognitionResult {
        switch (left, right) {
        case (.some(let left), .some(let right)):
            .ambiguous(left, right)
        case (.some(let left), nil):
            .recognized(left)
        case (nil, .some(let right)):
            .recognized(right)
        case (nil, nil):
            .noMatch
        }
    }
}

private struct SingleHandRotaryRecognizer: Sendable {
    private struct Candidate: Sendable {
        let startTimestamp: VisionTimestamp
        let initialCenter: NormalizedPoint
        let initialRadius: Float
        var previousVectorX: Float
        var previousVectorY: Float
        var accumulatedAngle: Float
        var latestTimestampSeconds: Double
        var confidence: Float
    }

    private struct Active: Sendable {
        let startTimestamp: VisionTimestamp
        let initialCenter: NormalizedPoint
        let initialRadius: Float
        let correlationID: GestureCorrelationID
        var previousVectorX: Float
        var previousVectorY: Float
        var accumulatedAngle: Float
        var stationarySampleCount: Int
        var latestTimestampSeconds: Double
        var confidence: Float
    }

    private enum State: Sendable {
        case idle
        case candidate(Candidate)
        case active(Active)
        case cooldown(untilSeconds: Double)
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
        geometry: RotaryHandGeometry?,
        actorID: ActorID,
        timestamp: VisionTimestamp,
        nextCorrelationID: () -> GestureCorrelationID
    ) throws(ActionRecognitionError) -> GestureObservation? {
        guard let geometry else {
            return try invalidate(actorID: actorID, timestamp: timestamp)
        }
        let now = timestamp.time.seconds
        switch state {
        case .idle:
            state = .candidate(
                initialCandidate(timestamp: timestamp, geometry: geometry)
            )
            return nil
        case .cooldown(let untilSeconds):
            guard now >= untilSeconds else { return nil }
            state = .candidate(
                initialCandidate(timestamp: timestamp, geometry: geometry)
            )
            return nil
        case .candidate(var candidate):
            guard valid(
                startTimestamp: candidate.startTimestamp,
                initialCenter: candidate.initialCenter,
                initialRadius: candidate.initialRadius,
                latestTimestampSeconds: candidate.latestTimestampSeconds,
                geometry: geometry,
                now: now
            ) else {
                state = .candidate(
                    initialCandidate(timestamp: timestamp, geometry: geometry)
                )
                return nil
            }
            let step = angularStep(
                previousX: candidate.previousVectorX,
                previousY: candidate.previousVectorY,
                currentX: geometry.vectorX,
                currentY: geometry.vectorY
            )
            guard abs(step) <= configuration.maximumRotaryAngularStepRadians else {
                state = .candidate(
                    initialCandidate(timestamp: timestamp, geometry: geometry)
                )
                return nil
            }
            candidate.accumulatedAngle += step
            candidate.previousVectorX = geometry.vectorX
            candidate.previousVectorY = geometry.vectorY
            candidate.latestTimestampSeconds = now
            candidate.confidence = min(candidate.confidence, geometry.confidence)
            guard abs(candidate.accumulatedAngle) >=
                    configuration.minimumRotaryAngularDeltaRadians else {
                state = .candidate(candidate)
                return nil
            }
            let active = Active(
                startTimestamp: candidate.startTimestamp,
                initialCenter: candidate.initialCenter,
                initialRadius: candidate.initialRadius,
                correlationID: nextCorrelationID(),
                previousVectorX: geometry.vectorX,
                previousVectorY: geometry.vectorY,
                accumulatedAngle: candidate.accumulatedAngle,
                stationarySampleCount: 0,
                latestTimestampSeconds: now,
                confidence: candidate.confidence
            )
            state = .active(active)
            return try observation(
                actorID: actorID,
                phase: .began,
                active: active,
                timestamp: timestamp
            )
        case .active(var active):
            guard valid(
                startTimestamp: active.startTimestamp,
                initialCenter: active.initialCenter,
                initialRadius: active.initialRadius,
                latestTimestampSeconds: active.latestTimestampSeconds,
                geometry: geometry,
                now: now
            ) else {
                return try invalidate(actorID: actorID, timestamp: timestamp)
            }
            let step = angularStep(
                previousX: active.previousVectorX,
                previousY: active.previousVectorY,
                currentX: geometry.vectorX,
                currentY: geometry.vectorY
            )
            guard abs(step) <= configuration.maximumRotaryAngularStepRadians else {
                return try invalidate(actorID: actorID, timestamp: timestamp)
            }
            active.previousVectorX = geometry.vectorX
            active.previousVectorY = geometry.vectorY
            active.latestTimestampSeconds = now
            active.confidence = min(active.confidence, geometry.confidence)
            guard abs(step) >=
                    configuration.minimumRotaryContinuationStepRadians else {
                active.stationarySampleCount += 1
                if active.stationarySampleCount >=
                    configuration.rotaryEndHoldSamples {
                    state = .cooldown(untilSeconds: now + budget.cooldownSeconds)
                    return try observation(
                        actorID: actorID,
                        phase: .ended,
                        active: active,
                        timestamp: timestamp
                    )
                }
                state = .active(active)
                return nil
            }
            active.stationarySampleCount = 0
            active.accumulatedAngle += step
            state = .active(active)
            return try observation(
                actorID: actorID,
                phase: .changed,
                active: active,
                timestamp: timestamp
            )
        }
    }

    mutating func reset() {
        state = .idle
    }

    mutating func cancel(
        actorID: ActorID,
        timestamp: VisionTimestamp
    ) throws(ActionRecognitionError) -> GestureObservation? {
        guard case .active(let active) = state else {
            state = .idle
            return nil
        }
        state = .idle
        return try observation(
            actorID: actorID,
            phase: .cancelled,
            active: active,
            timestamp: timestamp
        )
    }

    private mutating func invalidate(
        actorID: ActorID,
        timestamp: VisionTimestamp
    ) throws(ActionRecognitionError) -> GestureObservation? {
        try cancel(actorID: actorID, timestamp: timestamp)
    }

    private func initialCandidate(
        timestamp: VisionTimestamp,
        geometry: RotaryHandGeometry
    ) -> Candidate {
        Candidate(
            startTimestamp: timestamp,
            initialCenter: geometry.center,
            initialRadius: geometry.radius,
            previousVectorX: geometry.vectorX,
            previousVectorY: geometry.vectorY,
            accumulatedAngle: 0,
            latestTimestampSeconds: timestamp.time.seconds,
            confidence: geometry.confidence
        )
    }

    private func angularStep(
        previousX: Float,
        previousY: Float,
        currentX: Float,
        currentY: Float
    ) -> Float {
        portableAtan2(
            y: previousX * currentY - previousY * currentX,
            x: previousX * currentX + previousY * currentY
        )
    }

    private func valid(
        startTimestamp: VisionTimestamp,
        initialCenter: NormalizedPoint,
        initialRadius: Float,
        latestTimestampSeconds: Double,
        geometry: RotaryHandGeometry,
        now: Double
    ) -> Bool {
        let centerX = geometry.center.x - initialCenter.x
        let centerY = geometry.center.y - initialCenter.y
        let centerDrift = (centerX * centerX + centerY * centerY).squareRoot()
        let radiusVariation = abs(geometry.radius - initialRadius) / initialRadius
        return now - startTimestamp.time.seconds <=
                budget.maximumGestureDurationSeconds &&
            now - latestTimestampSeconds <= budget.maximumInputGapSeconds &&
            centerDrift <= configuration.maximumRotaryCenterDrift &&
            radiusVariation <= configuration.maximumRotaryRadiusVariation
    }

    private func observation(
        actorID: ActorID,
        phase: GesturePhase,
        active: Active,
        timestamp: VisionTimestamp
    ) throws(ActionRecognitionError) -> GestureObservation {
        let duration = max(
            timestamp.time.seconds - active.startTimestamp.time.seconds,
            1.0 / 1_000_000.0
        )
        let parameters = RotaryManipulationParameters(
            // The net direction is a result, so it is published only once the
            // rotation is over. `signedAngularDeltaRadians` stays live on every
            // phase, which is what a dial-style consumer actually needs.
            direction: nil,
            signedAngularDeltaRadians: active.accumulatedAngle,
            angularVelocityRadiansPerSecond:
                abs(active.accumulatedAngle) / Float(duration)
        )
        let committed = phase == .ended
            ? RotaryManipulationParameters(
                direction: parameters.accumulatedDirection,
                signedAngularDeltaRadians: parameters.signedAngularDeltaRadians,
                angularVelocityRadiansPerSecond:
                    parameters.angularVelocityRadiansPerSecond
            )
            : parameters
        return try GestureObservation(
            actorID: actorID,
            identifier: .rotaryManipulation,
            phase: phase,
            confidence: active.confidence,
            parameters: .rotaryManipulation(committed),
            startTimestamp: active.startTimestamp,
            latestTimestamp: timestamp,
            correlationID: active.correlationID,
            recognizerRevision: 2
        )
    }

    var isActive: Bool {
        switch state {
        case .active:
            true
        case .idle, .candidate, .cooldown:
            false
        }
    }

    /// Evidence held by rotation that has cleared the commitment threshold but
    /// has not committed yet, as a multiple of that threshold, or `nil` when
    /// nothing is in flight.
    ///
    /// A candidate is deliberately excluded. Its accumulated angle is below the
    /// threshold by definition, so counting it would let rotation that has not
    /// met its own bar outrank a swipe that met its.
    var inFlightEvidenceRatio: Float? {
        guard case .active(let active) = state else { return nil }
        return abs(active.accumulatedAngle)
            / max(
                configuration.minimumRotaryAngularDeltaRadians,
                .leastNormalMagnitude
            )
    }
}
