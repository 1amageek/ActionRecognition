import ActionRecognition
import OpenCoreMedia
import OpenVision
import Testing

@Suite("Reference recognizer behavior")
struct ReferenceRecognizerTests {
    @Test("Stable extended arm emits pointing with source provenance")
    func stablePointing() async throws {
        let session = try makeSession()
        var pointing: [PointingObservation] = []
        for frame in 1 ... 3 {
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: rightPointingJoints()
                        )
                    ]
                )
            )
            pointing.append(contentsOf: update.decisions.compactMap {
                guard case .recognized(.pointing(let observation)) = $0 else {
                    return nil
                }
                return observation
            })
        }

        #expect(pointing.count == 1)
        #expect(pointing[0].handedness == .right)
        #expect(pointing[0].direction.x > 0.99)
        #expect(abs(pointing[0].direction.y) < 0.01)
        #expect(pointing[0].provenance.frameID?.sequence == 3)
        #expect(pointing[0].provenance.coordinateSpace.source == "fixture")
    }

    @Test("Pointing stability does not span an excessive input gap")
    func pointingInputGap() async throws {
        let session = try makeSession()
        var recognizedPointing = false
        for frame in [1, 20, 21] {
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: rightPointingJoints()
                        )
                    ]
                )
            )
            recognizedPointing = recognizedPointing || update.decisions.contains {
                guard case .recognized(.pointing) = $0 else { return false }
                return true
            }
        }
        #expect(!recognizedPointing)
    }

    @Test("Index-finger evidence refines the arm pointing ray")
    func fingerPointing() async throws {
        let session = try makeSession()
        var observations: [PointingObservation] = []
        for frame in 1 ... 3 {
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: rightPointingJoints(),
                            rightHand: fixturePointingHand(frame: frame)
                        )
                    ]
                )
            )
            observations.append(contentsOf: update.decisions.compactMap {
                guard case .recognized(.pointing(let pointing)) = $0 else {
                    return nil
                }
                return pointing
            })
        }

        #expect(observations.count == 1)
        #expect(observations[0].evidenceKind == .indexFinger)
        #expect(observations[0].origin.x > 0.80)
        #expect(observations[0].direction.x > 0.99)
    }

    @Test("A bent arm does not become pointing evidence")
    func bentArmIsNotPointing() async throws {
        let session = try makeSession()
        var recognizedPointing = false
        for frame in 1 ... 5 {
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: bentArmJoints()
                        )
                    ]
                )
            )
            recognizedPointing = recognizedPointing || update.decisions.contains {
                if case .recognized(.pointing) = $0 { return true }
                return false
            }
        }
        #expect(!recognizedPointing)
    }

    @Test("Equally credible divergent arms remain explicitly ambiguous")
    func ambiguousPointing() async throws {
        let session = try makeSession()
        var lastUpdate: RecognitionUpdate?
        for frame in 1 ... 3 {
            lastUpdate = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: divergentPointingJoints()
                        )
                    ]
                )
            )
        }
        guard let decision = lastUpdate?.decisions.first(where: {
            if case .ambiguous = $0 { return true }
            return false
        }) else {
            Issue.record("Expected ambiguous pointing evidence")
            return
        }
        guard case .ambiguous(let actorID, let candidates) = decision else {
            return
        }
        #expect(candidates.count == 2)
        #expect(candidates.allSatisfy { $0.actorID == actorID })
        #expect(candidates.allSatisfy {
            if case .pointing = $0 { return true }
            return false
        })
    }

    @Test("Single-hand orientation change emits one rotary lifecycle")
    func rotaryManipulation() async throws {
        let session = try makeSession()
        // Hand axis of constant length 0.08 at 0.00, 0.30, 0.60 and 0.90 rad,
        // then held. 0.30 rad per frame is ~515 deg/s at 30 fps: inside the
        // per-step plausibility bound, so commitment still takes two frames of
        // agreeing evidence.
        let vectors: [(Float, Float)] = [
            (0.080_000, 0.000_000),
            (0.076_427, 0.023_642),
            (0.066_027, 0.045_171),
            (0.049_729, 0.062_666),
            (0.049_729, 0.062_666),
            (0.049_729, 0.062_666),
        ]
        var gestures: [GestureObservation] = []
        for (offset, vector) in vectors.enumerated() {
            let frame = offset + 1
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: rotaryBodyJoints(),
                            rightHand: fixtureHand(
                                handedness: .right,
                                frame: frame,
                                axis: vector
                            )
                        )
                    ]
                )
            )
            gestures.append(contentsOf: update.decisions.compactMap {
                guard case .recognized(.gesture(let gesture)) = $0,
                      gesture.identifier == .rotaryManipulation else {
                    return nil
                }
                return gesture
            })
        }

        #expect(gestures.map(\.phase) == [.began, .changed, .ended])
        #expect(Set(gestures.map(\.correlationID)).count == 1)
        #expect(gestures.dropLast().allSatisfy {
            !$0.parameters.hasCommittedDirection
        })
        guard case .rotaryManipulation(let parameters) =
            gestures.last?.parameters else {
            Issue.record("Expected rotary parameters")
            return
        }
        #expect(parameters.direction == .counterclockwise)
        #expect(parameters.signedAngularDeltaRadians > 0.80)
        #expect(parameters.angularVelocityRadiansPerSecond > 0)
    }

    @Test("Stationary hand orientation does not emit rotary manipulation")
    func stationaryHandIsNotRotary() async throws {
        let session = try makeSession()
        var recognizedRotary = false
        for frame in 1 ... 8 {
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: rotaryBodyJoints(),
                            rightHand: fixtureHand(
                                handedness: .right,
                                frame: frame,
                                axis: (0.08, 0)
                            )
                        )
                    ]
                )
            )
            recognizedRotary = recognizedRotary || update.decisions.contains {
                guard case .recognized(.gesture(let gesture)) = $0 else {
                    return false
                }
                return gesture.identifier == .rotaryManipulation
            }
        }
        #expect(!recognizedRotary)
    }

    @Test("Hand-center drift cancels an active rotary manipulation")
    func rotaryCenterDriftCancels() async throws {
        let session = try makeSession()
        let samples: [((Float, Float), (Float, Float))] = [
            ((0.50, 0.50), (0.080_000, 0.000_000)),
            ((0.50, 0.50), (0.076_427, 0.023_642)),
            ((0.50, 0.50), (0.066_027, 0.045_171)),
            ((0.70, 0.50), (0.049_729, 0.062_666)),
        ]
        var phases: [GesturePhase] = []
        for (offset, sample) in samples.enumerated() {
            let frame = offset + 1
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: rotaryBodyJoints(),
                            rightHand: fixtureHand(
                                handedness: .right,
                                frame: frame,
                                wrist: sample.0,
                                axis: sample.1
                            )
                        )
                    ]
                )
            )
            phases.append(contentsOf: update.decisions.compactMap {
                guard case .recognized(.gesture(let gesture)) = $0,
                      gesture.identifier == .rotaryManipulation else {
                    return nil
                }
                return gesture.phase
            })
        }
        #expect(phases == [.began, .cancelled])
    }

    @Test("Crossed-arm cancel pose emits once until released")
    func explicitCancel() async throws {
        let session = try makeSession()
        var cancellations: [GestureObservation] = []
        for frame in 1 ... 5 {
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: crossedArmJoints()
                        )
                    ]
                )
            )
            cancellations.append(contentsOf: update.decisions.compactMap {
                guard case .recognized(.gesture(let gesture)) = $0,
                      gesture.identifier == .cancel else {
                    return nil
                }
                return gesture
            })
        }

        #expect(cancellations.count == 1)
        #expect(cancellations[0].phase == .ended)
        #expect(cancellations[0].parameters == .cancel(reason: .explicitPose))
    }

    @Test("Cancel hold does not span an excessive input gap")
    func cancelInputGap() async throws {
        let session = try makeSession()
        var recognizedCancel = false
        for frame in [1, 20, 21] {
            let update = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: crossedArmJoints()
                        )
                    ]
                )
            )
            recognizedCancel = recognizedCancel || update.decisions.contains {
                guard case .recognized(.gesture(let gesture)) = $0,
                      gesture.identifier == .cancel else {
                    return false
                }
                return true
            }
        }
        #expect(!recognizedCancel)
    }

    @Test("Two actors keep independent pointing histories")
    func multiActorSeparation() async throws {
        let session = try makeSession()
        var lastUpdate: RecognitionUpdate?
        for frame in 1 ... 3 {
            lastUpdate = try await session.process(
                fixtureUpdate(
                    frame: frame,
                    poses: [
                        fixturePose(
                            sequence: 1,
                            frame: frame,
                            joints: rightPointingJoints()
                        ),
                        fixturePose(
                            sequence: 2,
                            frame: frame,
                            joints: leftPointingJoints()
                        ),
                    ]
                )
            )
        }
        let observations: [PointingObservation] = lastUpdate?.decisions.compactMap {
            guard case .recognized(.pointing(let pointing)) = $0 else {
                return nil
            }
            return pointing
        } ?? []
        #expect(observations.count == 2)
        #expect(Set(observations.map(\.actorID)).count == 2)
        #expect(observations.contains { $0.direction.x > 0.99 })
        #expect(observations.contains { $0.direction.x < -0.99 })
    }

    @Test("Reassociation works across a later frame within the grace interval")
    func delayedReassociation() async throws {
        let session = try makeSession()
        let first = try await session.process(
            fixtureUpdate(
                frame: 1,
                poses: [fixturePose(sequence: 1, frame: 1, joints: [:])]
            )
        )
        let firstTrackID = trackID(sequence: 1)
        _ = try await session.process(
            fixtureUpdate(frame: 2, poses: [], endedTrackIDs: [firstTrackID])
        )
        let third = try await session.process(
            fixtureUpdate(
                frame: 3,
                poses: [
                    fixturePose(
                        sequence: 2,
                        frame: 3,
                        joints: [:],
                        predecessorTrackID: firstTrackID
                    )
                ]
            )
        )

        #expect(first.associations[0].actorID == third.associations[0].actorID)
        #expect(third.associations[0].kind == .reassociated)
    }

    @Test("Expired track evidence creates a new actor")
    func expiredReassociation() async throws {
        let session = try makeSession()
        let first = try await session.process(
            fixtureUpdate(
                frame: 1,
                poses: [fixturePose(sequence: 1, frame: 1, joints: [:])]
            )
        )
        let firstTrackID = trackID(sequence: 1)
        _ = try await session.process(
            fixtureUpdate(frame: 2, poses: [], endedTrackIDs: [firstTrackID])
        )
        let later = try await session.process(
            fixtureUpdate(
                frame: 20,
                poses: [
                    fixturePose(
                        sequence: 2,
                        frame: 20,
                        joints: [:],
                        predecessorTrackID: firstTrackID
                    )
                ]
            )
        )

        #expect(first.associations[0].actorID != later.associations[0].actorID)
        #expect(later.associations[0].kind == .created)
    }

    @Test("Provider exposes only its implemented capabilities")
    func providerCapabilities() async throws {
        let provider = ReferenceActionRecognitionProvider()
        #expect(provider.descriptor.kind == .ruleBased)
        #expect(provider.descriptor.capabilities.count == 4)
        #expect(provider.descriptor.capabilities.contains(.pointing))
        #expect(provider.descriptor.capabilities.contains(.horizontalSwipe))
        #expect(provider.descriptor.capabilities.contains(.rotaryManipulation))
        #expect(provider.descriptor.capabilities.contains(.explicitCancel))
        let session = try await provider.makeSession(
            id: RecognitionSessionID(high: 11, low: 12),
            budget: .lumeProofV1()
        )
        _ = try await session.diagnostics()
        await session.shutdown()
        await #expect(throws: ActionRecognitionError.shutDown) {
            _ = try await session.diagnostics()
        }
        await provider.shutdown()
        await #expect(throws: ActionRecognitionError.providerUnavailable) {
            _ = try await provider.makeSession(
                id: RecognitionSessionID(high: 11, low: 13),
                budget: .lumeProofV1()
            )
        }
    }

    private func makeSession() throws -> RecognitionSession {
        RecognitionSession(
            id: RecognitionSessionID(high: 13, low: 17),
            budget: try .lumeProofV1()
        )
    }

    private func fixtureUpdate(
        frame: Int,
        poses: [TrackedHumanBodyPoseObservation],
        endedTrackIDs: [VisionTrackID] = []
    ) throws -> HumanBodyPoseTrackingUpdate {
        try HumanBodyPoseTrackingUpdate(
            frameID: VisionFrameID(source: "fixture", sequence: UInt64(frame)),
            timestamp: timestamp(frame: frame),
            wasAnalyzed: true,
            observations: poses,
            endedTrackIDs: endedTrackIDs
        )
    }

    private func fixturePose(
        sequence: UInt64,
        frame: Int,
        joints: [HumanBodyPoseObservation.JointName: NormalizedPoint],
        leftHand: HumanHandPoseObservation? = nil,
        rightHand: HumanHandPoseObservation? = nil,
        predecessorTrackID: VisionTrackID? = nil
    ) throws -> TrackedHumanBodyPoseObservation {
        var observations: [HumanBodyPoseObservation.JointName: Joint] = [:]
        observations.reserveCapacity(joints.count)
        for (name, location) in joints {
            observations[name] = try Joint(
                location: location,
                jointName: name.rawValue,
                confidence: 0.95
            )
        }
        let frameID = VisionFrameID(source: "fixture", sequence: UInt64(frame))
        let frameTimestamp = try timestamp(frame: frame)
        let pose = try HumanBodyPoseObservation(
            id: VisionObservationID(high: UInt64(frame), low: sequence),
            confidence: 0.95,
            timeRange: nil,
            originatingRequestDescriptor: nil,
            joints: observations,
            leftHand: leftHand,
            rightHand: rightHand,
            provenance: VisionObservationProvenance(
                frameID: frameID,
                timestamp: frameTimestamp,
                coordinateSpace: .normalizedImage(source: "fixture"),
                calibration: VisionCalibrationReference(id: "camera", revision: 4),
                transformRevision: VisionCoordinateTransformRevision(rawValue: 6)
            )
        )
        let reference = try VisionTrackReference(
            id: trackID(sequence: sequence),
            source: "fixture",
            state: predecessorTrackID == nil
                ? (frame == 1 ? .new : .continued)
                : .reacquired,
            firstObservationTimestamp: timestamp(frame: 1),
            latestObservationTimestamp: frameTimestamp,
            confidence: 0.95,
            observationCount: UInt64(frame),
            missedAnalysisCountBeforeObservation: 0,
            predecessorTrackID: predecessorTrackID
        )
        return TrackedHumanBodyPoseObservation(pose: pose, track: reference)
    }

    private func rightPointingJoints()
        throws -> [HumanBodyPoseObservation.JointName: NormalizedPoint] {
        [
            .rightShoulder: try point(0.40, 0.50),
            .rightElbow: try point(0.52, 0.50),
            .rightWrist: try point(0.68, 0.50),
        ]
    }

    private func leftPointingJoints()
        throws -> [HumanBodyPoseObservation.JointName: NormalizedPoint] {
        [
            .leftShoulder: try point(0.60, 0.50),
            .leftElbow: try point(0.48, 0.50),
            .leftWrist: try point(0.32, 0.50),
        ]
    }

    private func divergentPointingJoints()
        throws -> [HumanBodyPoseObservation.JointName: NormalizedPoint] {
        [
            .leftShoulder: try point(0.40, 0.50),
            .leftElbow: try point(0.28, 0.50),
            .leftWrist: try point(0.12, 0.50),
            .rightShoulder: try point(0.60, 0.50),
            .rightElbow: try point(0.72, 0.50),
            .rightWrist: try point(0.88, 0.50),
        ]
    }

    private func rotaryBodyJoints()
        throws -> [HumanBodyPoseObservation.JointName: NormalizedPoint] {
        [
            .rightWrist: try point(0.50, 0.50),
        ]
    }

    private func fixtureHand(
        handedness: HumanHandPoseObservation.Chirality,
        frame: Int,
        wrist wristPosition: (Float, Float) = (0.50, 0.50),
        axis: (Float, Float)
    ) throws -> HumanHandPoseObservation {
        let wrist = try point(wristPosition.0, wristPosition.1)
        let middle = try point(
            wristPosition.0 + axis.0,
            wristPosition.1 + axis.1
        )
        let joints: [HumanHandPoseObservation.JointName: Joint] = [
            .wrist: try Joint(
                location: wrist,
                jointName: HumanHandPoseObservation.JointName.wrist.rawValue,
                confidence: 0.95
            ),
            .middleMCP: try Joint(
                location: middle,
                jointName: HumanHandPoseObservation.JointName.middleMCP.rawValue,
                confidence: 0.95
            ),
        ]
        let frameTimestamp = try timestamp(frame: frame)
        return try HumanHandPoseObservation(
            id: VisionObservationID(high: UInt64(frame), low: 90),
            confidence: 0.95,
            timeRange: nil,
            originatingRequestDescriptor: nil,
            chirality: handedness,
            joints: joints,
            provenance: VisionObservationProvenance(
                frameID: VisionFrameID(
                    source: "fixture",
                    sequence: UInt64(frame)
                ),
                timestamp: frameTimestamp,
                coordinateSpace: .normalizedImage(source: "fixture"),
                calibration: VisionCalibrationReference(id: "camera", revision: 4),
                transformRevision: VisionCoordinateTransformRevision(rawValue: 6)
            )
        )
    }

    private func fixturePointingHand(
        frame: Int
    ) throws -> HumanHandPoseObservation {
        let points: [HumanHandPoseObservation.JointName: NormalizedPoint] = [
            .wrist: try point(0.68, 0.50),
            .middleMCP: try point(0.70, 0.52),
            .indexMCP: try point(0.69, 0.50),
            .indexPIP: try point(0.73, 0.50),
            .indexDIP: try point(0.77, 0.50),
            .indexTip: try point(0.82, 0.50),
        ]
        var joints: [HumanHandPoseObservation.JointName: Joint] = [:]
        joints.reserveCapacity(points.count)
        for (name, location) in points {
            joints[name] = try Joint(
                location: location,
                jointName: name.rawValue,
                confidence: 0.95
            )
        }
        let frameTimestamp = try timestamp(frame: frame)
        return try HumanHandPoseObservation(
            id: VisionObservationID(high: UInt64(frame), low: 91),
            confidence: 0.95,
            timeRange: nil,
            originatingRequestDescriptor: nil,
            chirality: .right,
            joints: joints,
            provenance: VisionObservationProvenance(
                frameID: VisionFrameID(
                    source: "fixture",
                    sequence: UInt64(frame)
                ),
                timestamp: frameTimestamp,
                coordinateSpace: .normalizedImage(source: "fixture"),
                calibration: VisionCalibrationReference(id: "camera", revision: 4),
                transformRevision: VisionCoordinateTransformRevision(rawValue: 6)
            )
        )
    }

    private func bentArmJoints()
        throws -> [HumanBodyPoseObservation.JointName: NormalizedPoint] {
        [
            .rightShoulder: try point(0.40, 0.50),
            .rightElbow: try point(0.52, 0.56),
            .rightWrist: try point(0.50, 0.40),
        ]
    }

    private func crossedArmJoints()
        throws -> [HumanBodyPoseObservation.JointName: NormalizedPoint] {
        [
            .leftShoulder: try point(0.40, 0.60),
            .leftElbow: try point(0.50, 0.55),
            .leftWrist: try point(0.60, 0.60),
            .rightShoulder: try point(0.60, 0.60),
            .rightElbow: try point(0.50, 0.55),
            .rightWrist: try point(0.40, 0.60),
        ]
    }

    private func point(_ x: Float, _ y: Float) throws -> NormalizedPoint {
        try NormalizedPoint(x: x, y: y)
    }

    private func timestamp(frame: Int) throws -> VisionTimestamp {
        try VisionTimestamp(
            time: CMTime(value: Int64(frame), timescale: 30),
            clockDomain: VisionClockDomain(
                id: "fixture",
                epoch: 1,
                kind: .deviceMonotonic
            )
        )
    }

    private func trackID(sequence: UInt64) -> VisionTrackID {
        VisionTrackID(
            sessionID: VisionTrackingSessionID(high: 21, low: 34),
            epoch: 1,
            sequence: sequence
        )
    }
}
