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

                let rotary = try actorState.rotaryRecognizer.process(
                    sample: sample,
                    actorID: association.actorID,
                    nextCorrelationID: allocateCorrelationID
                )
                if rotary.hasObservation {
                    if actorState.swipeRecognizer.isActive,
                       let cancellation = try actorState.swipeRecognizer.cancel(
                           actorID: association.actorID,
                           timestamp: update.timestamp
                       ) {
                        decisions.append(.recognized(.gesture(cancellation)))
                    } else {
                        actorState.swipeRecognizer.reset()
                    }
                    append(rotary: rotary, decisions: &decisions)
                } else {
                    let swipe = try actorState.swipeRecognizer.process(
                        sample: sample.temporalSample,
                        actorID: association.actorID,
                        nextCorrelationID: allocateCorrelationID
                    )
                    if let swipe {
                        decisions.append(.recognized(.gesture(swipe)))
                    }
                }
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

private extension RotaryRecognitionResult {
    var hasObservation: Bool {
        switch self {
        case .noMatch:
            false
        case .recognized, .ambiguous:
            true
        }
    }
}
