import OpenVision

public actor RecognitionSession {
    private struct ActiveTrackAssociation: Sendable {
        let trackKey: TrackKey
        let actorID: ActorID
    }

    private struct RetiredTrackAssociation: Sendable {
        let trackKey: TrackKey
        let actorID: ActorID
        let expiresAtSeconds: Double
    }

    private struct ActorStateRecord: Sendable {
        let actorID: ActorID
        var state: ActorRecognitionState
    }

    public let id: RecognitionSessionID
    public let budget: RecognitionBudgetProfile
    public let configuration: ReferenceRecognizerConfiguration

    private var activeTrackAssociations:
        ContiguousArray<ActiveTrackAssociation>
    private var retiredTrackAssociations:
        ContiguousArray<RetiredTrackAssociation>
    private var actorStates: ContiguousArray<ActorStateRecord>
    private var lastTimestamp: VisionTimestamp?
    private var lastFrameID: VisionFrameID?
    private var nextActorSequence: UInt64
    private var nextCorrelationSequence: UInt64
    private var isShutDown: Bool

    public init(
        id: RecognitionSessionID,
        budget: RecognitionBudgetProfile,
        configuration: ReferenceRecognizerConfiguration = .lumeProofV1
    ) {
        self.id = id
        self.budget = budget
        self.configuration = configuration
        activeTrackAssociations = []
        retiredTrackAssociations = []
        actorStates = []
        activeTrackAssociations.reserveCapacity(budget.maximumActors * 2)
        retiredTrackAssociations.reserveCapacity(budget.maximumActors * 2)
        actorStates.reserveCapacity(budget.maximumActors)
        lastTimestamp = nil
        lastFrameID = nil
        nextActorSequence = 1
        nextCorrelationSequence = 1
        isShutDown = false
    }

    public func process(
        _ update: HumanBodyPoseTrackingUpdate
    ) throws(ActionRecognitionError) -> RecognitionUpdate {
        guard !isShutDown else { throw .shutDown }
        try validateOrder(update)
        try validateObservations(update)
        pruneRetiredActors(nowSeconds: update.timestamp.time.seconds)
        try validateActorCapacity(update)

        var associations: [ActorAssociation] = []
        var decisions: [RecognitionDecision] = []
        associations.reserveCapacity(update.observations.count)
        decisions.reserveCapacity(
            update.observations.count * 3 + update.endedTrackIDs.count * 2
        )

        for observation in update.observations {
            let association = try association(for: observation.track)
            associations.append(association)
            guard let actorStateIndex = actorStates.firstIndex(where: {
                $0.actorID == association.actorID
            }) else {
                throw .resourceExhausted(maximumActors: budget.maximumActors)
            }
            var actorState = actorStates[actorStateIndex].state
            let sample = RecognitionFrameSample(
                observation: observation.pose,
                timestamp: update.timestamp,
                minimumJointConfidence: budget.minimumJointConfidence
            )
            actorState.window.append(sample.temporalSample)
            actorState.window.removeSamples(
                olderThan: update.timestamp.time.seconds
                    - budget.maximumHistoryDurationSeconds
            )

            let decisionStartIndex = decisions.count
            if let explicitCancel = try actorState.cancelRecognizer.process(
                sample: sample,
                actorID: association.actorID,
                nextCorrelationID: allocateCorrelationID
            ) {
                try appendActiveCancellations(
                    actorID: association.actorID,
                    timestamp: update.timestamp,
                    state: &actorState,
                    decisions: &decisions
                )
                actorState.pointingRecognizer.reset()
                decisions.append(.recognized(.gesture(explicitCancel)))
            } else {
                let pointing = try actorState.pointingRecognizer.process(
                    sample: sample,
                    actorID: association.actorID
                )
                append(pointing: pointing, decisions: &decisions)

                // Both recognizers see every frame. Suppressing one because
                // the other showed activity destroys the suppressed one's
                // accumulated evidence, and it does so on evidence that has
                // not yet committed to anything — a rotary candidate that is
                // later abandoned still costs the swipe its trajectory.
                // Conflicts are therefore resolved at commitment, not at
                // onset.
                let rotary = try actorState.rotaryRecognizer.process(
                    sample: sample,
                    actorID: association.actorID,
                    nextCorrelationID: allocateCorrelationID
                )
                let swipe = try actorState.swipeRecognizer.process(
                    sample: sample.temporalSample,
                    actorID: association.actorID,
                    nextCorrelationID: allocateCorrelationID
                )
                try arbitrate(
                    rotary: rotary,
                    swipe: swipe,
                    actorID: association.actorID,
                    timestamp: update.timestamp,
                    state: &actorState,
                    decisions: &decisions
                )
            }
            actorStates[actorStateIndex].state = actorState
            if decisions.count == decisionStartIndex {
                decisions.append(.noMatch(actorID: association.actorID))
            }
        }

        for trackID in update.endedTrackIDs {
            let trackKey = TrackKey(trackID)
            guard let activeIndex = activeTrackAssociations.firstIndex(where: {
                $0.trackKey == trackKey
            }) else {
                continue
            }
            let actorID = activeTrackAssociations.remove(at: activeIndex).actorID
            retiredTrackAssociations.append(
                RetiredTrackAssociation(
                    trackKey: trackKey,
                    actorID: actorID,
                    expiresAtSeconds: update.timestamp.time.seconds
                        + configuration.actorReassociationGraceSeconds
                )
            )
            guard !activeTrackAssociations.contains(where: {
                $0.actorID == actorID
            }), let actorStateIndex = actorStates.firstIndex(where: {
                $0.actorID == actorID
            }) else {
                continue
            }
            var actorState = actorStates[actorStateIndex].state
            try appendActiveCancellations(
                actorID: actorID,
                timestamp: update.timestamp,
                state: &actorState,
                decisions: &decisions
            )
            actorState.pointingRecognizer.reset()
            actorState.cancelRecognizer.reset()
            actorStates[actorStateIndex].state = actorState
        }

        let result = RecognitionUpdate(
            frameID: update.frameID,
            timestamp: update.timestamp,
            associations: associations,
            decisions: decisions
        )
        lastTimestamp = update.timestamp
        lastFrameID = update.frameID
        return result
    }

    public func diagnostics() throws(ActionRecognitionError) -> RecognitionSessionDiagnostics {
        guard !isShutDown else { throw .shutDown }
        let retainedSampleCount = actorStates.reduce(0) {
            $0 + $1.state.window.count
        }
        return RecognitionSessionDiagnostics(
            actorCount: actorStates.count,
            retainedSampleCount: retainedSampleCount,
            maximumRetainedSampleCount: budget.maximumActors
                * budget.maximumSamplesPerActor,
            estimatedRetainedFeatureBytes: retainedSampleCount
                * MemoryLayout<CompactPoseSample>.stride
        )
    }

    public func reset() throws(ActionRecognitionError) {
        guard !isShutDown else { throw .shutDown }
        activeTrackAssociations.removeAll(keepingCapacity: true)
        retiredTrackAssociations.removeAll(keepingCapacity: true)
        actorStates.removeAll(keepingCapacity: true)
        lastTimestamp = nil
        lastFrameID = nil
    }

    public func shutdown() {
        activeTrackAssociations.removeAll(keepingCapacity: false)
        retiredTrackAssociations.removeAll(keepingCapacity: false)
        actorStates.removeAll(keepingCapacity: false)
        lastTimestamp = nil
        lastFrameID = nil
        isShutDown = true
    }

    private func validateOrder(
        _ update: HumanBodyPoseTrackingUpdate
    ) throws(ActionRecognitionError) {
        if let lastFrameID, lastFrameID == update.frameID {
            throw .duplicateFrame(update.frameID)
        }
        if let lastTimestamp {
            guard lastTimestamp.clockDomain == update.timestamp.clockDomain else {
                throw .incompatibleClockDomain(
                    expected: lastTimestamp.clockDomain,
                    actual: update.timestamp.clockDomain
                )
            }
            guard update.timestamp.time > lastTimestamp.time else {
                throw .nonIncreasingTimestamp(
                    previous: lastTimestamp,
                    current: update.timestamp
                )
            }
        }
    }

    private func validateObservations(
        _ update: HumanBodyPoseTrackingUpdate
    ) throws(ActionRecognitionError) {
        for index in update.observations.indices {
            let tracked = update.observations[index]
            let provenance = tracked.pose.provenance
            guard provenance.timestamp == update.timestamp,
                  provenance.frameID == nil || provenance.frameID == update.frameID,
                  tracked.track.latestObservationTimestamp == update.timestamp,
                  tracked.track.source == update.frameID.source else {
                throw .incompatibleObservationProvenance
            }
            for previousIndex in update.observations.indices
                where previousIndex < index {
                guard update.observations[previousIndex].track.id !=
                        tracked.track.id else {
                    throw .duplicateTrack(tracked.track.id)
                }
            }
            guard !update.endedTrackIDs.contains(tracked.track.id) else {
                throw .observationTrackEnded(tracked.track.id)
            }
        }
    }

    private func validateActorCapacity(
        _ update: HumanBodyPoseTrackingUpdate
    ) throws(ActionRecognitionError) {
        var requiredActorCount = 0
        for tracked in update.observations {
            let trackKey = TrackKey(tracked.track.id)
            if activeTrackAssociations.contains(where: {
                $0.trackKey == trackKey
            }) {
                continue
            }
            if let predecessor = tracked.track.predecessorTrackID {
                let predecessorKey = TrackKey(predecessor)
                if activeTrackAssociations.contains(where: {
                    $0.trackKey == predecessorKey
                }) || retiredTrackAssociations.contains(where: {
                    $0.trackKey == predecessorKey
                }) {
                    continue
                }
            }
            requiredActorCount += 1
        }
        guard actorStates.count + requiredActorCount <= budget.maximumActors else {
            throw .resourceExhausted(maximumActors: budget.maximumActors)
        }
    }

    private func association(
        for track: VisionTrackReference
    ) throws(ActionRecognitionError) -> ActorAssociation {
        let trackKey = TrackKey(track.id)
        if let actorID = activeTrackAssociations.first(where: {
            $0.trackKey == trackKey
        })?.actorID {
            return ActorAssociation(
                actorID: actorID,
                trackID: track.id,
                kind: .continued,
                confidence: track.confidence
            )
        }
        if let predecessorTrackID = track.predecessorTrackID {
            let predecessorKey = TrackKey(predecessorTrackID)
            let activeActorID = activeTrackAssociations.first(where: {
                $0.trackKey == predecessorKey
            })?.actorID
            let retiredIndex = retiredTrackAssociations.firstIndex(where: {
                $0.trackKey == predecessorKey
            })
            let retiredActorID = retiredIndex.map {
                retiredTrackAssociations[$0].actorID
            }
            if let actorID = activeActorID ?? retiredActorID {
                activeTrackAssociations.append(
                    ActiveTrackAssociation(
                        trackKey: trackKey,
                        actorID: actorID
                    )
                )
                if let retiredIndex {
                    retiredTrackAssociations.remove(at: retiredIndex)
                }
                return ActorAssociation(
                    actorID: actorID,
                    trackID: track.id,
                    kind: .reassociated,
                    confidence: track.confidence
                )
            }
        }
        guard actorStates.count < budget.maximumActors else {
            throw .resourceExhausted(maximumActors: budget.maximumActors)
        }
        let actorID = ActorID(sessionID: id, sequence: nextActorSequence)
        nextActorSequence += 1
        activeTrackAssociations.append(
            ActiveTrackAssociation(trackKey: trackKey, actorID: actorID)
        )
        actorStates.append(
            ActorStateRecord(
                actorID: actorID,
                state: ActorRecognitionState(
                    budget: budget,
                    configuration: configuration
                )
            )
        )
        return ActorAssociation(
            actorID: actorID,
            trackID: track.id,
            kind: .created,
            confidence: track.confidence
        )
    }

    private func append(
        pointing: PointingRecognitionResult,
        decisions: inout [RecognitionDecision]
    ) {
        switch pointing {
        case .noMatch:
            break
        case .recognized(let observation):
            decisions.append(.recognized(.pointing(observation)))
        case .ambiguous(let first, let second):
            decisions.append(
                .ambiguous(
                    actorID: first.actorID,
                    candidates: [.pointing(first), .pointing(second)]
                )
            )
        }
    }

    private func appendActiveCancellations(
        actorID: ActorID,
        timestamp: VisionTimestamp,
        state: inout ActorRecognitionState,
        decisions: inout [RecognitionDecision]
    ) throws(ActionRecognitionError) {
        if let swipe = try state.swipeRecognizer.cancel(
            actorID: actorID,
            timestamp: timestamp
        ) {
            decisions.append(.recognized(.gesture(swipe)))
        }
        let rotary = try state.rotaryRecognizer.cancel(
            actorID: actorID,
            timestamp: timestamp
        )
        append(rotary: rotary, decisions: &decisions)
    }

    /// Resolves rotary and swipe against each other at the moment either one
    /// commits.
    ///
    /// Only a `.ended` phase counts as a commitment, because only there does a
    /// gesture carry a direction. But a commitment cannot be awarded simply for
    /// arriving first: the two gestures end on different conditions — the swipe
    /// when the hand stops travelling, the rotary after
    /// `rotaryEndHoldSamples` still frames — so which one reaches `.ended`
    /// first on a motion that is genuinely both is an accident of those rules,
    /// not a measure of what the actor did. Moving the decision from `.began`
    /// to `.ended` without comparing evidence would only relocate
    /// first-past-the-post.
    ///
    /// So a commitment is always weighed against whatever the rival holds,
    /// committed or not, in the one unit that makes them comparable: evidence
    /// as a multiple of the gesture's own commitment threshold. A rival still
    /// in flight has to be *strictly* stronger to take the frame — a decision
    /// in hand outranks a promise of one — and when it does, the commitment is
    /// demoted to a cancellation and the rival is left running to reach its own
    /// `.ended` later. Whoever loses forfeits accumulated evidence, so a
    /// demotion is never a pause that resumes mid-gesture.
    private func arbitrate(
        rotary: RotaryRecognitionResult,
        swipe: GestureObservation?,
        actorID: ActorID,
        timestamp: VisionTimestamp,
        state: inout ActorRecognitionState,
        decisions: inout [RecognitionDecision]
    ) throws(ActionRecognitionError) {
        let rotaryEvidence = rotary.committedEvidenceRatio(
            budget: budget,
            configuration: configuration
        )
        let committedSwipe = swipe.flatMap { $0.phase == .ended ? $0 : nil }
        switch (rotaryEvidence, committedSwipe) {
        case (.some(let rotaryRatio), .some(let committed)):
            let swipeRatio = committed.evidenceRatio(
                budget: budget,
                configuration: configuration
            )
            if rotaryRatio >= swipeRatio {
                append(rotary: rotary, decisions: &decisions)
                state.swipeRecognizer.reset()
                let demotedSwipe = try demoted(committed)
                decisions.append(.recognized(.gesture(demotedSwipe)))
            } else {
                state.rotaryRecognizer.reset()
                try appendDemoted(rotary: rotary, decisions: &decisions)
                decisions.append(.recognized(.gesture(committed)))
            }
        case (.some(let rotaryRatio), nil):
            // The swipe is silent on this frame or reported progress only. That
            // says nothing about how much travel it is holding, so ask it.
            if let swipeRatio = state.swipeRecognizer.inFlightEvidenceRatio,
               swipeRatio > rotaryRatio {
                try appendDemoted(rotary: rotary, decisions: &decisions)
                state.rotaryRecognizer.reset()
                if let swipe {
                    decisions.append(.recognized(.gesture(swipe)))
                }
            } else {
                append(rotary: rotary, decisions: &decisions)
                if let swipe {
                    decisions.append(.recognized(.gesture(swipe)))
                }
                if let cancellation = try state.swipeRecognizer.cancel(
                    actorID: actorID,
                    timestamp: timestamp
                ) {
                    decisions.append(.recognized(.gesture(cancellation)))
                }
            }
        case (nil, .some(let committed)):
            let swipeRatio = committed.evidenceRatio(
                budget: budget,
                configuration: configuration
            )
            // A rotary holding still is a rotary emitting nothing: below
            // `minimumRotaryContinuationStepRadians` it reports no progress at
            // all, and those are exactly the frames on which the hand is also
            // at rest and the swipe commits.
            if let rotaryRatio = state.rotaryRecognizer.inFlightEvidenceRatio,
               rotaryRatio > swipeRatio {
                append(rotary: rotary, decisions: &decisions)
                state.swipeRecognizer.reset()
                decisions.append(.recognized(.gesture(try demoted(committed))))
            } else {
                append(rotary: rotary, decisions: &decisions)
                let cancellation = try state.rotaryRecognizer.cancel(
                    actorID: actorID,
                    timestamp: timestamp
                )
                append(rotary: cancellation, decisions: &decisions)
                decisions.append(.recognized(.gesture(committed)))
            }
        case (nil, nil):
            append(rotary: rotary, decisions: &decisions)
            if let swipe {
                decisions.append(.recognized(.gesture(swipe)))
            }
        }
    }

    private func demoted(
        _ observation: GestureObservation
    ) throws(ActionRecognitionError) -> GestureObservation {
        try GestureObservation(
            actorID: observation.actorID,
            identifier: observation.identifier,
            phase: .cancelled,
            confidence: observation.confidence,
            parameters: observation.parameters.withoutDirection,
            startTimestamp: observation.startTimestamp,
            latestTimestamp: observation.latestTimestamp,
            correlationID: observation.correlationID,
            recognizerRevision: observation.recognizerRevision
        )
    }

    private func appendDemoted(
        rotary: RotaryRecognitionResult,
        decisions: inout [RecognitionDecision]
    ) throws(ActionRecognitionError) {
        switch rotary {
        case .noMatch:
            break
        case .recognized(let observation):
            decisions.append(.recognized(.gesture(try demoted(observation))))
        case .ambiguous(let first, let second):
            let demotedFirst = try demoted(first)
            let demotedSecond = try demoted(second)
            decisions.append(
                .ambiguous(
                    actorID: first.actorID,
                    candidates: [
                        .gesture(demotedFirst),
                        .gesture(demotedSecond)
                    ]
                )
            )
        }
    }

    private func append(
        rotary: RotaryRecognitionResult,
        decisions: inout [RecognitionDecision]
    ) {
        switch rotary {
        case .noMatch:
            break
        case .recognized(let observation):
            decisions.append(.recognized(.gesture(observation)))
        case .ambiguous(let first, let second):
            decisions.append(
                .ambiguous(
                    actorID: first.actorID,
                    candidates: [.gesture(first), .gesture(second)]
                )
            )
        }
    }

    private func pruneRetiredActors(nowSeconds: Double) {
        guard !retiredTrackAssociations.isEmpty else { return }
        var index = retiredTrackAssociations.count
        while index > 0 {
            index -= 1
            guard retiredTrackAssociations[index].expiresAtSeconds <
                    nowSeconds else {
                continue
            }
            let actorID = retiredTrackAssociations.remove(at: index).actorID
            let isRetiredElsewhere = retiredTrackAssociations.contains {
                $0.actorID == actorID
            }
            let isActive = activeTrackAssociations.contains {
                $0.actorID == actorID
            }
            if !isRetiredElsewhere, !isActive,
               let actorStateIndex = actorStates.firstIndex(where: {
                   $0.actorID == actorID
               }) {
                actorStates.remove(at: actorStateIndex)
            }
        }
    }

    private func allocateCorrelationID() -> GestureCorrelationID {
        defer { nextCorrelationSequence += 1 }
        return GestureCorrelationID(
            sessionID: id,
            sequence: nextCorrelationSequence
        )
    }
}

private extension GestureObservation {
    /// Evidence carried by this observation, expressed as a multiple of its own
    /// commitment threshold so that gestures measured in different units —
    /// travel versus rotation — can be ranked against each other.
    func evidenceRatio(
        budget: RecognitionBudgetProfile,
        configuration: ReferenceRecognizerConfiguration
    ) -> Float {
        parameters.evidenceRatio(
            swipeMinimumDisplacement: budget.minimumHorizontalDisplacement,
            rotaryMinimumAngularDeltaRadians:
                configuration.minimumRotaryAngularDeltaRadians
        )
    }

    func committedEvidenceRatio(
        budget: RecognitionBudgetProfile,
        configuration: ReferenceRecognizerConfiguration
    ) -> Float? {
        guard phase == .ended else { return nil }
        return evidenceRatio(budget: budget, configuration: configuration)
    }
}

private extension RotaryRecognitionResult {
    func committedEvidenceRatio(
        budget: RecognitionBudgetProfile,
        configuration: ReferenceRecognizerConfiguration
    ) -> Float? {
        switch self {
        case .noMatch:
            return nil
        case .recognized(let observation):
            return observation.committedEvidenceRatio(
                budget: budget,
                configuration: configuration
            )
        case .ambiguous(let first, let second):
            let left = first.committedEvidenceRatio(
                budget: budget,
                configuration: configuration
            )
            let right = second.committedEvidenceRatio(
                budget: budget,
                configuration: configuration
            )
            switch (left, right) {
            case (.some(let left), .some(let right)):
                return max(left, right)
            case (.some(let left), nil):
                return left
            case (nil, .some(let right)):
                return right
            case (nil, nil):
                return nil
            }
        }
    }
}
