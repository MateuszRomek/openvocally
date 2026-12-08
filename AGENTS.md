# OpenVocally

Push-to-talk dictation for macOS in Swift and SwiftUI. Hold a shortcut, speak and release: the app transcribes on the Mac and pastes the text into the frontmost app.

- `make check` runs the lints, the tests and the build, as CI does. A failing lint names its fix.
- Dictation stays on the Mac. Use the network only for model downloads, app updates and features the user opts into.
- Keep the audio and transcription path off the main actor. A change to that path reports latency before and after, from `make dictation-harness`.
- Run `make smoke-idle` after a scene or menu change.
- Checkouts build and test in parallel, but only one Dev app runs at a time. Launch scripts refuse while another checkout's app runs and say how to free it. Run `make dev-status` before you launch, and quit what you started with `make dev-clean`.
- To prove a real paste into another app without touching this Mac, use `make vm-check` (`.agents/skills/verify-openvocally/features/vm-paste.md`).
- Build UI from native macOS controls first, then the `DesignSystem` components.
- An unfinished feature lands behind a Debug-only `FEATURE_<NAME>` flag. `scripts/check-feature-flags.sh --help` says where to define it.
