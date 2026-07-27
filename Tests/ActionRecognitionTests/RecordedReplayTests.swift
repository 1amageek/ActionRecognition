import ActionRecognition
import OpenCoreMedia
import OpenVision
import Testing

/// Replays recorded inference output through the real session.
///
/// The synthetic trajectories elsewhere in this suite check that the state
/// machine is well formed. They cannot check whether it is right, because they
/// were written by the same hand that wrote the recognizer. These runs were
/// not: each one is motion a person actually performed, and the expectations
/// are what a user would say happened, fixed before the recognizer was
/// changed to satisfy them.
@Suite("Recorded run replay")
struct RecordedReplayTests {
    @Test("A throw commits the direction of the throw, not of the wind-up")
    func throwLeftCommitsLeft() async throws {
        // A right-handed throw across the body. The wrist loads rightward, then
        // travels left. The wind-up is slower than the throw, which is the only
        // thing separating them: both are one-way travel of comparable size.
        let committed = try await replay(.ipnHandG06)
        #expect(committed.count == 1)
        #expect(committed.first?.direction == .left)
    }

    @Test("A throw in the other direction commits the other direction")
    func throwRightCommitsRight() async throws {
        let committed = try await replay(.ipnHandTemporalM4)
        #expect(committed.count == 1)
        #expect(committed.first?.direction == .right)
    }

    @Test("A non-swipe gesture emits no swipe")
    func nonSwipeStaysSilent() async throws {
        #expect(try await replay(.ipnHandD0X).isEmpty)
    }

    @Test("Wrist motion within a pointing gesture is not a swipe")
    func pointingIsNotASwipe() async throws {
        // Recorded while the actor pointed at the camera. The wrist moves far
        // enough to clear `minimumHorizontalDisplacement`; it never moves fast
        // enough to be ballistic.
        #expect(try await replay(.ipnHandB0BPointing).isEmpty)
    }

    @Test("Replayed gestures keep one correlated lifecycle each")
    func replayedLifecyclesAreWellFormed() async throws {
        for run in [RecordedRun.ipnHandG06, .ipnHandTemporalM4] {
            let observations = try await replayObservations(run)
            let swipes = observations.filter { $0.identifier == .horizontalSwipe }
            #expect(Set(swipes.map(\.correlationID)).count == 1, "\(run.identifier)")
            #expect(swipes.first?.phase == .began, "\(run.identifier)")
            #expect(swipes.last?.phase == .ended, "\(run.identifier)")
            #expect(
                swipes.dropFirst().dropLast().allSatisfy { $0.phase == .changed },
                "\(run.identifier)"
            )
            // Direction is a commitment, so it appears exactly once, at the end.
            #expect(
                swipes.dropLast().allSatisfy { !$0.parameters.hasCommittedDirection },
                "\(run.identifier)"
            )
        }
    }

    // MARK: - Replay

    private func replay(
        _ run: RecordedRun
    ) async throws -> [HorizontalSwipeParameters] {
        try await replayObservations(run).compactMap { observation in
            guard observation.phase == .ended,
                  case .horizontalSwipe(let parameters) = observation.parameters
            else {
                return nil
            }
            return parameters
        }
    }

    private func replayObservations(
        _ run: RecordedRun
    ) async throws -> [GestureObservation] {
        let session = RecognitionSession(
            id: RecognitionSessionID(high: 7, low: 9),
            budget: try .lumeProofV1()
        )
        var observations: [GestureObservation] = []
        for (offset, wrists) in run.frames.enumerated() {
            let frame = offset + 1
            let update = try HumanBodyPoseTrackingUpdate(
                frameID: VisionFrameID(
                    source: run.identifier,
                    sequence: UInt64(frame)
                ),
                timestamp: try timestamp(frame: frame),
                wasAnalyzed: true,
                observations: [try track(run: run, frame: frame, wrists: wrists)],
                endedTrackIDs: []
            )
            let recognition = try await session.process(update)
            observations.append(contentsOf: recognition.decisions.compactMap {
                guard case .recognized(.gesture(let observation)) = $0 else {
                    return nil
                }
                return observation
            })
        }
        await session.shutdown()
        return observations
    }

    private func track(
        run: RecordedRun,
        frame: Int,
        wrists: [RecordedRun.Wrist]
    ) throws -> TrackedHumanBodyPoseObservation {
        let timestamp = try timestamp(frame: frame)
        var joints: [HumanBodyPoseObservation.JointName: Joint] = [:]
        joints.reserveCapacity(wrists.count)
        for wrist in wrists {
            let name: HumanBodyPoseObservation.JointName =
                wrist.handedness == .left ? .leftWrist : .rightWrist
            joints[name] = try Joint(
                location: NormalizedPoint(x: wrist.x, y: wrist.y),
                jointName: name.rawValue,
                confidence: wrist.confidence
            )
        }
        // The recording carries per-joint confidence but no pose-level
        // confidence, so the strongest joint stands in for it. Nothing on the
        // swipe path reads it; the wrist confidences, which are recorded, are
        // what gate the joints.
        let poseConfidence = wrists.map(\.confidence).max() ?? 0
        let pose = try HumanBodyPoseObservation(
            id: VisionObservationID(high: UInt64(frame), low: 1),
            confidence: poseConfidence,
            timeRange: nil,
            originatingRequestDescriptor: nil,
            joints: joints,
            provenance: VisionObservationProvenance(
                frameID: VisionFrameID(
                    source: run.identifier,
                    sequence: UInt64(frame)
                ),
                timestamp: timestamp,
                coordinateSpace: .normalizedImage(source: run.identifier),
                calibration: nil,
                transformRevision: nil
            )
        )
        let reference = try VisionTrackReference(
            id: VisionTrackID(
                sessionID: VisionTrackingSessionID(high: 1, low: 2),
                epoch: 1,
                sequence: 1
            ),
            source: run.identifier,
            state: frame == 1 ? .new : .continued,
            firstObservationTimestamp: try self.timestamp(frame: 1),
            latestObservationTimestamp: timestamp,
            confidence: poseConfidence,
            observationCount: UInt64(frame),
            missedAnalysisCountBeforeObservation: 0,
            predecessorTrackID: nil
        )
        return TrackedHumanBodyPoseObservation(pose: pose, track: reference)
    }

    private func timestamp(frame: Int) throws -> VisionTimestamp {
        try VisionTimestamp(
            time: CMTime(value: Int64(frame), timescale: 30),
            clockDomain: VisionClockDomain(
                id: "recorded",
                epoch: 1,
                kind: .deviceMonotonic
            )
        )
    }
}
