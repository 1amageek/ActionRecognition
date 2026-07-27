import OpenVision

struct CompactJointSample: Sendable, Hashable {
    enum Handedness: Sendable, Hashable {
        case left
        case right
    }

    let location: NormalizedPoint
    let confidence: Float
    let handedness: Handedness
}

struct CompactPoseSample: Sendable, Hashable {
    let timestamp: VisionTimestamp
    let wrist: CompactJointSample?

    init(
        observation: HumanBodyPoseObservation,
        timestamp: VisionTimestamp,
        minimumJointConfidence: Float
    ) {
        self.timestamp = timestamp
        let left = observation.joint(for: .leftWrist)
        let right = observation.joint(for: .rightWrist)
        let selected: (Joint, CompactJointSample.Handedness)?
        switch (left, right) {
        case (.some(let left), .some(let right)):
            selected = left.confidence >= right.confidence
                ? (left, .left)
                : (right, .right)
        case (.some(let left), nil):
            selected = (left, .left)
        case (nil, .some(let right)):
            selected = (right, .right)
        case (nil, nil):
            selected = nil
        }
        if let selected, selected.0.confidence >= minimumJointConfidence {
            wrist = CompactJointSample(
                location: selected.0.location,
                confidence: selected.0.confidence,
                handedness: selected.1
            )
        } else {
            wrist = nil
        }
    }

    init(timestamp: VisionTimestamp, wrist: CompactJointSample?) {
        self.timestamp = timestamp
        self.wrist = wrist
    }
}
