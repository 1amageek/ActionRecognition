# ActionRecognition Implementation Progress

## Status definition

The portable core and deterministic reference provider are implemented. This
means the package can execute the required semantic path and can host a
runtime-specific provider. It does not mean the Lume product accuracy budget
has been qualified.

```text
OpenVision tracked pose + hand observations
                    |
                    v
          RecognitionSession actor
                    |
       +------------+-------------+
       |            |             |
    pointing      swipe      rotary / cancel
       |            |             |
       +------------+-------------+
                    |
                    v
        typed RecognitionDecision
```

## Portable core milestone

- [x] Swift 6.4 package with URL-only OpenVision dependencies
- [x] Public provider and provider-session protocols
- [x] Typed provider descriptor and allocation-free capability mask
- [x] Explicit `VisionTrackID` to session-scoped `ActorID` association
- [x] Reassociation grace period and expired-actor removal
- [x] Bounded compact pose history without full-frame retention
- [x] Deterministic horizontal-swipe lifecycle
- [x] Stable arm pointing with optional index-finger refinement
- [x] Explicit ambiguity for equally credible divergent pointing rays
- [x] Single-hand rotary lifecycle from wrist-to-middle-MCP orientation
- [x] Explicit crossed-arm cancellation pose
- [x] Input-gap invalidation for all temporal recognizers
- [x] Typed pose, action, gesture, pointing, no-match, and ambiguity contracts
- [x] Provenance validation for pose, action, and pointing observations
- [x] Ordered actor-isolated processing, reset, diagnostics, and shutdown
- [x] Native positive, negative, ambiguity, lifecycle, and failure tests
- [x] Regular WASM debug and release runtime smoke
- [x] Embedded WASM debug and release runtime smoke

## Portable runtime evidence

The runtime smoke constructs a real OpenVision pose observation, processes one
tracked frame, creates bounded actor state, validates diagnostics, shuts the
session down, and verifies the post-shutdown typed failure.

| Target | Configuration | Result |
|---|---|---|
| Native macOS arm64 | Swift 6.4 snapshot, 29 tests in 4 suites | Passed |
| WASM WASI | Debug | Passed |
| WASM WASI | Release | Passed |
| Embedded WASM WASI | Debug with Unicode data tables | Passed |
| Embedded WASM WASI | Release with Unicode data tables | Passed |

The fixed baseline is
`swift-6.4.x-DEVELOPMENT-SNAPSHOT-2026-07-17-a` with the matching regular and
Embedded WASM SDKs. The package has no target-specific shared-state branch;
ordered mutable session state is isolated by the same actor on all targets.

## M4 Jetson evidence

The earlier horizontal-swipe vertical slice completed on WendyOS 0.18.1,
JetPack 7.2, CUDA 13.2, and an NVIDIA compute capability 8.7 GPU. The evaluator
processed 62 contiguous IPN Hand frames through the production TensorRT pose
provider, OpenVision tracking, and ActionRecognition without using annotation
labels as recognition input.

| Measurement | Result |
|---|---:|
| Frames with pose | 62 / 62 |
| Actor and track continuity | 1 actor, 1 track |
| Horizontal swipe lifecycle | 1 began, 1 changed, 1 ended |
| Recognition p50 / p95 | 0.015776 / 0.017216 ms |
| Pose p50 / p95 | 8.240512 / 8.884928 ms |
| End-to-end p50 / p95 | 8.256064 / 8.901664 ms |
| Maximum retained compact samples | 61 |
| Maximum retained feature storage | 4,392 bytes |

This is execution and latency evidence for the earlier swipe slice. It is not
accuracy qualification for the expanded pointing, rotary, or cancellation
capabilities.

## Remaining product-qualification work

- [ ] Evaluate pointing, swipe, rotary, and cancel against representative
  ceiling-view datasets
- [ ] Measure precision, recall, and false-positive rate against
  `RecognitionBudgetProfile.lumeProofV1`
- [ ] Measure real allocator counts; the current value is a structural output
  allocation budget
- [ ] Run sustained multi-person memory and latency qualification on Jetson
- [ ] Implement a separate model-backed provider package if the reference
  provider cannot meet the measured accuracy budget
- [ ] Validate semantic integration with Interaction while preserving the
  target-state boundary

These items are intentionally not reported as implemented. No placeholder
model provider advertises unavailable capabilities.
