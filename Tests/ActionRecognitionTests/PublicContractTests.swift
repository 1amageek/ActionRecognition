import ActionRecognition
import OpenCoreMedia
import OpenVision
import Testing

@Suite("Public recognition contracts")
struct PublicContractTests {
    @Test("Semantic identifiers and provider descriptors reject empty values")
    func semanticIdentifiers() {
        #expect(throws: ActionRecognitionError.invalidSemanticIdentifier) {
            _ = try GestureIdentifier("")
        }
        #expect(throws: ActionRecognitionError.invalidSemanticIdentifier) {
            _ = try RecognitionProviderDescriptor(
                identifier: "",
                revision: 1,
                kind: .ruleBased,
                capabilities: .pointing
            )
        }
    }

    @Test("Directions reject zero and non-finite vectors")
    func normalizedDirections() {
        #expect(throws: ActionRecognitionError.invalidDirection) {
            _ = try NormalizedDirection2D(x: 0, y: 0)
        }
        #expect(throws: ActionRecognitionError.invalidDirection) {
            _ = try NormalizedDirection2D(x: .nan, y: 1)
        }
    }

    @Test("Gesture parameters reject non-finite and negative magnitudes")
    func gestureParameters() throws {
        let timestamp = try self.timestamp(frame: 1)
        let actorID = ActorID(
            sessionID: RecognitionSessionID(high: 1, low: 2),
            sequence: 1
        )
        let correlationID = GestureCorrelationID(
            sessionID: actorID.sessionID,
            sequence: 1
        )

        #expect(throws: ActionRecognitionError.invalidGestureParameters) {
            _ = try GestureObservation(
                actorID: actorID,
                identifier: .horizontalSwipe,
                phase: .began,
                confidence: 1,
                parameters: .horizontalSwipe(
                    HorizontalSwipeParameters(
                        direction: nil,
                        displacement: -.leastNonzeroMagnitude,
                        velocity: 1
                    )
                ),
                startTimestamp: timestamp,
                latestTimestamp: timestamp,
                correlationID: correlationID,
                recognizerRevision: 1
            )
        }
        #expect(throws: ActionRecognitionError.invalidGestureParameters) {
            _ = try GestureObservation(
                actorID: actorID,
                identifier: .rotaryManipulation,
                phase: .changed,
                confidence: 1,
                parameters: .rotaryManipulation(
                    RotaryManipulationParameters(
                        direction: nil,
                        signedAngularDeltaRadians: .infinity,
                        angularVelocityRadiansPerSecond: 1
                    )
                ),
                startTimestamp: timestamp,
                latestTimestamp: timestamp,
                correlationID: correlationID,
                recognizerRevision: 1
            )
        }
    }

    @Test("Direction is committed on ended and nowhere else")
    func directionPhaseContract() throws {
        let timestamp = try self.timestamp(frame: 1)
        let actorID = ActorID(
            sessionID: RecognitionSessionID(high: 3, low: 4),
            sequence: 1
        )
        let correlationID = GestureCorrelationID(
            sessionID: actorID.sessionID,
            sequence: 1
        )

        func swipe(
            phase: GesturePhase,
            direction: HorizontalDirection?
        ) throws -> GestureObservation {
            try GestureObservation(
                actorID: actorID,
                identifier: .horizontalSwipe,
                phase: phase,
                confidence: 1,
                parameters: .horizontalSwipe(
                    HorizontalSwipeParameters(
                        direction: direction,
                        displacement: 0.2,
                        velocity: 0.5
                    )
                ),
                startTimestamp: timestamp,
                latestTimestamp: timestamp,
                correlationID: correlationID,
                recognizerRevision: 1
            )
        }

        // A provisional direction on a non-terminal phase is rejected: a
        // consumer must not be able to act on an estimate that the recognizer
        // has not committed to.
        for phase in [GesturePhase.began, .changed, .cancelled] {
            #expect(
                throws: ActionRecognitionError
                    .gestureDirectionPhaseMismatch(phase)
            ) {
                _ = try swipe(phase: phase, direction: .right)
            }
            _ = try swipe(phase: phase, direction: nil)
        }

        // Terminating without committing is equally a contract violation.
        #expect(
            throws: ActionRecognitionError
                .gestureDirectionPhaseMismatch(.ended)
        ) {
            _ = try swipe(phase: .ended, direction: nil)
        }
        let committed = try swipe(phase: .ended, direction: .left)
        #expect(committed.parameters.hasCommittedDirection)

        // Cancellations are not directional and are exempt on every phase,
        // including the `.ended` phase the explicit cancel pose emits.
        for phase in [GesturePhase.began, .changed, .ended, .cancelled] {
            _ = try GestureObservation(
                actorID: actorID,
                identifier: .cancel,
                phase: phase,
                confidence: 1,
                parameters: .cancel(reason: .explicitPose),
                startTimestamp: timestamp,
                latestTimestamp: timestamp,
                correlationID: correlationID,
                recognizerRevision: 1
            )
        }
    }

    @Test("Built-in gesture identifiers reject another gesture's parameters")
    func builtInIdentifierParameterAgreement() throws {
        let timestamp = try self.timestamp(frame: 1)
        let actorID = ActorID(
            sessionID: RecognitionSessionID(high: 3, low: 5),
            sequence: 1
        )
        let correlationID = GestureCorrelationID(
            sessionID: actorID.sessionID,
            sequence: 1
        )

        #expect(
            throws: ActionRecognitionError
                .gestureIdentifierParametersMismatch(
                    identifier: .horizontalSwipe,
                    expected: .cancel
                )
        ) {
            _ = try GestureObservation(
                actorID: actorID,
                identifier: .horizontalSwipe,
                phase: .ended,
                confidence: 1,
                parameters: .cancel(reason: .explicitPose),
                startTimestamp: timestamp,
                latestTimestamp: timestamp,
                correlationID: correlationID,
                recognizerRevision: 1
            )
        }

        let customIdentifier = try GestureIdentifier("customSwipe")
        let custom = try GestureObservation(
            actorID: actorID,
            identifier: customIdentifier,
            phase: .ended,
            confidence: 1,
            parameters: .horizontalSwipe(
                HorizontalSwipeParameters(
                    direction: .right,
                    displacement: 0.2,
                    velocity: 0.5
                )
            ),
            startTimestamp: timestamp,
            latestTimestamp: timestamp,
            correlationID: correlationID,
            recognizerRevision: 1
        )
        #expect(custom.identifier == customIdentifier)
    }

    @Test("Rotary parameters reject a direction that contradicts the rotation")
    func rotaryDirectionAgreement() throws {
        let timestamp = try self.timestamp(frame: 1)
        let actorID = ActorID(
            sessionID: RecognitionSessionID(high: 5, low: 6),
            sequence: 1
        )
        let correlationID = GestureCorrelationID(
            sessionID: actorID.sessionID,
            sequence: 1
        )

        #expect(throws: ActionRecognitionError.invalidGestureParameters) {
            _ = try GestureObservation(
                actorID: actorID,
                identifier: .rotaryManipulation,
                phase: .ended,
                confidence: 1,
                parameters: .rotaryManipulation(
                    RotaryManipulationParameters(
                        direction: .counterclockwise,
                        signedAngularDeltaRadians: -0.8,
                        angularVelocityRadiansPerSecond: 1
                    )
                ),
                startTimestamp: timestamp,
                latestTimestamp: timestamp,
                correlationID: correlationID,
                recognizerRevision: 1
            )
        }
    }

    @Test("Shipped configuration constants satisfy their own invariants")
    func shippedConfigurationIsValid() throws {
        let configuration = try ReferenceRecognizerConfiguration
            .lumeProofV1
            .revalidated()
        #expect(configuration == .lumeProofV1)

        let swipe = try HorizontalSwipeProfile.lumeProofV1.revalidated()
        #expect(swipe == .lumeProofV1)
    }

    @Test("Semantic observations require matching temporal provenance")
    func observationProvenance() throws {
        let first = try timestamp(frame: 1)
        let second = try timestamp(frame: 2)
        let actorID = ActorID(
            sessionID: RecognitionSessionID(high: 2, low: 3),
            sequence: 1
        )
        let provenance = VisionObservationProvenance(
            frameID: VisionFrameID(source: "fixture", sequence: 2),
            timestamp: second,
            coordinateSpace: .normalizedImage(source: "fixture"),
            calibration: nil,
            transformRevision: nil
        )

        #expect(throws: ActionRecognitionError.incompatibleObservationProvenance) {
            _ = try PoseObservation(
                actorID: actorID,
                identifier: try PoseIdentifier("standing"),
                confidence: 1,
                timestamp: first,
                provenance: provenance,
                recognizerRevision: 1
            )
        }
        #expect(throws: ActionRecognitionError.incompatibleObservationProvenance) {
            _ = try PointingObservation(
                actorID: actorID,
                origin: try NormalizedPoint(x: 0.5, y: 0.5),
                direction: try NormalizedDirection2D(x: 1, y: 0),
                handedness: .right,
                evidenceKind: .arm,
                confidence: 1,
                angularUncertaintyRadians: 0.1,
                startTimestamp: first,
                latestTimestamp: first,
                provenance: provenance,
                recognizerRevision: 1
            )
        }
    }

    @Test("Capability sets are allocation-free value masks")
    func capabilitySet() {
        let capabilities = RecognitionCapabilitySet.pointing
            .union(.horizontalSwipe)
            .union(.explicitCancel)
        #expect(capabilities.count == 3)
        #expect(capabilities.contains(.pointing))
        #expect(capabilities.contains(.horizontalSwipe))
        #expect(capabilities.contains(.explicitCancel))
        #expect(!capabilities.contains(.rotaryManipulation))
    }

    private func timestamp(frame: Int) throws -> VisionTimestamp {
        try VisionTimestamp(
            time: CMTime(value: Int64(frame), timescale: 30),
            clockDomain: VisionClockDomain(
                id: "contract",
                epoch: 1,
                kind: .deviceMonotonic
            )
        )
    }
}
