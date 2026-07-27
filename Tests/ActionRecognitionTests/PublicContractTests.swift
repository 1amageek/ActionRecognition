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
                    direction: .right,
                    displacement: -.leastNonzeroMagnitude,
                    velocity: 1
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
                    direction: .clockwise,
                    angularDeltaRadians: .infinity,
                    angularVelocityRadiansPerSecond: 1
                ),
                startTimestamp: timestamp,
                latestTimestamp: timestamp,
                correlationID: correlationID,
                recognizerRevision: 1
            )
        }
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
