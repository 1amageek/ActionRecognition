/// Evidence carried by a horizontal swipe observation.
///
/// `direction` is a commitment, not a running estimate. It is populated only on
/// the terminal `.ended` phase, once the recognizer has seen the whole motion
/// and can name the dominant travel direction. During `.began` and `.changed`
/// the gesture is still accumulating evidence and any direction would be a
/// guess, so the field is `nil` and consumers cannot act on it.
public struct HorizontalSwipeParameters: Sendable, Hashable {
    /// Committed travel direction. Non-`nil` only on `.ended`.
    public let direction: HorizontalDirection?
    /// Largest one-way horizontal travel observed so far, in metric units.
    public let displacement: Float
    /// Mean speed of that travel, in metric units per second.
    public let velocity: Float

    public init(
        direction: HorizontalDirection?,
        displacement: Float,
        velocity: Float
    ) {
        self.direction = direction
        self.displacement = displacement
        self.velocity = velocity
    }

    var isValid: Bool {
        displacement.isFinite && displacement >= 0 &&
            velocity.isFinite && velocity >= 0
    }

    var withoutDirection: Self {
        Self(direction: nil, displacement: displacement, velocity: velocity)
    }
}
