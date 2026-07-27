public enum HorizontalDirection: Sendable, Hashable {
    case left
    case right
}

public enum RotationDirection: Sendable, Hashable {
    case clockwise
    case counterclockwise
}

public enum CancellationReason: Sendable, Hashable {
    case explicitPose
    case trackingLost
    case evidenceInvalidated
}

public enum GestureParameters: Sendable, Hashable {
    case horizontalSwipe(
        direction: HorizontalDirection,
        displacement: Float,
        velocity: Float
    )
    case rotaryManipulation(
        direction: RotationDirection,
        angularDeltaRadians: Float,
        angularVelocityRadiansPerSecond: Float
    )
    case cancel(reason: CancellationReason)
}
