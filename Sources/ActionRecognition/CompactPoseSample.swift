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
    /// Distance between the shoulders in normalized image units, or `nil` when
    /// either shoulder is below the confidence floor. This is the body-scale
    /// reference that makes displacement thresholds independent of how far the
    /// actor stands from the camera.
    let shoulderSpan: Float?

    init(
        observation: HumanBodyPoseObservation,
        timestamp: VisionTimestamp,
        minimumJointConfidence: Float
    ) {
        self.timestamp = timestamp
        shoulderSpan = Self.shoulderSpan(
            observation: observation,
            minimumJointConfidence: minimumJointConfidence
        )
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

    init(
        timestamp: VisionTimestamp,
        wrist: CompactJointSample?,
        shoulderSpan: Float? = nil
    ) {
        self.timestamp = timestamp
        self.wrist = wrist
        self.shoulderSpan = shoulderSpan
    }

    static func shoulderSpan(
        observation: HumanBodyPoseObservation,
        minimumJointConfidence: Float
    ) -> Float? {
        guard let left = observation.joint(for: .leftShoulder),
              let right = observation.joint(for: .rightShoulder),
              left.confidence >= minimumJointConfidence,
              right.confidence >= minimumJointConfidence else {
            return nil
        }
        let deltaX = right.location.x - left.location.x
        let deltaY = right.location.y - left.location.y
        let span = (deltaX * deltaX + deltaY * deltaY).squareRoot()
        return span > 0 ? span : nil
    }
}
