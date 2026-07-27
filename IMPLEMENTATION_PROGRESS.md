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
- [ ] IPN temporal fixture preparation
- [ ] Jetson OpenVisionTensorRT integration execution
- [ ] End-to-end latency and bounded-memory report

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
