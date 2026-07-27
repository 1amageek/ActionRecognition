import OpenVision

struct CompactArmSample: Sendable, Hashable {
    let shoulder: CompactJointSample
    let elbow: CompactJointSample
    let wrist: CompactJointSample
    let handedness: CompactJointSample.Handedness

    var confidence: Float {
        min(shoulder.confidence, elbow.confidence, wrist.confidence)
    }
}

struct CompactIndexFingerSample: Sendable, Hashable {
    let metacarpophalangeal: CompactJointSample
    let proximalInterphalangeal: CompactJointSample
    let distalInterphalangeal: CompactJointSample
    let tip: CompactJointSample

    var confidence: Float {
        min(
            metacarpophalangeal.confidence,
            proximalInterphalangeal.confidence,
            distalInterphalangeal.confidence,
            tip.confidence
        )
    }
}

struct CompactHandSample: Sendable, Hashable {
    let handedness: CompactJointSample.Handedness
    let wrist: CompactJointSample
    let middleMetacarpophalangeal: CompactJointSample?
    let indexFinger: CompactIndexFingerSample?
}

struct RecognitionFrameSample: Sendable, Hashable {
    let timestamp: VisionTimestamp
    let provenance: VisionObservationProvenance
    let selectedWrist: CompactJointSample?
    let leftWrist: CompactJointSample?
    let rightWrist: CompactJointSample?
    let leftArm: CompactArmSample?
    let rightArm: CompactArmSample?
    let leftHand: CompactHandSample?
    let rightHand: CompactHandSample?
    let shoulderSpan: Float?

    init(
        observation: HumanBodyPoseObservation,
        timestamp: VisionTimestamp,
        minimumJointConfidence: Float
    ) {
        self.timestamp = timestamp
        provenance = observation.provenance
        shoulderSpan = CompactPoseSample.shoulderSpan(
            observation: observation,
            minimumJointConfidence: minimumJointConfidence
        )
        leftArm = Self.arm(
            observation: observation,
            handedness: .left,
            minimumJointConfidence: minimumJointConfidence
        )
        rightArm = Self.arm(
            observation: observation,
            handedness: .right,
            minimumJointConfidence: minimumJointConfidence
        )
        leftHand = Self.hand(
            observation.leftHand,
            handedness: .left,
            minimumJointConfidence: minimumJointConfidence
        )
        rightHand = Self.hand(
            observation.rightHand,
            handedness: .right,
            minimumJointConfidence: minimumJointConfidence
        )

        leftWrist = Self.joint(
            observation.joint(for: .leftWrist),
            handedness: .left,
            minimumJointConfidence: minimumJointConfidence
        )
        rightWrist = Self.joint(
            observation.joint(for: .rightWrist),
            handedness: .right,
            minimumJointConfidence: minimumJointConfidence
        )
        switch (leftWrist, rightWrist) {
        case (.some(let left), .some(let right)):
            selectedWrist = left.confidence >= right.confidence ? left : right
        case (.some(let left), nil):
            selectedWrist = left
        case (nil, .some(let right)):
            selectedWrist = right
        case (nil, nil):
            selectedWrist = nil
        }
    }

    var temporalSample: CompactPoseSample {
        CompactPoseSample(
            timestamp: timestamp,
            wrist: selectedWrist,
            shoulderSpan: shoulderSpan
        )
    }

    private static func arm(
        observation: HumanBodyPoseObservation,
        handedness: CompactJointSample.Handedness,
        minimumJointConfidence: Float
    ) -> CompactArmSample? {
        let shoulderName: HumanBodyPoseObservation.JointName =
            handedness == .left ? .leftShoulder : .rightShoulder
        let elbowName: HumanBodyPoseObservation.JointName =
            handedness == .left ? .leftElbow : .rightElbow
        let wristName: HumanBodyPoseObservation.JointName =
            handedness == .left ? .leftWrist : .rightWrist
        guard
            let shoulder = joint(
                observation.joint(for: shoulderName),
                handedness: handedness,
                minimumJointConfidence: minimumJointConfidence
            ),
            let elbow = joint(
                observation.joint(for: elbowName),
                handedness: handedness,
                minimumJointConfidence: minimumJointConfidence
            ),
            let wrist = joint(
                observation.joint(for: wristName),
                handedness: handedness,
                minimumJointConfidence: minimumJointConfidence
            )
        else {
            return nil
        }
        return CompactArmSample(
            shoulder: shoulder,
            elbow: elbow,
            wrist: wrist,
            handedness: handedness
        )
    }

    private static func joint(
        _ joint: Joint?,
        handedness: CompactJointSample.Handedness,
        minimumJointConfidence: Float
    ) -> CompactJointSample? {
        guard let joint, joint.confidence >= minimumJointConfidence else {
            return nil
        }
        return CompactJointSample(
            location: joint.location,
            confidence: joint.confidence,
            handedness: handedness
        )
    }

    private static func hand(
        _ observation: HumanHandPoseObservation?,
        handedness: CompactJointSample.Handedness,
        minimumJointConfidence: Float
    ) -> CompactHandSample? {
        guard let observation,
              chiralityMatches(observation.chirality, handedness: handedness),
              let wrist = handJoint(
                  observation.joint(for: .wrist),
                  handedness: handedness,
                  minimumJointConfidence: minimumJointConfidence
              ) else {
            return nil
        }
        let middle = handJoint(
            observation.joint(for: .middleMCP),
            handedness: handedness,
            minimumJointConfidence: minimumJointConfidence
        )
        let indexMCP = handJoint(
            observation.joint(for: .indexMCP),
            handedness: handedness,
            minimumJointConfidence: minimumJointConfidence
        )
        let indexPIP = handJoint(
            observation.joint(for: .indexPIP),
            handedness: handedness,
            minimumJointConfidence: minimumJointConfidence
        )
        let indexDIP = handJoint(
            observation.joint(for: .indexDIP),
            handedness: handedness,
            minimumJointConfidence: minimumJointConfidence
        )
        let indexTip = handJoint(
            observation.joint(for: .indexTip),
            handedness: handedness,
            minimumJointConfidence: minimumJointConfidence
        )
        let indexFinger: CompactIndexFingerSample?
        if let indexMCP, let indexPIP, let indexDIP, let indexTip {
            indexFinger = CompactIndexFingerSample(
                metacarpophalangeal: indexMCP,
                proximalInterphalangeal: indexPIP,
                distalInterphalangeal: indexDIP,
                tip: indexTip
            )
        } else {
            indexFinger = nil
        }
        return CompactHandSample(
            handedness: handedness,
            wrist: wrist,
            middleMetacarpophalangeal: middle,
            indexFinger: indexFinger
        )
    }

    private static func handJoint(
        _ joint: Joint?,
        handedness: CompactJointSample.Handedness,
        minimumJointConfidence: Float
    ) -> CompactJointSample? {
        guard let joint, joint.confidence >= minimumJointConfidence else {
            return nil
        }
        return CompactJointSample(
            location: joint.location,
            confidence: joint.confidence,
            handedness: handedness
        )
    }

    private static func chiralityMatches(
        _ chirality: HumanHandPoseObservation.Chirality?,
        handedness: CompactJointSample.Handedness
    ) -> Bool {
        guard let chirality else { return true }
        return switch (chirality, handedness) {
        case (.left, .left), (.right, .right):
            true
        default:
            false
        }
    }
}
