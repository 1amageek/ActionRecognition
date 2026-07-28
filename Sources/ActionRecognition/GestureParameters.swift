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
    case horizontalSwipe(HorizontalSwipeParameters)
    case rotaryManipulation(RotaryManipulationParameters)
    case cancel(reason: CancellationReason)

    /// The built-in semantic identifier associated with this parameter
    /// vocabulary.
    ///
    /// A custom identifier may deliberately reuse one of these typed payload
    /// shapes. A built-in identifier, however, must name this exact shape so a
    /// consumer cannot switch on one gesture and receive another gesture's
    /// payload.
    var builtInIdentifier: GestureIdentifier {
        switch self {
        case .horizontalSwipe:
            .horizontalSwipe
        case .rotaryManipulation:
            .rotaryManipulation
        case .cancel:
            .cancel
        }
    }

    func satisfiesIdentifierContract(
        for identifier: GestureIdentifier
    ) -> Bool {
        guard identifier == .horizontalSwipe
                || identifier == .rotaryManipulation
                || identifier == .cancel else {
            return true
        }
        return identifier == builtInIdentifier
    }

    /// Whether a direction has been committed.
    ///
    /// The recognizers commit exactly once, on `.ended`. `GestureObservation`
    /// enforces that this matches the phase, so a consumer that reads a
    /// direction is guaranteed to be reading a final answer.
    public var hasCommittedDirection: Bool {
        switch self {
        case .horizontalSwipe(let parameters):
            parameters.direction != nil
        case .rotaryManipulation(let parameters):
            parameters.direction != nil
        case .cancel:
            false
        }
    }

    /// A directional gesture must carry its direction on `.ended` and must not
    /// carry one on any other phase. Cancellations are not directional and are
    /// unconstrained.
    func satisfiesDirectionContract(for phase: GesturePhase) -> Bool {
        switch self {
        case .horizontalSwipe, .rotaryManipulation:
            hasCommittedDirection == (phase == .ended)
        case .cancel:
            true
        }
    }

    /// Normalized strength of the accumulated evidence, where `1` means the
    /// gesture has exactly reached its commitment threshold. Used to arbitrate
    /// between gestures that would commit on the same frame.
    func evidenceRatio(
        swipeMinimumDisplacement: Float,
        rotaryMinimumAngularDeltaRadians: Float
    ) -> Float {
        switch self {
        case .horizontalSwipe(let parameters):
            parameters.displacement / max(swipeMinimumDisplacement, .leastNormalMagnitude)
        case .rotaryManipulation(let parameters):
            parameters.angularDeltaRadians
                / max(rotaryMinimumAngularDeltaRadians, .leastNormalMagnitude)
        case .cancel:
            0
        }
    }

    var isValid: Bool {
        switch self {
        case .horizontalSwipe(let parameters):
            parameters.isValid
        case .rotaryManipulation(let parameters):
            parameters.isValid
        case .cancel:
            true
        }
    }

    var withoutDirection: Self {
        switch self {
        case .horizontalSwipe(let parameters):
            .horizontalSwipe(parameters.withoutDirection)
        case .rotaryManipulation(let parameters):
            .rotaryManipulation(parameters.withoutDirection)
        case .cancel:
            self
        }
    }
}
