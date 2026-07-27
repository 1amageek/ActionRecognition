public enum RecognitionCapability: UInt8, Sendable, Hashable, CaseIterable {
    case pose = 0
    case action = 1
    case pointing = 2
    case horizontalSwipe = 3
    case rotaryManipulation = 4
    case explicitCancel = 5
}

public struct RecognitionCapabilitySet: Sendable, Hashable {
    private let rawValue: UInt64

    public init() {
        rawValue = 0
    }

    public init(_ capability: RecognitionCapability) {
        rawValue = UInt64(1) << UInt64(capability.rawValue)
    }

    private init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public var count: Int {
        rawValue.nonzeroBitCount
    }

    public func contains(_ capability: RecognitionCapability) -> Bool {
        let mask = UInt64(1) << UInt64(capability.rawValue)
        return rawValue & mask != 0
    }

    public func union(_ other: Self) -> Self {
        Self(rawValue: rawValue | other.rawValue)
    }

    public static let pose = Self(.pose)
    public static let action = Self(.action)
    public static let pointing = Self(.pointing)
    public static let horizontalSwipe = Self(.horizontalSwipe)
    public static let rotaryManipulation = Self(.rotaryManipulation)
    public static let explicitCancel = Self(.explicitCancel)
}
