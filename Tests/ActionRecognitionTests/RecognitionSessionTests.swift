import ActionRecognition
import OpenCoreMedia
import OpenVision
import Testing

@Suite("Recognition session behavior")
struct RecognitionSessionTests {
    @Test("Horizontal wrist motion emits one complete correlated gesture")
    func horizontalSwipe() async throws {
        let session = try makeSession()
        // The travel is followed by four frames of residual jitter: the gesture
        // commits when the hand settles, not when the displacement threshold is
        // first crossed.
        let trajectory: [Float] = [
            0.20, 0.23, 0.31, 0.34, 0.36, 0.365, 0.364, 0.366, 0.365
        ]
        var observations: [GestureObservation] = []
        for (frame, x) in trajectory.enumerated() {
            let update = try fixtureUpdate(
                frame: frame + 1,
                tracks: [fixtureTrack(sequence: 1, frame: frame + 1, x: x)]
            )
            let recognition = try await session.process(update)
            observations.append(contentsOf: recognition.decisions.compactMap {
                guard case .recognized(.gesture(let observation)) = $0 else {
                    return nil
                }
                return observation
            })
        }

        #expect(observations.first?.phase == .began)
        #expect(observations.last?.phase == .ended)
        #expect(observations.dropFirst().dropLast().allSatisfy {
            $0.phase == .changed
        })
        #expect(observations.count >= 3)
        #expect(Set(observations.map(\.correlationID)).count == 1)
        #expect(observations.allSatisfy { $0.identifier == .horizontalSwipe })

        // Direction is a commitment: it exists on `.ended` and nowhere else.
        #expect(observations.dropLast().allSatisfy {
            !$0.parameters.hasCommittedDirection
        })
        guard case .horizontalSwipe(let parameters) =
            observations.last?.parameters else {
            Issue.record("Expected horizontal swipe parameters")
            return
        }
        #expect(parameters.direction == .right)
        #expect(parameters.displacement >= 0.08)
    }

    @Test("A wind-up does not commit the direction of the throw that follows")
    func windUpDoesNotWinOverThrow() async throws {
        let session = try makeSession()
        // Measured shape of a real throw: the hand loads to the right, then
        // travels further to the left. The anchor-and-delta model committed to
        // the wind-up because it crossed the threshold first.
        let trajectory: [Float] = [
            0.50, 0.53, 0.57, 0.60, 0.59, 0.52, 0.44, 0.38, 0.34,
            0.32, 0.315, 0.316, 0.314, 0.315
        ]
        var observations: [GestureObservation] = []
        for (frame, x) in trajectory.enumerated() {
            let recognition = try await session.process(
                fixtureUpdate(
                    frame: frame + 1,
                    tracks: [fixtureTrack(sequence: 1, frame: frame + 1, x: x)]
                )
            )
            observations.append(contentsOf: recognition.decisions.compactMap {
                guard case .recognized(.gesture(let observation)) = $0 else {
                    return nil
                }
                return observation
            })
        }

        let ended = observations.filter { $0.phase == .ended }
        #expect(ended.count == 1)
        guard case .horizontalSwipe(let parameters) = ended.first?.parameters
        else {
            Issue.record("Expected horizontal swipe parameters")
            return
        }
        // The wind-up spans 0.10; the throw spans 0.29. The larger excursion
        // wins, so the committed direction is the throw's.
        #expect(parameters.direction == .left)
    }

    @Test("Vertical motion remains an explicit no-match")
    func verticalNoMatch() async throws {
        let session = try makeSession()
        for (frame, y) in [0.20, 0.27, 0.36, 0.44].enumerated() {
            let recognition = try await session.process(
                fixtureUpdate(
                    frame: frame + 1,
                    tracks: [
                        fixtureTrack(
                            sequence: 1,
                            frame: frame + 1,
                            x: 0.25,
                            y: Float(y)
                        )
                    ]
                )
            )
            #expect(recognition.decisions.allSatisfy {
                guard case .noMatch = $0 else { return false }
                return true
            })
        }
    }

    @Test("Track reacquisition preserves ActorID without aliasing it")
    func reassociation() async throws {
        let session = try makeSession()
        let firstTrackID = VisionTrackID(
            sessionID: trackingSessionID,
            epoch: 1,
            sequence: 1
        )
        let first = try await session.process(
            fixtureUpdate(
                frame: 1,
                tracks: [fixtureTrack(sequence: 1, frame: 1, x: 0.2)]
            )
        )
        let second = try await session.process(
            fixtureUpdate(
                frame: 2,
                tracks: [
                    fixtureTrack(
                        sequence: 2,
                        frame: 2,
                        x: 0.22,
                        predecessorTrackID: firstTrackID
                    )
                ],
                endedTrackIDs: [firstTrackID]
            )
        )

        #expect(first.associations[0].actorID == second.associations[0].actorID)
        #expect(second.associations[0].kind == .reassociated)
        #expect(second.associations[0].actorID.sequence != second.associations[0].trackID.sequence)
    }

    @Test("Temporal storage remains within the configured sample bound")
    func boundedHistory() async throws {
        let session = try makeSession()
        for frame in 1 ... 180 {
            _ = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    tracks: [
                        fixtureTrack(
                            sequence: 1,
                            frame: frame,
                            x: 0.25 + Float(frame % 2) * 0.001
                        )
                    ]
                )
            )
        }
        let diagnostics = try await session.diagnostics()
        let budget = try RecognitionBudgetProfile.lumeProofV1()
        #expect(diagnostics.actorCount == 1)
        #expect(diagnostics.retainedSampleCount <= 64)
        #expect(
            diagnostics.estimatedRetainedFeatureBytes
                <= budget.maximumFeatureBytesPerActor
        )
    }

    @Test("Timestamp order and shutdown fail with typed errors")
    func lifecycleFailures() async throws {
        let session = try makeSession()
        _ = try await session.process(
            fixtureUpdate(
                frame: 2,
                tracks: [fixtureTrack(sequence: 1, frame: 2, x: 0.2)]
            )
        )
        await #expect(throws: ActionRecognitionError.self) {
            _ = try await session.process(
                fixtureUpdate(
                    frame: 1,
                    tracks: [fixtureTrack(sequence: 1, frame: 1, x: 0.2)]
                )
            )
        }
        await session.shutdown()
        await #expect(throws: ActionRecognitionError.shutDown) {
            _ = try await session.process(
                fixtureUpdate(
                    frame: 3,
                    tracks: [fixtureTrack(sequence: 1, frame: 3, x: 0.2)]
                )
            )
        }
    }

    @Test("An active gesture is cancelled when its actor track ends")
    func trackingLossCancellation() async throws {
        let session = try makeSession()
        for (frame, x) in [0.20, 0.23, 0.31].enumerated() {
            _ = try await session.process(
                fixtureUpdate(
                    frame: frame + 1,
                    tracks: [fixtureTrack(sequence: 1, frame: frame + 1, x: Float(x))]
                )
            )
        }
        let trackID = VisionTrackID(
            sessionID: trackingSessionID,
            epoch: 1,
            sequence: 1
        )
        let result = try await session.process(
            fixtureUpdate(frame: 4, tracks: [], endedTrackIDs: [trackID])
        )
        let phases = result.decisions.compactMap { decision -> GesturePhase? in
            guard case .recognized(.gesture(let observation)) = decision else {
                return nil
            }
            return observation.phase
        }
        #expect(phases == [.cancelled])
    }

    @Test("Invalid proof budgets fail before recognition starts")
    func invalidBudget() {
        #expect(throws: ActionRecognitionError.invalidBudget(.actorCount)) {
            _ = try RecognitionBudgetProfile(
                minimumPrecision: 0.95,
                minimumRecall: 0.8,
                maximumFalsePositiveRate: 0.001,
                maximumRecognitionLatencyMilliseconds: 12,
                maximumActors: 0,
                maximumHistoryDurationSeconds: 2,
                maximumSamplesPerActor: 64,
                maximumFeatureBytesPerActor: 8_192,
                maximumAllocationsPerFrame: 1,
                minimumJointConfidence: 0.2,
                minimumHorizontalDisplacement: 0.08,
                maximumVerticalDrift: 0.12,
                maximumGestureDurationSeconds: 1.5,
                maximumInputGapSeconds: 0.25,
                confirmationSampleCount: 2,
                cooldownSeconds: 0.35
            )
        }
        #expect(throws: ActionRecognitionError.invalidBudget(.memory)) {
            _ = try RecognitionBudgetProfile(
                minimumPrecision: 0.99,
                minimumRecall: 0.95,
                maximumFalsePositiveRate: 0.001,
                maximumRecognitionLatencyMilliseconds: 12,
                maximumActors: 4,
                maximumHistoryDurationSeconds: 2,
                maximumSamplesPerActor: 64,
                maximumFeatureBytesPerActor: 8_192,
                maximumAllocationsPerFrame: 1,
                minimumJointConfidence: 0.2,
                minimumHorizontalDisplacement: 0.08,
                maximumVerticalDrift: 0.12,
                maximumGestureDurationSeconds: 1.5,
                maximumInputGapSeconds: 0.25,
                confirmationSampleCount: 2,
                cooldownSeconds: 0.35
            )
        }
    }

    @Test("Observation provenance fails before session state advances")
    func incompatibleObservationProvenance() async throws {
        let session = try makeSession()
        let stalePose = try fixtureTrack(
            sequence: 1,
            frame: 1,
            x: 0.2,
            y: 0.5
        )
        await #expect(
            throws: ActionRecognitionError.incompatibleObservationProvenance
        ) {
            _ = try await session.process(
                fixtureUpdate(frame: 2, tracks: [stalePose])
            )
        }

        let corrected = try await session.process(
            fixtureUpdate(
                frame: 2,
                tracks: [
                    fixtureTrack(
                        sequence: 1,
                        frame: 2,
                        x: 0.2,
                        y: 0.5
                    )
                ]
            )
        )
        #expect(corrected.associations.count == 1)
    }

    @Test("Actor capacity failure does not retain a partial frame")
    func actorCapacityPreflight() async throws {
        let session = try makeSession()
        var tracks: [TrackedHumanBodyPoseObservation] = []
        tracks.reserveCapacity(5)
        for sequence in 1 ... 5 {
            tracks.append(
                try fixtureTrack(
                    sequence: UInt64(sequence),
                    frame: 1,
                    x: Float(sequence) * 0.1,
                    y: 0.5
                )
            )
        }

        await #expect(
            throws: ActionRecognitionError.resourceExhausted(maximumActors: 4)
        ) {
            _ = try await session.process(
                fixtureUpdate(frame: 1, tracks: tracks)
            )
        }
        let diagnostics = try await session.diagnostics()
        #expect(diagnostics.actorCount == 0)
        #expect(diagnostics.retainedSampleCount == 0)
    }

    private func makeSession() throws -> RecognitionSession {
        RecognitionSession(
            id: RecognitionSessionID(high: 7, low: 9),
            budget: try .lumeProofV1()
        )
    }

    private func fixtureUpdate(
        frame: Int,
        tracks: [TrackedHumanBodyPoseObservation],
        endedTrackIDs: [VisionTrackID] = []
    ) throws -> HumanBodyPoseTrackingUpdate {
        try HumanBodyPoseTrackingUpdate(
            frameID: VisionFrameID(source: "fixture", sequence: UInt64(frame)),
            timestamp: fixtureTimestamp(frame: frame),
            wasAnalyzed: true,
            observations: tracks,
            endedTrackIDs: endedTrackIDs
        )
    }

    private func fixtureTrack(
        sequence: UInt64,
        frame: Int,
        x: Float,
        y: Float = 0.5,
        predecessorTrackID: VisionTrackID? = nil
    ) throws -> TrackedHumanBodyPoseObservation {
        let timestamp = try fixtureTimestamp(frame: frame)
        let wrist = try Joint(
            location: NormalizedPoint(x: x, y: y),
            jointName: HumanBodyPoseObservation.JointName.rightWrist.rawValue,
            confidence: 0.95
        )
        let pose = try HumanBodyPoseObservation(
            id: VisionObservationID(high: UInt64(frame), low: sequence),
            confidence: 0.95,
            timeRange: nil,
            originatingRequestDescriptor: nil,
            joints: [.rightWrist: wrist],
            provenance: VisionObservationProvenance(
                frameID: VisionFrameID(source: "fixture", sequence: UInt64(frame)),
                timestamp: timestamp,
                coordinateSpace: .normalizedImage(source: "fixture"),
                calibration: nil,
                transformRevision: nil
            )
        )
        let trackID = VisionTrackID(
            sessionID: trackingSessionID,
            epoch: 1,
            sequence: sequence
        )
        let reference = try VisionTrackReference(
            id: trackID,
            source: "fixture",
            state: predecessorTrackID == nil ? (frame == 1 ? .new : .continued) : .reacquired,
            firstObservationTimestamp: try fixtureTimestamp(frame: 1),
            latestObservationTimestamp: timestamp,
            confidence: 0.95,
            observationCount: UInt64(frame),
            missedAnalysisCountBeforeObservation: 0,
            predecessorTrackID: predecessorTrackID
        )
        return TrackedHumanBodyPoseObservation(pose: pose, track: reference)
    }

    private func fixtureTimestamp(frame: Int) throws -> VisionTimestamp {
        try VisionTimestamp(
            time: CMTime(value: Int64(frame), timescale: 30),
            clockDomain: clockDomain
        )
    }

    private var clockDomain: VisionClockDomain {
        VisionClockDomain(id: "fixture", epoch: 1, kind: .deviceMonotonic)
    }

    private var trackingSessionID: VisionTrackingSessionID {
        VisionTrackingSessionID(high: 1, low: 2)
    }
}
