import OpenVision

struct TrackKey: Sendable, Hashable {
    let sessionHigh: UInt64
    let sessionLow: UInt64
    let epoch: UInt64
    let sequence: UInt64

    init(_ id: VisionTrackID) {
        sessionHigh = id.sessionID.high
        sessionLow = id.sessionID.low
        epoch = id.epoch
        sequence = id.sequence
    }
}
