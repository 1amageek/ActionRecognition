# ActionRecognition Implementation Progress

## M4 vertical slice

- [x] Swift 6.4 package and portable OpenVision dependency
- [x] Explicit `VisionTrackID` to session-scoped `ActorID` association
- [x] Bounded compact pose history without full-frame retention
- [x] Deterministic horizontal-swipe state machine
- [x] Typed `noMatch`, recognized lifecycle, cancellation, and failures
- [x] Ordered actor-isolated ingestion, reset, diagnostics, and shutdown
- [x] Native behavior tests
- [x] Regular WASM compile and link
- [x] Embedded WASM compile and link
- [x] IPN temporal fixture preparation
- [x] Jetson OpenVisionTensorRT integration execution
- [x] End-to-end latency and bounded-memory report

### M4 Jetson evidence

The first end-to-end execution completed on WendyOS 0.18.1, JetPack 7.2,
CUDA 13.2, and an NVIDIA compute capability 8.7 GPU. The evaluator processed
62 contiguous IPN Hand frames through the production TensorRT provider,
OpenVision tracking, and this package without using annotation labels as
recognition input.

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

The completed event was a rightward horizontal swipe with one correlation ID.
Its final normalized displacement was `0.09654018`, final velocity was
`0.08045015`, and final confidence was `0.69808507`. This is M4 execution
evidence, not accuracy qualification.

## Not declared as implemented

- Pointing recognition and coordinate provenance
- Rotary manipulation recognition
- Explicit cancel-pose recognition
- Model-backed recognition provider
- Accuracy qualification against the Lume proof budget
- Multi-person product-domain performance qualification

These capabilities remain specification tasks. No callable placeholder API is
provided for them, and the M4 vertical slice must not be described as the first
usable release defined by all acceptance criteria in `SPEC.md`.
