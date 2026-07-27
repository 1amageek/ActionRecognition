import OpenVision

enum PointingRecognitionResult: Sendable {
    case noMatch
    case recognized(PointingObservation)
    case ambiguous(PointingObservation, PointingObservation)
}

struct PointingRecognizer: Sendable {
    private struct Evidence: Sendable {
        let origin: NormalizedPoint
        let direction: NormalizedDirection2D
        let handedness: PointingObservation.Handedness
        let evidenceKind: PointingEvidenceKind
        let confidence: Float
    }

    private struct Candidate: Sendable {
        let startTimestamp: VisionTimestamp
        var primary: Evidence
        var secondary: Evidence?
        var stableSampleCount: Int
        var latestTimestampSeconds: Double
    }

    private var candidate: Candidate?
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
        actorID: ActorID
    ) throws(ActionRecognitionError) -> PointingRecognitionResult {
        let left = sample.leftArm.flatMap {
            evidence(arm: $0, hand: sample.leftHand)
        }
        let right = sample.rightArm.flatMap {
            evidence(arm: $0, hand: sample.rightHand)
        }
        guard let selection = selection(left: left, right: right) else {
            candidate = nil
            return .noMatch
        }

        if var candidate,
           sample.timestamp.time.seconds - candidate.latestTimestampSeconds <=
                budget.maximumInputGapSeconds,
           matches(candidate.primary, selection.primary),
           secondaryMatches(candidate.secondary, selection.secondary) {
            candidate.primary = selection.primary
            candidate.secondary = selection.secondary
            candidate.stableSampleCount += 1
            candidate.latestTimestampSeconds = sample.timestamp.time.seconds
            self.candidate = candidate
        } else {
            candidate = Candidate(
                startTimestamp: sample.timestamp,
                primary: selection.primary,
                secondary: selection.secondary,
                stableSampleCount: 1,
                latestTimestampSeconds: sample.timestamp.time.seconds
            )
        }

        guard let candidate,
              candidate.stableSampleCount >=
                configuration.minimumPointingStableSamples else {
            return .noMatch
        }
        let primary = try observation(
            actorID: actorID,
            evidence: candidate.primary,
            startTimestamp: candidate.startTimestamp,
            sample: sample
        )
        guard let secondary = candidate.secondary else {
            return .recognized(primary)
        }
        return try .ambiguous(
            primary,
            observation(
                actorID: actorID,
                evidence: secondary,
                startTimestamp: candidate.startTimestamp,
                sample: sample
            )
        )
    }

    mutating func reset() {
        candidate = nil
    }

    private func evidence(
        arm: CompactArmSample,
        hand: CompactHandSample?
    ) -> Evidence? {
        let upperX = arm.elbow.location.x - arm.shoulder.location.x
        let upperY = arm.elbow.location.y - arm.shoulder.location.y
        let lowerX = arm.wrist.location.x - arm.elbow.location.x
        let lowerY = arm.wrist.location.y - arm.elbow.location.y
        guard let upper = NormalizedDirection2D.normalized(x: upperX, y: upperY),
              let lower = NormalizedDirection2D.normalized(x: lowerX, y: lowerY),
              upper.dot(lower) >= configuration.minimumPointingArmAlignment else {
            return nil
        }
        if let hand,
           let finger = hand.indexFinger,
           let fingerEvidence = fingerEvidence(
               armDirection: lower,
               hand: hand,
               finger: finger,
               armConfidence: arm.confidence
           ) {
            return fingerEvidence
        }
        return Evidence(
            origin: arm.wrist.location,
            direction: lower,
            handedness: arm.handedness == .left ? .left : .right,
            evidenceKind: .arm,
            confidence: min(arm.confidence, max(0, upper.dot(lower)))
        )
    }

    private func fingerEvidence(
        armDirection: NormalizedDirection2D,
        hand: CompactHandSample,
        finger: CompactIndexFingerSample,
        armConfidence: Float
    ) -> Evidence? {
        guard let proximal = NormalizedDirection2D.normalized(
            x: finger.proximalInterphalangeal.location.x
                - finger.metacarpophalangeal.location.x,
            y: finger.proximalInterphalangeal.location.y
                - finger.metacarpophalangeal.location.y
        ), let middle = NormalizedDirection2D.normalized(
            x: finger.distalInterphalangeal.location.x
                - finger.proximalInterphalangeal.location.x,
            y: finger.distalInterphalangeal.location.y
                - finger.proximalInterphalangeal.location.y
        ), let distal = NormalizedDirection2D.normalized(
            x: finger.tip.location.x
                - finger.distalInterphalangeal.location.x,
            y: finger.tip.location.y
                - finger.distalInterphalangeal.location.y
        ), let direction = NormalizedDirection2D.normalized(
            x: finger.tip.location.x
                - finger.metacarpophalangeal.location.x,
            y: finger.tip.location.y
                - finger.metacarpophalangeal.location.y
        ) else {
            return nil
        }
        let fingerAlignment = min(
            proximal.dot(middle),
            middle.dot(distal)
        )
        let forearmAlignment = armDirection.dot(direction)
        guard fingerAlignment >= configuration.minimumPointingFingerAlignment,
              forearmAlignment >=
                configuration.minimumPointingFingerForearmAlignment else {
            return nil
        }
        return Evidence(
            origin: finger.tip.location,
            direction: direction,
            handedness: hand.handedness == .left ? .left : .right,
            evidenceKind: .indexFinger,
            confidence: min(
                armConfidence,
                finger.confidence,
                max(0, fingerAlignment),
                max(0, forearmAlignment)
            )
        )
    }

    private func selection(
        left: Evidence?,
        right: Evidence?
    ) -> (primary: Evidence, secondary: Evidence?)? {
        switch (left, right) {
        case (.some(let left), .some(let right)):
            let confidenceDelta = abs(left.confidence - right.confidence)
            let directionDot = left.direction.dot(right.direction)
            if confidenceDelta <= configuration.pointingAmbiguityConfidenceDelta,
               directionDot < minimumDirectionDot {
                return left.confidence >= right.confidence
                    ? (left, right)
                    : (right, left)
            }
            return left.confidence >= right.confidence
                ? (left, nil)
                : (right, nil)
        case (.some(let left), nil):
            return (left, nil)
        case (nil, .some(let right)):
            return (right, nil)
        case (nil, nil):
            return nil
        }
    }

    private func matches(_ lhs: Evidence, _ rhs: Evidence) -> Bool {
        lhs.handedness == rhs.handedness &&
            lhs.direction.dot(rhs.direction) >= minimumDirectionDot
    }

    private func secondaryMatches(
        _ lhs: Evidence?,
        _ rhs: Evidence?
    ) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            true
        case (.some(let lhs), .some(let rhs)):
            matches(lhs, rhs)
        default:
            false
        }
    }

    private var minimumDirectionDot: Float {
        let angle = configuration.maximumPointingDirectionDriftRadians
        return max(-1, 1 - angle * angle / 2)
    }

    private func observation(
        actorID: ActorID,
        evidence: Evidence,
        startTimestamp: VisionTimestamp,
        sample: RecognitionFrameSample
    ) throws(ActionRecognitionError) -> PointingObservation {
        try PointingObservation(
            actorID: actorID,
            origin: evidence.origin,
            direction: evidence.direction,
            handedness: evidence.handedness,
            evidenceKind: evidence.evidenceKind,
            confidence: evidence.confidence,
            angularUncertaintyRadians:
                configuration.maximumPointingDirectionDriftRadians,
            startTimestamp: startTimestamp,
            latestTimestamp: sample.timestamp,
            provenance: sample.provenance,
            recognizerRevision: 1
        )
    }
}
