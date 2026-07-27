public struct NormalizedDirection2D: Sendable, Hashable {
    public let x: Float
    public let y: Float

    public init(x: Float, y: Float) throws(ActionRecognitionError) {
        let squaredLength = x * x + y * y
        guard x.isFinite, y.isFinite, squaredLength.isFinite,
              squaredLength > 0 else {
            throw .invalidDirection
        }
        let inverseLength = 1 / squaredLength.squareRoot()
        self.x = x * inverseLength
        self.y = y * inverseLength
    }

    private init(normalizedX: Float, normalizedY: Float) {
        x = normalizedX
        y = normalizedY
    }

    static func normalized(x: Float, y: Float) -> Self? {
        let squaredLength = x * x + y * y
        guard x.isFinite, y.isFinite, squaredLength.isFinite,
              squaredLength > 0 else {
            return nil
        }
        let inverseLength = 1 / squaredLength.squareRoot()
        return Self(
            normalizedX: x * inverseLength,
            normalizedY: y * inverseLength
        )
    }

    func dot(_ other: Self) -> Float {
        x * other.x + y * other.y
    }
}
