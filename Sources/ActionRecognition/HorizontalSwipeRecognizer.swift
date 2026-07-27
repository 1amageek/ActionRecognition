import OpenVision

/// Recognizes a horizontal swipe from the shape of the whole wrist trajectory
/// rather than from a remembered anchor.
///
/// The anchor-and-delta model this replaces measured displacement from
/// whichever frame happened to reset the candidate, committed a direction the
/// instant that delta first crossed the threshold, and treated a reversal as a
/// cancellation. Those three choices interact badly on a real throw, which
/// begins with a wind-up in the opposite direction: the wind-up crosses the
/// threshold first, so the gesture commits to the wrong direction, ends two
/// frames later, and the actual throw is then swallowed by the cooldown.
///
/// Here the window is scanned every frame for the strongest stretch of travel
/// that is fast enough and straight enough to be a swipe. A wind-up and the
/// throw that follows are simply two stretches, and the throw wins because a
/// swipe is ballistic: it is required to sustain
/// `minimumSwipeSpeedPerSecond`, which the wind-up does not. Nothing is
/// committed until the hand stops moving, which is why `direction` is absent
/// from every phase but `.ended` — see `HorizontalSwipeParameters`.
struct HorizontalSwipeRecognizer: Sendable {
    /// The strongest admissible one-way horizontal travel currently visible in
    /// the window. Being admissible, it is already within the vertical-drift
    /// band and above the swipe speed floor.
    private struct Excursion: Sendable {
        let direction: HorizontalDirection
        let displacement: Float
        let velocity: Float
        let confidence: Float
        let startTimestamp: VisionTimestamp
    }

    private struct Tracking: Sendable {
        let correlationID: GestureCorrelationID
        let startTimestamp: VisionTimestamp
        var displacement: Float
        var velocity: Float
        var confidence: Float
    }

    private enum State: Sendable {
        case idle
        case tracking(Tracking)
        case cooldown(untilSeconds: Double)
    }

    private var state: State = .idle
    private var window: SwipeTrajectoryWindow
    private var handedness: CompactJointSample.Handedness?

    private let budget: RecognitionBudgetProfile
    private let profile: HorizontalSwipeProfile

    init(budget: RecognitionBudgetProfile, profile: HorizontalSwipeProfile) {
        self.budget = budget
        self.profile = profile
        window = SwipeTrajectoryWindow(capacity: budget.maximumSamplesPerActor)
    }

    var isActive: Bool {
        switch state {
        case .tracking:
            true
        case .idle, .cooldown:
            false
        }
    }

    /// Evidence held by travel that has cleared the commitment threshold but
    /// has not committed yet, as a multiple of that threshold, or `nil` when
    /// nothing is in flight.
    ///
    /// Arbitration needs this to be readable without an observation, because
    /// whether a recognizer speaks on a given frame is a property of how it
    /// reports progress, not of how much evidence it holds. Ranking only the
    /// gestures that happen to emit on the frame a rival commits is
    /// first-past-the-post wearing a different hat.
    var inFlightEvidenceRatio: Float? {
        guard case .tracking(let tracking) = state else { return nil }
        return tracking.displacement
            / max(budget.minimumHorizontalDisplacement, .leastNormalMagnitude)
    }

    mutating func reset() {
        state = .idle
        window.removeAll()
        handedness = nil
    }

    mutating func process(
        sample: CompactPoseSample,
        actorID: ActorID,
        nextCorrelationID: () -> GestureCorrelationID
    ) throws(ActionRecognitionError) -> GestureObservation? {
        let now = sample.timestamp.time.seconds

        if case .cooldown(let untilSeconds) = state {
            guard now >= untilSeconds else { return nil }
            state = .idle
        }

        guard let wrist = sample.wrist else {
            // A dropped wrist is tolerated up to the input-gap budget so that
            // pose flicker does not tear a gesture in half. Past that, the
            // trajectory is no longer a single continuous motion.
            guard let latest = window.latest,
                  now - latest.timeSeconds > budget.maximumInputGapSeconds else {
                return nil
            }
            return try invalidate(actorID: actorID, timestamp: sample.timestamp)
        }

        let hasInputGap = window.latest.map {
            now - $0.timeSeconds > budget.maximumInputGapSeconds
        } ?? false
        let switchesLimb = handedness.map { $0 != wrist.handedness } ?? false
        if hasInputGap || switchesLimb {
            let cancellation = try invalidate(
                actorID: actorID,
                timestamp: sample.timestamp
            )
            handedness = wrist.handedness
            append(wrist: wrist, sample: sample, now: now)
            if let cancellation {
                return cancellation
            }
            return nil
        }

        handedness = wrist.handedness
        append(wrist: wrist, sample: sample, now: now)

        guard let excursion = strongestExcursion() else {
            // The window is still filling, or it holds no travel fast and
            // straight enough to qualify, or the configured metric cannot be
            // evaluated on this frame. The last case is an absence of
            // evidence, not a reason to measure in some other unit: falling
            // back to raw image units here would silently change what
            // `minimumHorizontalDisplacement` means. A gesture already in
            // flight therefore ends; an idle recognizer just keeps
            // accumulating.
            guard case .tracking = state else { return nil }
            return try invalidate(actorID: actorID, timestamp: sample.timestamp)
        }

        switch state {
        case .cooldown:
            return nil
        case .idle:
            guard excursion.displacement >= budget.minimumHorizontalDisplacement
            else {
                return nil
            }
            let tracking = Tracking(
                correlationID: nextCorrelationID(),
                startTimestamp: excursion.startTimestamp,
                displacement: excursion.displacement,
                velocity: excursion.velocity,
                confidence: excursion.confidence
            )
            state = .tracking(tracking)
            return try observation(
                actorID: actorID,
                phase: .began,
                tracking: tracking,
                direction: nil,
                latestTimestamp: sample.timestamp
            )
        case .tracking(var tracking):
            guard excursion.displacement >= budget.minimumHorizontalDisplacement
            else {
                // The qualifying travel aged out of the window without the
                // hand ever settling.
                reset()
                return try observation(
                    actorID: actorID,
                    phase: .cancelled,
                    tracking: tracking,
                    direction: nil,
                    latestTimestamp: sample.timestamp
                )
            }
            tracking.displacement = excursion.displacement
            tracking.velocity = excursion.velocity
            tracking.confidence = excursion.confidence
            guard isAtRest() else {
                state = .tracking(tracking)
                return try observation(
                    actorID: actorID,
                    phase: .changed,
                    tracking: tracking,
                    direction: nil,
                    latestTimestamp: sample.timestamp
                )
            }
            reset()
            state = .cooldown(untilSeconds: now + budget.cooldownSeconds)
            return try observation(
                actorID: actorID,
                phase: .ended,
                tracking: tracking,
                direction: excursion.direction,
                latestTimestamp: sample.timestamp
            )
        }
    }

    mutating func cancel(
        actorID: ActorID,
        timestamp: VisionTimestamp
    ) throws(ActionRecognitionError) -> GestureObservation? {
        guard case .tracking(let tracking) = state else {
            reset()
            return nil
        }
        reset()
        return try observation(
            actorID: actorID,
            phase: .cancelled,
            tracking: tracking,
            direction: nil,
            latestTimestamp: timestamp
        )
    }

    // MARK: - Trajectory

    private mutating func append(
        wrist: CompactJointSample,
        sample: CompactPoseSample,
        now: Double
    ) {
        window.append(
            SwipeTrajectorySample(
                timestamp: sample.timestamp,
                wrist: wrist,
                shoulderSpan: sample.shoulderSpan
            )
        )
        window.removeSamples(
            before: now - budget.maximumGestureDurationSeconds
        )
    }

    private mutating func invalidate(
        actorID: ActorID,
        timestamp: VisionTimestamp
    ) throws(ActionRecognitionError) -> GestureObservation? {
        try cancel(actorID: actorID, timestamp: timestamp)
    }

    /// The longest stretch of travel in the window that is fast enough and
    /// straight enough to be swipe evidence.
    ///
    /// Both conditions are part of what makes a stretch a candidate, not
    /// filters applied to a winner picked without them, and that distinction
    /// decides real cases. Rank by displacement alone and a slow wind-up beats
    /// the fast throw that follows it, because it covers more ground. Pick the
    /// widest excursion first and reject it afterwards for arcing out of the
    /// horizontal band, and a single bad pose sample inside it cancels a
    /// gesture that had a perfectly good candidate one sample shorter.
    ///
    /// The scan is quadratic in window length, which is bounded by
    /// `maximumSamplesPerActor` and by `maximumGestureDurationSeconds`, and the
    /// inner loop stops as soon as vertical drift leaves the band. It allocates
    /// nothing.
    private func strongestExcursion() -> Excursion? {
        guard window.count >= 2 else { return nil }
        // Shoulder span is effectively constant across a window at most
        // `maximumGestureDurationSeconds` long, so one factor for the whole
        // scan is enough. Thresholds are divided through it to be tested in raw
        // image units, which keeps the inner loop free of conversions without
        // changing what they mean.
        guard let scale = profile.displacementMetric.scale(
            observedShoulderSpan: representativeShoulderSpan()
        ), scale > 0 else {
            return nil
        }
        let rawDriftLimit = budget.maximumVerticalDrift / scale
        let rawSpeedFloor = profile.minimumSwipeSpeedPerSecond / scale
        var bestDisplacement: Float = 0
        var bestDrift: Float = 0
        var bestStart = -1
        var bestEnd = -1
        for startIndex in 0 ..< (window.count - 1) {
            let anchor = window[startIndex]
            var drift: Float = 0
            for endIndex in (startIndex + 1) ..< window.count {
                let sample = window[endIndex]
                drift = max(drift, abs(sample.y - anchor.y))
                // Drift over an interval only grows as the interval extends, so
                // once it leaves the band nothing further from this anchor can
                // re-enter it.
                guard drift <= rawDriftLimit else { break }
                let elapsed = Float(sample.timeSeconds - anchor.timeSeconds)
                guard elapsed > 0 else { continue }
                let travel = sample.x - anchor.x
                let magnitude = abs(travel)
                guard magnitude >= rawSpeedFloor * elapsed,
                      magnitude > bestDisplacement else {
                    continue
                }
                bestDisplacement = magnitude
                bestDrift = drift
                bestStart = startIndex
                bestEnd = endIndex
            }
        }
        guard bestStart >= 0 else { return nil }
        var confidence: Float = 1
        for index in bestStart ... bestEnd {
            confidence = min(confidence, window[index].confidence)
        }
        let displacement = bestDisplacement * scale
        let verticalDrift = bestDrift * scale
        let duration = max(
            window[bestEnd].timeSeconds - window[bestStart].timeSeconds,
            1.0 / 1_000_000.0
        )
        let geometryConfidence = max(
            0,
            1 - verticalDrift / max(budget.maximumVerticalDrift, 0.000_001)
        )
        return Excursion(
            direction: window[bestEnd].x >= window[bestStart].x ? .right : .left,
            displacement: displacement,
            velocity: displacement / Float(duration),
            confidence: min(confidence, geometryConfidence),
            startTimestamp: window[bestStart].timestamp
        )
    }

    private func representativeShoulderSpan() -> Float? {
        var total: Float = 0
        var count = 0
        for index in 0 ..< window.count {
            guard let span = window[index].shoulderSpan else { continue }
            total += span
            count += 1
        }
        guard count > 0 else { return nil }
        return total / Float(count)
    }

    /// Whether the hand has stopped travelling.
    ///
    /// Mean speed over a trailing window, not instantaneous speed: a direction
    /// reversal passes through zero velocity for a frame or two, and an
    /// instantaneous test would read that as the end of the gesture and commit
    /// to whatever came before the turn.
    private func isAtRest() -> Bool {
        let intervalCount = profile.restSampleCount
        guard window.count >= intervalCount + 1 else { return false }
        let firstIndex = window.count - 1 - intervalCount
        var pathLength: Float = 0
        for index in (firstIndex + 1) ..< window.count {
            guard let step = profile.displacementMetric.normalize(
                rawMeasurement: abs(window[index].x - window[index - 1].x),
                observedShoulderSpan: window[index].shoulderSpan
            ) else {
                return false
            }
            pathLength += step
        }
        let elapsed = window[window.count - 1].timeSeconds
            - window[firstIndex].timeSeconds
        guard elapsed > 0 else { return false }
        return pathLength / Float(elapsed) <= profile.maximumRestSpeedPerSecond
    }

    private func observation(
        actorID: ActorID,
        phase: GesturePhase,
        tracking: Tracking,
        direction: HorizontalDirection?,
        latestTimestamp: VisionTimestamp
    ) throws(ActionRecognitionError) -> GestureObservation {
        try GestureObservation(
            actorID: actorID,
            identifier: .horizontalSwipe,
            phase: phase,
            confidence: tracking.confidence,
            parameters: .horizontalSwipe(
                HorizontalSwipeParameters(
                    direction: direction,
                    displacement: tracking.displacement,
                    velocity: tracking.velocity
                )
            ),
            startTimestamp: tracking.startTimestamp,
            latestTimestamp: latestTimestamp,
            correlationID: tracking.correlationID,
            recognizerRevision: 2
        )
    }
}
