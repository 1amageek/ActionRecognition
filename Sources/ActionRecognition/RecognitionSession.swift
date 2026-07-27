import OpenVision

public actor RecognitionSession {
    public let id: RecognitionSessionID
    public let budget: RecognitionBudgetProfile

    private var actorByTrackID: [VisionTrackID: ActorID] = [:]
    private var activeTrackIDsByActor: [ActorID: Set<VisionTrackID>] = [:]
    private var stateByActor: [ActorID: ActorRecognitionState] = [:]
    private var lastTimestamp: VisionTimestamp?
    private var lastFrameID: VisionFrameID?
    private var nextActorSequence: UInt64 = 1
    private var nextCorrelationSequence: UInt64 = 1
    private var isShutDown = false

    public init(id: RecognitionSessionID, budget: RecognitionBudgetProfile) {
        self.id = id
        self.budget = budget
    }

    public func process(
        _ update: HumanBodyPoseTrackingUpdate
    ) throws(ActionRecognitionError) -> RecognitionUpdate {
        guard !isShutDown else { throw .shutDown }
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
        lastTimestamp = update.timestamp
        lastFrameID = update.frameID

        var associations: [ActorAssociation] = []
        var decisions: [RecognitionDecision] = []
        associations.reserveCapacity(update.observations.count)
        decisions.reserveCapacity(update.observations.count + update.endedTrackIDs.count)

        for observation in update.observations {
            let association = try association(for: observation.track)
            associations.append(association)
            guard var actorState = stateByActor[association.actorID] else {
                throw .resourceExhausted(maximumActors: budget.maximumActors)
            }
            let sample = CompactPoseSample(
                observation: observation.pose,
                timestamp: update.timestamp,
                minimumJointConfidence: budget.minimumJointConfidence
            )
            actorState.window.append(sample)
            actorState.window.removeSamples(
                olderThan: update.timestamp.time.seconds
                    - budget.maximumHistoryDurationSeconds
            )
            let gesture = try actorState.swipeRecognizer.process(
                sample: sample,
                actorID: association.actorID,
                nextCorrelationID: allocateCorrelationID
            )
            stateByActor[association.actorID] = actorState
            if let gesture {
                decisions.append(.recognized(gesture))
            } else {
                decisions.append(.noMatch(actorID: association.actorID))
            }
        }

        for trackID in update.endedTrackIDs {
            guard let actorID = actorByTrackID.removeValue(forKey: trackID) else {
                continue
            }
            activeTrackIDsByActor[actorID]?.remove(trackID)
            guard activeTrackIDsByActor[actorID]?.isEmpty != false,
                  var actorState = stateByActor.removeValue(forKey: actorID) else {
                continue
            }
            activeTrackIDsByActor.removeValue(forKey: actorID)
            if let cancellation = try actorState.swipeRecognizer.cancel(
                actorID: actorID,
                timestamp: update.timestamp
            ) {
                decisions.append(.recognized(cancellation))
            }
        }

        return RecognitionUpdate(
            frameID: update.frameID,
            timestamp: update.timestamp,
            associations: associations,
            decisions: decisions
        )
    }

    public func diagnostics() throws(ActionRecognitionError) -> RecognitionSessionDiagnostics {
        guard !isShutDown else { throw .shutDown }
        let retainedSampleCount = stateByActor.values.reduce(0) {
            $0 + $1.window.count
        }
        return RecognitionSessionDiagnostics(
            actorCount: stateByActor.count,
            retainedSampleCount: retainedSampleCount,
            maximumRetainedSampleCount: budget.maximumActors
                * budget.maximumSamplesPerActor,
            estimatedRetainedFeatureBytes: retainedSampleCount
                * MemoryLayout<CompactPoseSample>.stride
        )
    }

    public func reset() throws(ActionRecognitionError) {
        guard !isShutDown else { throw .shutDown }
        actorByTrackID.removeAll(keepingCapacity: true)
        activeTrackIDsByActor.removeAll(keepingCapacity: true)
        stateByActor.removeAll(keepingCapacity: true)
        lastTimestamp = nil
        lastFrameID = nil
    }

    public func shutdown() {
        actorByTrackID.removeAll(keepingCapacity: false)
        activeTrackIDsByActor.removeAll(keepingCapacity: false)
        stateByActor.removeAll(keepingCapacity: false)
        lastTimestamp = nil
        lastFrameID = nil
        isShutDown = true
    }

    private func association(
        for track: VisionTrackReference
    ) throws(ActionRecognitionError) -> ActorAssociation {
        if let actorID = actorByTrackID[track.id] {
            return ActorAssociation(
                actorID: actorID,
                trackID: track.id,
                kind: .continued,
                confidence: track.confidence
            )
        }
        if let predecessorTrackID = track.predecessorTrackID,
           let actorID = actorByTrackID[predecessorTrackID] {
            actorByTrackID[track.id] = actorID
            activeTrackIDsByActor[actorID, default: []].insert(track.id)
            return ActorAssociation(
                actorID: actorID,
                trackID: track.id,
                kind: .reassociated,
                confidence: track.confidence
            )
        }
        guard stateByActor.count < budget.maximumActors else {
            throw .resourceExhausted(maximumActors: budget.maximumActors)
        }
        let actorID = ActorID(sessionID: id, sequence: nextActorSequence)
        nextActorSequence += 1
        actorByTrackID[track.id] = actorID
        activeTrackIDsByActor[actorID] = [track.id]
        stateByActor[actorID] = ActorRecognitionState(budget: budget)
        return ActorAssociation(
            actorID: actorID,
            trackID: track.id,
            kind: .created,
            confidence: track.confidence
        )
    }

    private func allocateCorrelationID() -> GestureCorrelationID {
        defer { nextCorrelationSequence += 1 }
        return GestureCorrelationID(
            sessionID: id,
            sequence: nextCorrelationSequence
        )
    }
}
