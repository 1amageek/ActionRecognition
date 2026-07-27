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

## M4 Jetson execution and dataset screening evidence

The current reference provider was re-evaluated on WendyOS 0.18.1, JetPack
7.2, CUDA 13.2, and an NVIDIA compute capability 8.7 GPU. Four contiguous IPN
Hand slices passed through the production TensorRT pose provider, OpenVision
tracking, and ActionRecognition. Annotation labels were report metadata only
and were never recognition input.

| IPN slice | Frames with pose | Expected screening meaning | Current output | Result |
|---|---:|---|---|---|
| `G05` Throw left | 62 / 62 | image-right horizontal motion | rotary began, then cancelled; no completed swipe | Failed semantic match |
| `G06` Throw right | 61 / 61 | image-left horizontal motion | image-right swipe ended during the preparatory motion | Failed direction and phase |
| `D0X` Non-gesture | 60 / 60 | no gesture activation | no recognized observation | Passed this negative slice |
| `B0B` Two-finger pointing | 53 / 53 | pointing/interference evidence | two horizontal swipes ended; no pointing observation | Failed the IPN label mapping |

All 236 frames produced a pose and each slice retained one actor on one track.
End-to-end p95 latency ranged from 8.548128 to 9.371936 milliseconds;
ActionRecognition p95 ranged from 0.035296 to 0.036672 milliseconds. The
largest retained history was 61 compact samples and 4,392 bytes.

This proves the complete GPU-to-semantic execution path and its current
latency and bounded-history behavior. It does not prove gesture correctness.
In particular, the dataset evaluator's current `passed` status means only
that some gesture reached `ended`; it does not compare the recognized
identifier, direction, phase interval, or label mapping. The status must not
be used as an accuracy verdict until typed expected outcomes and temporal
scoring are implemented.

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
