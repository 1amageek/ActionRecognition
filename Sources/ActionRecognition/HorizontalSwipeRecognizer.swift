import OpenVision

struct HorizontalSwipeRecognizer: Sendable {
    private struct Candidate: Sendable {
        let start: CompactPoseSample
        let wrist: CompactJointSample
        var latestTimestampSeconds: Double
    }

    private struct Active: Sendable {
        let start: CompactPoseSample
        let wrist: CompactJointSample
        let direction: HorizontalDirection
        let correlationID: GestureCorrelationID
        var confirmationCount: Int
        var latestTimestampSeconds: Double
    }

    private enum State: Sendable {
        case idle
        case candidate(Candidate)
        case active(Active)
        case cooldown(untilSeconds: Double)
    }

    private var state: State = .idle
    private let budget: RecognitionBudgetProfile

    init(budget: RecognitionBudgetProfile) {
        self.budget = budget
    }

    var isActive: Bool {
        if case .active = state {
            return true
        }
        return false
    }

    mutating func reset() {
        state = .idle
    }

    mutating func process(
        sample: CompactPoseSample,
        actorID: ActorID,
        nextCorrelationID: () -> GestureCorrelationID
    ) throws(ActionRecognitionError) -> GestureObservation? {
        let now = sample.timestamp.time.seconds
        switch state {
        case .idle:
            if let wrist = sample.wrist {
                state = .candidate(
                    Candidate(
                        start: sample,
                        wrist: wrist,
                        latestTimestampSeconds: now
                    )
                )
            }
            return nil
        case .cooldown(let untilSeconds):
            guard now >= untilSeconds else { return nil }
            if let wrist = sample.wrist {
                state = .candidate(
                    Candidate(
                        start: sample,
                        wrist: wrist,
                        latestTimestampSeconds: now
                    )
                )
            } else {
                state = .idle
            }
            return nil
        case .candidate(var candidate):
            guard let wrist = sample.wrist,
                  wrist.handedness == candidate.wrist.handedness else {
                state = .idle
                return nil
            }
            let duration = now - candidate.start.timestamp.time.seconds
            let inputGap = now - candidate.latestTimestampSeconds
            guard duration <= budget.maximumGestureDurationSeconds,
                  inputGap <= budget.maximumInputGapSeconds else {
                state = .candidate(
                    Candidate(
                        start: sample,
                        wrist: wrist,
                        latestTimestampSeconds: now
                    )
                )
                return nil
            }
            let deltaX = wrist.location.x - candidate.wrist.location.x
            let deltaY = wrist.location.y - candidate.wrist.location.y
            guard abs(deltaY) <= budget.maximumVerticalDrift else {
                state = .candidate(
                    Candidate(
                        start: sample,
                        wrist: wrist,
                        latestTimestampSeconds: now
                    )
                )
                return nil
            }
            guard abs(deltaX) >= budget.minimumHorizontalDisplacement else {
                candidate.latestTimestampSeconds = now
                state = .candidate(candidate)
                return nil
            }
            let direction: HorizontalDirection = deltaX < 0 ? .left : .right
            let correlationID = nextCorrelationID()
            state = .active(
                Active(
                    start: candidate.start,
                    wrist: candidate.wrist,
                    direction: direction,
                    correlationID: correlationID,
                    confirmationCount: 0,
                    latestTimestampSeconds: now
                )
            )
            return try observation(
                actorID: actorID,
                phase: .began,
                active: Active(
                    start: candidate.start,
                    wrist: candidate.wrist,
                    direction: direction,
                    correlationID: correlationID,
                    confirmationCount: 0,
                    latestTimestampSeconds: now
                ),
                latest: sample,
                currentWrist: wrist
            )
        case .active(var active):
            guard let wrist = sample.wrist,
                  wrist.handedness == active.wrist.handedness else {
                state = .idle
                return try cancelled(
                    actorID: actorID,
                    active: active,
                    timestamp: sample.timestamp
                )
            }
            let duration = now - active.start.timestamp.time.seconds
            let inputGap = now - active.latestTimestampSeconds
            let deltaX = wrist.location.x - active.wrist.location.x
            let deltaY = wrist.location.y - active.wrist.location.y
            let directionMatches = active.direction == .left
                ? deltaX <= -budget.minimumHorizontalDisplacement
                : deltaX >= budget.minimumHorizontalDisplacement
            guard duration <= budget.maximumGestureDurationSeconds,
                  inputGap <= budget.maximumInputGapSeconds,
                  directionMatches,
                  abs(deltaY) <= budget.maximumVerticalDrift else {
                state = .idle
                return try cancelled(
                    actorID: actorID,
                    active: active,
                    timestamp: sample.timestamp
                )
            }
            active.confirmationCount += 1
            active.latestTimestampSeconds = now
            if active.confirmationCount >= budget.confirmationSampleCount {
                state = .cooldown(untilSeconds: now + budget.cooldownSeconds)
                return try observation(
                    actorID: actorID,
                    phase: .ended,
                    active: active,
                    latest: sample,
                    currentWrist: wrist
                )
            }
            state = .active(active)
            return try observation(
                actorID: actorID,
                phase: .changed,
                active: active,
                latest: sample,
                currentWrist: wrist
            )
        }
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
        return try cancelled(
            actorID: actorID,
            active: active,
            timestamp: timestamp
        )
    }

    private func cancelled(
        actorID: ActorID,
        active: Active,
        timestamp: VisionTimestamp
    ) throws(ActionRecognitionError) -> GestureObservation {
        let terminal = CompactPoseSample(timestamp: timestamp, wrist: nil)
        return try observation(
            actorID: actorID,
            phase: .cancelled,
            active: active,
            latest: terminal,
            currentWrist: active.wrist
        )
    }

    private func observation(
        actorID: ActorID,
        phase: GesturePhase,
        active: Active,
        latest: CompactPoseSample,
        currentWrist: CompactJointSample
    ) throws(ActionRecognitionError) -> GestureObservation {
        let displacement = currentWrist.location.x - active.wrist.location.x
        let duration = max(
            latest.timestamp.time.seconds - active.start.timestamp.time.seconds,
            1.0 / 1_000_000.0
        )
        let geometryConfidence = max(
            0,
            1 - abs(currentWrist.location.y - active.wrist.location.y)
                / max(budget.maximumVerticalDrift, 0.000_001)
        )
        let confidence = min(
            active.wrist.confidence,
            currentWrist.confidence,
            geometryConfidence
        )
        return try GestureObservation(
            actorID: actorID,
            identifier: .horizontalSwipe,
            phase: phase,
            confidence: confidence,
            parameters: .horizontalSwipe(
                direction: active.direction,
                displacement: abs(displacement),
                velocity: abs(displacement) / Float(duration)
            ),
            startTimestamp: active.start.timestamp,
            latestTimestamp: latest.timestamp,
            correlationID: active.correlationID,
            recognizerRevision: 1
        )
    }
}
