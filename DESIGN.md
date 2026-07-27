# ActionRecognition Design

## 1. Runtime data flow

```text
HumanBodyPoseTrackingUpdate
          |
          v
  validate frame and clock order
          |
          v
 associate VisionTrackID -> ActorID
          |
          v
 extract compact body/hand evidence
          |
          +--> bounded temporal window
          |
          +--> explicit cancel recognizer
          +--> pointing recognizer
          +--> single-hand rotary recognizer
          +--> horizontal swipe recognizer
          |
          v
 RecognitionUpdate(associations, decisions)
```

The package begins after OpenVision has produced geometric observations. It
does not own image buffers, pose inference, target selection, device meaning,
presentation, or execution.

## 2. Provider boundary

`ActionRecognitionProvider` describes and constructs recognition sessions.
`ActionRecognitionProviderSession` processes ordered tracked-pose updates and
owns session state. Runtime-specific adapters implement these protocols in
separate packages.

```text
ActionRecognition
  defines provider protocols and semantic values
        ^                         ^
        |                         |
reference rule provider    ActionRecognitionTensorRT
  portable implementation    optional adapter package
```

Capability selection is explicit. The reference provider advertises pointing,
horizontal swipe, rotary manipulation, and explicit cancellation. It does not
advertise generic pose or action classification. An absent capability is not
silently replaced with a different semantic operation.

## 3. Actor and temporal state

`RecognitionSession` is an actor because frame ordering and actor lifecycle are
part of correctness. Each actor owns independent temporal and recognizer state.

The Lume reference budget permits at most four actors. Active tracks, retired
tracks, and actor states therefore use preallocated `ContiguousArray` storage
with bounded linear lookup. This avoids dictionary hashing, rehash allocation,
and a tuple-metadata runtime failure observed in the fixed WASM toolchain.

Reassociation is explicit:

```text
active track --ended--> retired association --grace interval--> removed
                         |
                         +-- predecessor evidence --> same ActorID
```

Expired state is deleted before processing the next frame. A newly observed
track without valid predecessor evidence receives a new actor identifier.

## 4. Recognition arbitration

The reference provider executes in this order:

1. An explicit cancel pose cancels active manipulations and resets pointing.
2. Pointing evidence is evaluated independently of target state.
3. Rotary manipulation has precedence over wrist-only swipe evidence.
4. Swipe is evaluated only when rotary emits no observation.
5. If no recognizer emits evidence, the actor receives an explicit `noMatch`.

Both-arm pointing and simultaneous two-hand rotary evidence remain ambiguous
when the package cannot choose safely. The package does not select a target or
infer a product command to break the tie.

## 5. Zero-copy and allocation contract

The input observation is borrowed for synchronous feature extraction inside
the session call. The package never stores an image or an OpenVision pose
observation. It retains only fixed-layout numeric joint samples, timestamps,
and recognizer state.

| Path | Ownership | Copy/allocation behavior |
|---|---|---|
| OpenVision update input | Caller-owned value for the call | No image copy or retention |
| Compact actor history | Session-owned bounded ring | Allocated once per actor |
| Track and actor tables | Session-owned contiguous storage | Reserved at session creation |
| Capability set | Inline `UInt64` bit mask | No collection allocation |
| Recognition update | Returned owned value | Two output collections per frame |

`maximumAllocationsPerFrame` describes the two structurally required output
collections. It is not allocator instrumentation. Product qualification must
measure actual allocator activity and record the tool, workload, and build
configuration.

No unsafe pointer is used in ActionRecognition. If future SIMD or tensor
adapters require unsafe memory, the ownership, lifetime, alignment, binding,
and exactly-once deallocation contract must remain internal to that adapter and
must have differential tests against a safe reference path.

## 6. Failure contract

Invalid configuration, input ordering, provenance, semantic values, resource
limits, unavailable providers, unsupported capabilities, execution failures,
and shutdown are typed `ActionRecognitionError` values. Low confidence and no
recognition are semantic decisions rather than thrown execution failures.

No branch converts an unavailable model or invalid observation into a success
value. The reference provider does not claim generic pose/action capability.

## 7. Native, WASM, and Embedded shared-state matrix

| Logical state | Native storage/isolation | WASM storage/isolation | Embedded WASM storage/isolation | Read/mutation entry | Release |
|---|---|---|---|---|---|
| Session order and lifecycle | `RecognitionSession` actor | Same actor | Same actor | Provider-session async methods | `shutdown()` |
| Track association tables | Actor-isolated `ContiguousArray` | Same | Same | `process` only | Cleared by reset/shutdown |
| Per-actor windows and recognizers | Actor-isolated records | Same | Same | `process` only | Removed on expiry/reset/shutdown |
| Provider configuration | Immutable value | Same | Same | Initialization/read | Value lifetime |
| Provider lifecycle | `ReferenceProviderLifecycle` actor | Same actor | Same actor | `makeSession` / `shutdown` | `shutdown()` |

There is no `#if hasFeature(Embedded)` or `canImport(Synchronization)` branch in
the package. The same stored types, `Sendable` conformances, mutation entry
points, and shutdown behavior are compiled for every target.

## 8. Verification boundary

Portable runtime smoke validates construction, one real tracked-pose update,
actor-state retention, diagnostics, shutdown, and post-shutdown failure in
regular and Embedded WASM debug/release builds. Native tests validate positive,
negative, ambiguous, lifecycle, tracking, gap, provenance, and configuration
behavior.

Accuracy and product performance are separate evidence. They require labeled
datasets, a declared build and device configuration, and measured precision,
recall, false positives, latency, allocation, and sustained memory.
