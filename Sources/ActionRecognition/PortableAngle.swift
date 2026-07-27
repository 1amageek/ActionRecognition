@inline(__always)
func portableAtan2(y: Float, x: Float) -> Float {
    if x == 0 {
        if y > 0 { return .pi / 2 }
        if y < 0 { return -.pi / 2 }
        return 0
    }

    if abs(x) >= abs(y) {
        let angle = portableAtan(y / x)
        guard x < 0 else { return angle }
        return y >= 0 ? angle + .pi : angle - .pi
    }

    let angle = portableAtan(x / y)
    return y > 0 ? .pi / 2 - angle : -.pi / 2 - angle
}

@inline(__always)
private func portableAtan(_ value: Float) -> Float {
    let magnitude = abs(value)
    return .pi / 4 * value
        - value * (magnitude - 1) * (0.2447 + 0.0663 * magnitude)
}
