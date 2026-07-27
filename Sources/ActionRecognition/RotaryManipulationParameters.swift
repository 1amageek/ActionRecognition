/// Evidence carried by a rotary manipulation observation.
///
/// `direction` is a commitment, not a running estimate. It is populated only on
/// the terminal `.ended` phase. `signedAngularDeltaRadians` stays meaningful on
/// every phase so a dial-style consumer can track the in-flight rotation
/// without having to interpret a provisional direction: positive is
/// counterclockwise, negative is clockwise, in the normalized image frame.
public struct RotaryManipulationParameters: Sendable, Hashable {
    /// Committed net rotation direction. Non-`nil` only on `.ended`.
    public let direction: RotationDirection?
    /// Accumulated signed rotation. Positive is counterclockwise.
    public let signedAngularDeltaRadians: Float
    /// Mean absolute angular speed over the gesture, in radians per second.
    public let angularVelocityRadiansPerSecond: Float

    public init(
        direction: RotationDirection?,
        signedAngularDeltaRadians: Float,
        angularVelocityRadiansPerSecond: Float
    ) {
        self.direction = direction
        self.signedAngularDeltaRadians = signedAngularDeltaRadians
        self.angularVelocityRadiansPerSecond = angularVelocityRadiansPerSecond
    }

    /// Direction implied by the accumulated rotation, regardless of phase.
    /// Used by arbitration and by the recognizer when it commits.
    public var accumulatedDirection: RotationDirection {
        signedAngularDeltaRadians < 0 ? .clockwise : .counterclockwise
    }

    public var angularDeltaRadians: Float {
        abs(signedAngularDeltaRadians)
    }

    var isValid: Bool {
        signedAngularDeltaRadians.isFinite &&
            angularVelocityRadiansPerSecond.isFinite &&
            angularVelocityRadiansPerSecond >= 0 &&
            (direction == nil || direction == accumulatedDirection)
    }

    var withoutDirection: Self {
        Self(
            direction: nil,
            signedAngularDeltaRadians: signedAngularDeltaRadians,
            angularVelocityRadiansPerSecond: angularVelocityRadiansPerSecond
        )
    }
}
