import ActionRecognition
import OpenCoreMedia
import OpenVision

@main
enum ActionRecognitionPortableSmoke {
    static func main() async {
        do {
            let provider = ReferenceActionRecognitionProvider()
            precondition(provider.descriptor.kind == .ruleBased)
            precondition(
                provider.descriptor.capabilities.contains(.pointing)
            )
            precondition(
                provider.descriptor.capabilities.contains(.rotaryManipulation)
            )

            let session = try await provider.makeSession(
                id: RecognitionSessionID(high: 1, low: 2),
                budget: try .lumeProofV1()
            )
            let update = try await session.process(fixtureUpdate())
            precondition(update.associations.count == 1)
            precondition(update.decisions.count == 1)
            let diagnostics = try await session.diagnostics()
            precondition(diagnostics.actorCount == 1)
            precondition(diagnostics.retainedSampleCount == 1)
            await session.shutdown()

            do {
                _ = try await session.diagnostics()
                preconditionFailure("A shut-down session returned diagnostics")
            } catch {
                precondition(error == .shutDown)
            }
            await provider.shutdown()
            do {
                _ = try await provider.makeSession(
                    id: RecognitionSessionID(high: 1, low: 3),
                    budget: .lumeProofV1()
                )
                preconditionFailure("A shut-down provider created a session")
            } catch {
                precondition(error == .providerUnavailable)
            }
        } catch {
            fatalError("ActionRecognition portable smoke failed")
        }
    }

    private static func fixtureUpdate() throws -> HumanBodyPoseTrackingUpdate {
        let frameID = VisionFrameID(source: "portable", sequence: 1)
        let clock = VisionClockDomain(
            id: "portable",
            epoch: 1,
            kind: .deviceMonotonic
        )
        let timestamp = try VisionTimestamp(
            time: CMTime(value: 1, timescale: 30),
            clockDomain: clock
        )
        let provenance = VisionObservationProvenance(
            frameID: frameID,
            timestamp: timestamp,
            coordinateSpace: .normalizedImage(source: "portable"),
            calibration: nil,
            transformRevision: nil
        )
        let pose = try HumanBodyPoseObservation(
            id: VisionObservationID(high: 1, low: 1),
            confidence: 1,
            timeRange: nil,
            originatingRequestDescriptor: nil,
            joints: [:],
            provenance: provenance
        )
        let track = try VisionTrackReference(
            id: VisionTrackID(
                sessionID: VisionTrackingSessionID(high: 1, low: 1),
                epoch: 1,
                sequence: 1
            ),
            source: "portable",
            state: .new,
            firstObservationTimestamp: timestamp,
            latestObservationTimestamp: timestamp,
            confidence: 1,
            observationCount: 1,
            missedAnalysisCountBeforeObservation: 0,
            predecessorTrackID: nil
        )
        return HumanBodyPoseTrackingUpdate(
            frameID: frameID,
            timestamp: timestamp,
            wasAnalyzed: true,
            observations: [
                TrackedHumanBodyPoseObservation(pose: pose, track: track)
            ],
            endedTrackIDs: []
        )
    }
}
