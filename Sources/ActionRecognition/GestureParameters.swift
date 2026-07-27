public enum HorizontalDirection: Sendable, Hashable {
    case left
    case right
}

public enum GestureParameters: Sendable, Hashable {
    case horizontalSwipe(
        direction: HorizontalDirection,
        displacement: Float,
        velocity: Float
    )
}
