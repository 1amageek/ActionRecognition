# ActionRecognition Specification

## 1. Status and purpose

This document is the normative specification for `ActionRecognition`.

The portable core owns semantic observation contracts, actor-scoped temporal
state, provider capabilities, and the deterministic reference provider. A
runtime-specific model backend is a separate package that conforms to the
provider protocols; TensorRT, Core ML, or another inference runtime must not
become a dependency of this package.

`ActionRecognition` assigns human meaning to ordered visual observations. It
recognizes semantic static poses and temporal actions or gestures from
OpenVision output.

The package has no `Open` prefix because it is a new domain library rather than
an open reimplementation of an Apple framework.

```text
OpenVision observations
          |
          v
 actor association + bounded temporal evidence
          |
          v
 pose / action / gesture recognizers
          |
          v
 typed semantic observations
```

## 2. Terminology

The following terms are distinct:

| Term | Meaning | Owner |
|---|---|---|
| Joint observation | Geometric body or hand landmark with confidence | OpenVision |
| `VisionTrackID` | One visual tracking hypothesis within a source session and epoch | OpenVision |
| `ActorID` | Ephemeral human association across one or more visual tracks | ActionRecognition |
| Pose | Semantic interpretation of one body configuration | ActionRecognition |
| Action | Temporally extended human movement | ActionRecognition |
| Gesture | Intentional communicative action with phase and parameters | ActionRecognition |
| Pointing evidence | Scene-independent pointing origin, direction, and confidence | ActionRecognition |
| Target selection | Resolving pointing evidence against known objects | Interaction |
| Command intent | Device-independent requested effect | Interaction |
| Tool execution | IR, Matter, network, or actuator call | Lume |

Apple Vision exposes pose geometry but does not own the semantic classifier
that converts a sequence of poses into an action label. That semantic layer is
the reason this package exists.

## 3. Boundary

### 3.1 Owned responsibilities

`ActionRecognition` owns:

- normalization of compatible OpenVision observations for recognition;
- association of one or more `VisionTrackID` values with a session-scoped
  `ActorID`;
- bounded per-actor temporal windows;
- semantic static-pose classification;
- temporal action and gesture classification;
- gesture phase, such as candidate, began, changed, ended, or cancelled;
- scene-independent gesture parameters such as direction, angular delta,
  repetitions, velocity, and confidence;
- pointing origin and direction derived from pose geometry;
- recognition provider contracts and capabilities;
- recognition quality, uncertainty, and typed failure;
- cancellation, reset, and shutdown.

### 3.2 Excluded responsibilities

`ActionRecognition` must not:

- inspect camera devices or decode raw camera streams;
- implement body or hand landmark estimation;
- retain full image frames as recognition history;
- know that a scene object is a television, light, or air conditioner;
- intersect a pointing ray with registered appliance geometry;
- consume target-lock, target-acquisition, appliance-geometry, or target
  capability state as a recognition gate;
- decide what a gesture means for a selected appliance;
- authorize or execute a command;
- infer appliance or room state;
- render user feedback;
- let a VLM directly cause a tool call.

### 3.3 Dependency direction

```text
OpenCoreMedia
      |
      v
OpenVision
      |
      v
ActionRecognition
      |
      v
Interaction
```

`ActionRecognition` may depend on
[OpenVision](../../CoreFoundation/OpenVision/SPEC.md) and small shared value
packages. It must not depend on `Interaction` or `Lume`.

## 4. Input contract

The primary input is a timestamped batch of OpenVision observations from one
source frame. The recognizer must accept the minimum information needed for its
declared capability:

- monotonic frame timestamp;
- source frame identity;
- body and/or hand joints with confidence and availability;
- `VisionTrackID`, tracking-session identifier, and session epoch when
  available;
- typed coordinate-space, clock-domain, calibration, and transform provenance;
- optional object or motion observations for recognizers that declare them;
- source quality indicators.

Recognizers should consume compact observations, not images. An explicitly
image-dependent recognizer must declare that capability through a separate
input contract and must use an owner/lease rather than copying the frame.

Timestamp gaps, out-of-order input, duplicate frames, missing joints, tracking
changes, and actor ambiguity must have explicit semantics.

`VisionTrackID` is input evidence, never an alias for `ActorID`.
ActionRecognition owns the mapping:

```text
VisionTrackID(session A, epoch 1, track 7) --\
                                             -> ActorID(session X, actor 2)
VisionTrackID(session A, epoch 1, track 12) -/
```

The mapping may reconnect a visually lost and reacquired track when evidence
and policy allow it. That decision must expose confidence and provenance.
`ActorID` is session-scoped and pseudonymous; it must not imply biometric
identity or identity across restarts.

## 5. Output contract

The initial public model should cover these semantic values. Exact names may be
refined before API stabilization, but the information and ownership boundary
must remain:

### `PoseObservation`

- session-scoped `ActorID`;
- semantic pose identifier;
- confidence and evidence quality;
- source timestamp or time range;
- recognizer and model revision;
- contributing joint availability summary.

### `ActionObservation`

- session-scoped `ActorID`;
- semantic action identifier;
- confidence;
- start and latest evidence time;
- lifecycle phase;
- optional direction, displacement, velocity, angular change, or repetition
  parameters;
- recognizer and model revision.

### `GestureObservation`

- session-scoped `ActorID`;
- semantic gesture identifier;
- lifecycle phase;
- confidence and ambiguity;
- typed gesture parameters;
- source time range;
- correlation identifier across began/changed/ended observations.

### `PointingObservation`

- session-scoped `ActorID`;
- origin and normalized direction;
- source coordinate-space identifier;
- source camera or frame identifier;
- observation timestamp and typed clock domain;
- transform revision;
- calibration revision and calibration timestamp;
- transform validity interval;
- confidence and angular uncertainty;
- validity time range;
- supporting joints and handedness when known.

The pointing observation is scene-independent. It carries the provenance needed
for Interaction to transform the ray, but it contains no target candidate,
target-lock state, appliance geometry, or acquisition decision.

Semantic identifiers must not be unstructured strings at the system boundary.
The design should use typed identifiers or schemas that allow applications to
extend their vocabulary without modifying the core library.

## 6. Recognition architecture

```text
Frame observation batch
          |
          v
  RecognitionSession actor
          |
          v
 BoundedTemporalWindow
     /          \
    v            v
Reference rules  Provider session
     \          /
      v        v
 Evidence arbitration
          |
          v
 Semantic observations
```

The public provider boundary is split into two protocols:

- `ActionRecognitionProvider` owns provider metadata, session construction,
  and provider-level shutdown;
- `ActionRecognitionProviderSession` owns ordered update processing,
  diagnostics, reset, and session shutdown.

`RecognitionProviderDescriptor` reports provider kind, revision, and an
allocation-free `RecognitionCapabilitySet`. A provider must advertise only
capabilities implemented by its production execution path. Unsupported
capabilities fail explicitly; capability absence must not select a
semantically different fallback.

### 6.1 Rule and model recognizers

Rule-based and model-backed recognizers are both valid providers. They must
produce the same typed semantic evidence contract so they can be compared or
arbitrated.

A model provider may use TensorRT, Core ML, ONNX Runtime, or another runtime.
It belongs in an independently versioned adapter package such as
`ActionRecognitionTensorRT`. Runtime-specific types must not leak into the
portable public API and the portable package must not depend on that adapter.

The reference provider uses only compact pose and hand evidence. Its current
capabilities are:

| Capability | Evidence and lifecycle |
|---|---|
| Pointing | Stable aligned arm; a complete aligned index finger refines the ray |
| Horizontal swipe | Bounded wrist trajectory with began/changed/ended/cancelled phases |
| Rotary manipulation | Single-hand wrist-to-middle-MCP orientation change with lifecycle phases |
| Explicit cancel | Crossed-arm hold emitted once until the pose is released |

Arm-only pointing is an explicit evidence kind, not a silent substitute for
missing model execution. Rotary recognition requires hand evidence and does
not reinterpret a two-wrist body movement as the same gesture.

### 6.2 VLM role

A VLM may supply a low-frequency semantic candidate or resolve ambiguity, but
it must not be the sole real-time recognizer or command authority. VLM evidence
must carry provenance, timestamp, confidence, and expiry and must enter the
same arbitration contract as other recognizers.

## 7. Temporal and actor semantics

Temporal buffers must be bounded by duration and sample count. Each actor has
independent recognition state.

Required behavior:

- no cross-person mixing of joint histories;
- no direct reuse of `VisionTrackID` as `ActorID`;
- explicit, testable association and reassociation evidence;
- explicit cancellation when actor identity is lost or reassigned;
- reset or typed failure on invalid timestamp order;
- configurable tolerance for short observation gaps;
- gesture completion only after its declared end condition;
- hysteresis and debouncing around recognition thresholds;
- no repeated `began` event for the same correlation identifier;
- bounded parameter changes per unit time;
- shutdown finishes all event streams and releases model resources.

Multi-person input is a normal operating condition, not an exceptional edge
case.

## 8. Failure contract

Typed failures must distinguish at least:

- incompatible observation schema;
- missing required feature or joint set;
- invalid timestamp sequence;
- unknown actor transition;
- recognizer unavailable;
- model unavailable or incompatible;
- unsupported recognition capability;
- resource exhaustion;
- cancelled recognition;
- recognizer shut down;
- provider execution failure.

Low confidence is evidence, not necessarily a thrown failure. The output model
must distinguish “recognized with low confidence,” “no recognition,”
“ambiguous candidates,” and “recognizer could not execute.”

## 9. Performance and memory

The steady-state path must not copy or retain full frames. Pose and action
windows retain only compact numeric features and metadata needed by the
recognizer. Actor, active-track, and retired-track tables are bounded by the
configured actor count and preallocate contiguous storage. They deliberately
use bounded linear lookup rather than hashing because the Lume profile permits
four actors and this avoids hash-table allocation and rehash behavior on WASM.

One processed update owns two output collections: actor associations and
recognition decisions. The `lumeProofV1` structural budget therefore permits
two output-storage allocations per frame. This is an architectural allocation
bound, not a measured allocator count; measured allocation evidence must be
recorded separately before product qualification.

Each implementation must publish:

- maximum actors;
- maximum retained duration and samples per actor;
- feature-vector storage per actor;
- model working-set memory;
- expected input and output rates;
- p50 and p95 recognition latency;
- allocations per input frame;
- reset and shutdown cost.

Reusable contiguous feature storage, ranges, and scoped borrows should be
preferred over per-frame nested arrays. Any unsafe vectorization must be
contained behind a safe owner and tested against a reference implementation.

## 10. Concurrency and platform contract

The portable interfaces must compile with the fixed Swift 6.4 toolchain and
matching SDK for Native, WASM, and Embedded WASM.

Short synchronous per-actor state uses the same `Mutex<State>` contract on all
targets. Ordered asynchronous model execution or I/O uses an actor. No model
execution, callback, event emission, or `await` may occur under a mutex.

Providers declare target support as capabilities. Unsupported targets return a
typed failure; they do not produce placeholder recognitions.

## 11. Initial Lume recognition vocabulary

The library must remain vocabulary-extensible. The first validation vocabulary
is a fixture, not hardcoded product policy:

| Recognition | Required evidence | Output parameter |
|---|---|---|
| Pointing | arm/hand direction stable for a threshold duration | ray and uncertainty |
| Horizontal swipe | temporally valid hand trajectory independent of target state | direction and magnitude |
| Rotary manipulation | temporally valid circular hand trajectory independent of target state | signed angular delta |
| Cancel | explicit cancel pose or invalidated manipulation | cancellation reason |

The meanings “channel,” “volume,” and “temperature” belong to `Interaction`,
because the same rotary gesture means different effects for different targets.
Target acquisition also belongs exclusively to Interaction. Recognition emits
the same gesture evidence whether or not any target is currently available or
locked.

## 12. Implementation sequence

### Phase 0: contracts and fixtures

- Freeze input observation and timestamp semantics.
- Freeze `VisionTrackID` to `ActorID` association, reassociation, expiry, and
  provenance semantics.
- Freeze pointing coordinate, transform, clock-domain, and calibration
  provenance.
- Define extensible semantic identifiers and lifecycle phases.
- Create deterministic single-person and multi-person pose-sequence fixtures.
- Adopt a numeric `RecognitionBudgetProfile` supplied by the integrating
  product before implementing any recognizer. The profile must set precision,
  recall, false-positive rate, latency, maximum actors, temporal history,
  allocation, and memory limits. “Best effort” and unset values are invalid.

### Phase 1: actor and temporal core

- Implement actor routing, bounded windows, reset, gaps, cancellation, and
  shutdown.
- Verify memory bounds and stream completion.

### Phase 2: reference recognizers

- Implement pointing, swipe, rotary, and cancel recognition with a deterministic
  reference provider.
- Produce typed phase and parameter events.
- Test positive, negative, ambiguous, and incomplete gestures.

### Phase 3: model provider adapter

- Keep the public provider protocols in this package.
- Add one real model-backed implementation in an independently versioned
  adapter package.
- Differentially test model and reference feature preparation.
- Record model provenance and revision in output.

### Phase 4: Jetson performance

- Run against real OpenVision pose output.
- Measure end-to-end input rate, recognition latency, memory, allocations, and
  actor scaling.

## 13. Acceptance criteria

### 13.1 Portable core and reference provider

The first portable core release must demonstrate:

- a real OpenVision-to-recognition path;
- stable per-actor histories with two or more people;
- explicit `VisionTrackID` to `ActorID` association and reacquisition tests;
- pointing, swipe, rotary, and cancellation observations;
- identical gesture recognition behavior regardless of whether an upper
  Interaction layer has a target lock, because target state is not an
  ActionRecognition input;
- coordinate, clock-domain, transform, and calibration provenance on every
  pointing observation;
- validation and structural enforcement of the integrating product's numeric
  `RecognitionBudgetProfile`; measured accuracy remains product evidence;
- no full-frame history in the normal recognition path;
- typed differentiation of no match, ambiguity, unsupported, and execution
  failure;
- bounded memory under a long-running stream;
- deterministic shutdown with completed streams;
- Native, WASM, and Embedded WASM compile/link verification;
- target-specific runtime verification where executable;
- positive and negative behavior tests, including tracking loss and timestamp
  gaps;
- no appliance target selection or tool execution in this package.

### 13.2 Product qualification

Product readiness additionally requires all of the following external
evidence. These requirements do not move GPU runtime ownership into the
portable core:

- a real model-backed provider package when rule evidence is insufficient;
- accuracy measurement against representative ceiling-view pose and hand
  datasets;
- precision, recall, false-positive, and multi-person qualification against
  the active Lume budget;
- Jetson allocation, sustained-memory, throughput, and end-to-end latency
  measurements for every advertised production capability;
- integration validation through Interaction without target state entering
  ActionRecognition.

## 14. Handoff checklist

Before implementing:

1. Read the workspace `AGENTS.md`.
2. Read [OpenVision Specification](../../CoreFoundation/OpenVision/SPEC.md).
3. Inspect the actual OpenVision observation ownership and coordinate contracts.
4. Define the semantic vocabulary extension mechanism.
5. Define false-positive, latency, memory, and actor-count budgets.
6. Design actor association and temporal invalidation before adding models.
7. Mark every callable partial implementation with
   `FIXME(INCOMPLETE_IMPLEMENTATION)` and a typed failure.
