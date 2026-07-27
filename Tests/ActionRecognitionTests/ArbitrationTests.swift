import ActionRecognition
import Foundation
import OpenCoreMedia
import OpenVision
import Testing

/// Checks that a rotary and a swipe competing for the same motion are resolved
/// by how much evidence each holds, not by which one happens to finish first.
///
/// The two gestures end on unrelated conditions — the swipe when the hand stops
/// travelling, the rotary after two still frames — so ordering carries no
/// information about the actor's intent. Each case below is paired with its
/// mirror: the same trajectory shape, the same frame ordering, only the two
/// magnitudes swapped. If arbitration were still deciding by arrival, the
/// members of a pair would produce the same winner. They produce opposite ones.
@Suite("Rotary and swipe arbitration")
struct ArbitrationTests {
    /// Sweep of 0.205 (2.56x its threshold) against a twist of 0.70 rad (1.28x
    /// its own). The swipe reaches rest first, and it is also the stronger
    /// claim, so it takes the frame.
    @Test("A committed swipe beats a weaker rotary still in flight")
    func committedSwipeBeatsWeakerInFlightRotary() async throws {
        let observations = try await run(
            xs: [0.30, 0.40, 0.50, 0.505, 0.50, 0.505, 0.50, 0.50, 0.50, 0.50],
            angles: [0.00, 0.00, 0.00, 0.30, 0.60, 0.65, 0.70, 0.70, 0.70, 0.70]
        )
        let committed = try #require(observations.last { $0.phase == .ended })
        #expect(committed.identifier == .horizontalSwipe)
        guard case .horizontalSwipe(let parameters) = committed.parameters else {
            Issue.record("expected swipe parameters")
            return
        }
        #expect(parameters.direction == .right)
        try expectClosedByCancellation(observations, .rotaryManipulation)
        try expectWellFormed(observations)
    }

    /// The mirror: sweep of 0.095 (1.19x) against a twist of 1.20 rad (2.18x).
    /// The swipe still reaches rest first, and is still the one that would have
    /// committed under arrival order, but the rotary holds twice the evidence,
    /// so the swipe's commitment is withdrawn and the rotary is left running to
    /// commit on its own terms a frame later.
    @Test("A rotary still in flight beats a weaker committed swipe")
    func inFlightRotaryBeatsWeakerCommittedSwipe() async throws {
        let observations = try await run(
            xs: [0.40, 0.445, 0.49, 0.495, 0.49, 0.495, 0.49, 0.49, 0.49, 0.49],
            angles: [0.00, 0.00, 0.00, 0.30, 0.60, 0.90, 1.20, 1.20, 1.20, 1.20]
        )
        let committed = try #require(observations.last { $0.phase == .ended })
        #expect(committed.identifier == .rotaryManipulation)
        #expect(committed.parameters.hasCommittedDirection)
        // The swipe never commits: a withdrawn commitment publishes no
        // direction, so a consumer cannot act on the swipe that lost.
        #expect(!observations.contains {
            $0.identifier == .horizontalSwipe && $0.phase == .ended
        })
        try expectClosedByCancellation(observations, .horizontalSwipe)
        try expectWellFormed(observations)
    }

    /// The same contest with the finishing order reversed. The hand keeps
    /// creeping, so the swipe never reaches rest, while the rotary holds still
    /// long enough to commit. Sweep of 0.22 (2.75x) against a twist of 0.60 rad
    /// (1.09x): the rotary finishes first and still loses.
    @Test("A swipe still in flight beats a weaker committed rotary")
    func inFlightSwipeBeatsWeakerCommittedRotary() async throws {
        let observations = try await run(
            xs: [0.30, 0.40, 0.50, 0.505, 0.510, 0.515, 0.520, 0.525, 0.530, 0.535],
            angles: [0.00, 0.00, 0.00, 0.30, 0.60, 0.60, 0.60, 0.60, 0.60, 0.60]
        )
        #expect(!observations.contains { $0.phase == .ended })
        try expectClosedByCancellation(observations, .rotaryManipulation)
        // Losing the frame costs the rotary its claim, not the swipe its
        // progress: the swipe is still tracking when the clip runs out.
        let swipes = observations.filter { $0.identifier == .horizontalSwipe }
        #expect(swipes.last?.phase == .changed)
        try expectWellFormed(observations)
    }

    /// And its mirror: sweep of 0.12 (1.50x) against a twist of 1.20 rad
    /// (2.18x), same creeping hand, same finishing order. Here the rotary that
    /// finishes first also holds the stronger claim, so it keeps it.
    @Test("A committed rotary beats a weaker swipe still in flight")
    func committedRotaryBeatsWeakerInFlightSwipe() async throws {
        let observations = try await run(
            xs: [0.40, 0.445, 0.49, 0.495, 0.500, 0.505, 0.510, 0.515, 0.520, 0.525],
            angles: [0.00, 0.00, 0.00, 0.30, 0.60, 0.90, 1.20, 1.20, 1.20, 1.20]
        )
        let committed = try #require(observations.last { $0.phase == .ended })
        #expect(committed.identifier == .rotaryManipulation)
        #expect(committed.parameters.hasCommittedDirection)
        try expectClosedByCancellation(observations, .horizontalSwipe)
        try expectWellFormed(observations)
    }

    // MARK: - Expectations

    /// The loser of an arbitration is told it lost. Dropping its observations
    /// instead would leave a consumer holding a gesture that never resolves.
    private func expectClosedByCancellation(
        _ observations: [GestureObservation],
        _ identifier: GestureIdentifier,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let matching = observations.filter { $0.identifier == identifier }
        #expect(!matching.isEmpty, sourceLocation: sourceLocation)
        #expect(matching.last?.phase == .cancelled, sourceLocation: sourceLocation)
        #expect(
            matching.last?.parameters.hasCommittedDirection == false,
            sourceLocation: sourceLocation
        )
    }

    /// Invariants that hold whichever way arbitration goes.
    private func expectWellFormed(
        _ observations: [GestureObservation],
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        for identifier in [GestureIdentifier.horizontalSwipe, .rotaryManipulation] {
            let matching = observations.filter { $0.identifier == identifier }
            guard !matching.isEmpty else { continue }
            // One attempt per gesture, so a cancellation cannot be mistaken for
            // the end of some earlier lifecycle.
            #expect(
                Set(matching.map(\.correlationID)).count == 1,
                "\(identifier)",
                sourceLocation: sourceLocation
            )
            #expect(
                matching.first?.phase == .began,
                "\(identifier)",
                sourceLocation: sourceLocation
            )
            #expect(
                matching.dropFirst().dropLast().allSatisfy { $0.phase == .changed },
                "\(identifier)",
                sourceLocation: sourceLocation
            )
            // Direction is a commitment, so it exists exactly where a
            // commitment does.
            #expect(
                matching.allSatisfy {
                    $0.parameters.hasCommittedDirection == ($0.phase == .ended)
                },
                "\(identifier)",
                sourceLocation: sourceLocation
            )
        }
    }

    // MARK: - Drive

    /// Feeds a wrist travelling along `xs` while its hand axis turns through
    /// `angles`, so both recognizers see the same motion at once.
    private func run(
        xs: [Float],
        angles: [Float]
    ) async throws -> [GestureObservation] {
        let session = RecognitionSession(
            id: RecognitionSessionID(high: 3, low: 5),
            budget: try .lumeProofV1()
        )
        var observations: [GestureObservation] = []
        for (offset, x) in xs.enumerated() {
            let frame = offset + 1
            let angle = angles[offset]
            let update = try makeUpdate(
                frame: frame,
                x: x,
                axis: (0.08 * cos(angle), 0.08 * sin(angle))
            )
            let recognition = try await session.process(update)
            observations.append(contentsOf: recognition.decisions.flatMap {
                decision -> [GestureObservation] in
                switch decision {
                case .recognized(.gesture(let observation)):
                    return [observation]
                case .ambiguous(_, let candidates):
                    return candidates.compactMap {
                        guard case .gesture(let observation) = $0 else {
                            return nil
                        }
                        return observation
                    }
                default:
                    return []
                }
            })
        }
        await session.shutdown()
        return observations
    }

    private func makeUpdate(
        frame: Int,
        x: Float,
        axis: (Float, Float)
    ) throws -> HumanBodyPoseTrackingUpdate {
        let stamp = try timestamp(frame: frame)
        let frameID = VisionFrameID(source: "arbitration", sequence: UInt64(frame))
        let provenance = VisionObservationProvenance(
            frameID: frameID,
            timestamp: stamp,
            coordinateSpace: .normalizedImage(source: "arbitration"),
            calibration: nil,
            transformRevision: nil
        )
        let hand = try HumanHandPoseObservation(
            id: VisionObservationID(high: UInt64(frame), low: 90),
            confidence: 0.95,
            timeRange: nil,
            originatingRequestDescriptor: nil,
            chirality: .right,
            joints: [
                .wrist: try Joint(
                    location: NormalizedPoint(x: x, y: 0.5),
                    jointName: HumanHandPoseObservation.JointName.wrist.rawValue,
                    confidence: 0.95
                ),
                .middleMCP: try Joint(
                    location: NormalizedPoint(x: x + axis.0, y: 0.5 + axis.1),
                    jointName: HumanHandPoseObservation.JointName.middleMCP.rawValue,
                    confidence: 0.95
                ),
            ],
            provenance: provenance
        )
        let pose = try HumanBodyPoseObservation(
            id: VisionObservationID(high: UInt64(frame), low: 1),
            confidence: 0.95,
            timeRange: nil,
            originatingRequestDescriptor: nil,
            joints: [
                .rightWrist: try Joint(
                    location: NormalizedPoint(x: x, y: 0.5),
                    jointName: HumanBodyPoseObservation.JointName.rightWrist.rawValue,
                    confidence: 0.95
                )
            ],
            rightHand: hand,
            provenance: provenance
        )
        let reference = try VisionTrackReference(
            id: VisionTrackID(
                sessionID: VisionTrackingSessionID(high: 1, low: 2),
                epoch: 1,
                sequence: 1
            ),
            source: "arbitration",
            state: frame == 1 ? .new : .continued,
            firstObservationTimestamp: try timestamp(frame: 1),
            latestObservationTimestamp: stamp,
            confidence: 0.95,
            observationCount: UInt64(frame),
            missedAnalysisCountBeforeObservation: 0,
            predecessorTrackID: nil
        )
        return try HumanBodyPoseTrackingUpdate(
            frameID: frameID,
            timestamp: stamp,
            wasAnalyzed: true,
            observations: [
                TrackedHumanBodyPoseObservation(pose: pose, track: reference)
            ],
            endedTrackIDs: []
        )
    }

    private func timestamp(frame: Int) throws -> VisionTimestamp {
        try VisionTimestamp(
            time: CMTime(value: Int64(frame), timescale: 30),
            clockDomain: VisionClockDomain(
                id: "arbitration",
                epoch: 1,
                kind: .deviceMonotonic
            )
        )
    }
}
