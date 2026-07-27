@testable import ActionRecognition
import Testing

@Suite("Portable angle approximation")
struct PortableAngleTests {
    @Test(
        "Representative quadrants remain within the rotary error budget",
        arguments: [
            (Float(0), Float(1), Float(0)),
            (Float(1), Float(0), Float.pi / 2),
            (Float(0.5), Float(1), Float(0.463648)),
            (Float(1), Float(0.5), Float(1.107149)),
            (Float(1), Float(-1), Float.pi * 0.75),
            (Float(-1), Float(-1), -Float.pi * 0.75),
            (Float(-0.5), Float(1), Float(-0.463648)),
        ]
    )
    func representativeAngles(
        y: Float,
        x: Float,
        expected: Float
    ) {
        #expect(abs(portableAtan2(y: y, x: x) - expected) < 0.002)
    }
}
