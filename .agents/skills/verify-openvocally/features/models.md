# Models

The Models screen lists every speech model with its maker's logo, its languages, its size and its speed. **On this Mac** has the models that are installed, and **Available to download** has the others. The user downloads a model, cancels the download, makes a model active with **Use** and deletes one to free disk space. The active model has an **Active** tag, which reads **Loading** while the model loads. An active model that won't load has no tag: a line in its row says so, with **Download Again** or **Try Again** under it.

## Sub-features

- `models-download` **Download** shows the progress, then **Verifying**, and the row then offers **Use**. Other downloads are disabled meanwhile. A failed download shows its reason, with **Try Again** under it.
- `models-cancel` **Cancel** stops the download, the row offers **Download** again with no message, and no part of the model stays on disk.
- `models-use` **Use** moves the **Active** tag to that row and loads the model.
- `models-sections` a model stays in its section while it downloads and moves to **On this Mac** when it is installed. A delete moves it back. An empty section does not show. An active Apple model stays on this Mac while macOS gets a language for it.
- `models-languages` **25 languages** opens the list of a model's languages, with the preferred languages of macOS first under **Your Mac's Languages**. A long list, such as Whisper's, has a search field.
- `models-speeds` **What the speeds mean** opens the three speeds. Up and Down or a click choose one. **Hold, then let go**, Space or Return shows a sentence after the wait of that speed.
- `models-delete` **Delete…** asks first and says how much space it frees and, for the active model, which model replaces it. The only model left can't be deleted.

## How to get to it (user POV)

- Open the main window and choose **Models** in the sidebar, or **Settings** > **Open Models** when no model is ready.
- **Show in Finder** and **Delete…** are in the row's **More** menu and its context menu. Apple models have neither, because macOS manages their files.

## Driving it with the scripts

`-modelsHarness <dir> -dataFolder <dir>` walks the Models screen with stand-in models. A real download, **Use** and **Delete…** still need a person, or computer-use the user agreed to.

Preconditions:

- **Never delete a model the user downloaded, and never delete in a launch without `-modelFolder`.** A delete test uses an isolated model folder, with a small model in it. Copy `local-models/parakeet/parakeet-tdt-0.6b-v3-coreml` (about 460 MB) from the folder the doctor prints, or let the test download it. Cohere Transcribe 2.0 is 4 GB and takes as much again in Caches.

- **The page (script).** Run `scripts/models/page-shots.sh`. It clicks the languages of two models and the speeds, holds Space for each speed and times the sentence, then shows a download, a failed one, a model that loads, one that won't load, one just installed, and the narrowest window. Nothing is downloaded, loaded or deleted. `--appearance dark` keeps bright windows off the screen. It prints a `PASS` or `FAIL` line per check, exits 1 on a `FAIL`, and leaves `.build/models-page/<state>-<light|dark>.png`.
- **Logic (script).** Run `swift test --package-path OpenVocallyKit --filter 'ModelsTests|TranscriptionTests'`. Exit code 0. It covers download, cancel, a failed check, Use, delete with its replacement, and the compiled copies, all in temporary folders.
- **A model dictates (script).** Run `scripts/latency/dictation-harness.sh --runs 3 --model <id>`. It loads the model as **Use** does, but keeps the active model.
- **Download into an empty folder (person).** Run `make onboarding FRESH=1 STEP=model` (`onboarding.md`). It downloads over the network.
- **The screen (person or computer-use).** Run `scripts/with-debug-app.sh scripts/run-debug.sh -modelFolder <absolute scratch folder>` and open **Models**. Download Parakeet v3, cancel it, download it again, then add a second model to try **Use** and **Delete…**. After each step list the scratch folder: a cancel leaves no `.download` folder and a delete leaves no model folder. Quit with `make dev-clean`.
- **Proof.** Screenshots of the row before and after, and the listing of the scratch folder. List the real `local-models` folder before and after; it must not change.

## Gotchas

- `-dataFolder` isolates only the history, recordings and captures. The app still reads, downloads and deletes models in the real `~/Library/Application Support/com.openvocally.app.debug/local-models`.
- `-modelFolder <absolute path>` isolates the model files. A delete in that launch never touches the compiled copies in `~/Library/Caches/com.openvocally.app.debug/com.apple.e5rt.e5bundlecache`.
- Nothing isolates that Caches folder. Core ML picks it by bundle ID, so loading a model from a scratch folder can still add a compiled copy there. An unmarked copy goes with the next delete in a normal launch. Removing copies with a model can be driven only in a normal launch, so prove it with `CompiledCopiesTests`.
- Nothing isolates the active model either. **Use**, a download that finishes while the active model is missing, and a launch or a delete that falls back to another model all store `transcription.modelID` in the Debug app's preferences. Read it before with `defaults read com.openvocally.app.debug transcription.modelID`, and have the user pick their model again if it changed.
- The dictation harness never writes that preference. The page walk keeps its own in a separate preferences domain and checks that the stored one is the same at the end.
- The page walk makes the window draw as the active one, and SwiftUI builds no accessibility tree without an accessibility client, so it proves neither the background look nor VoiceOver. Nor does it prove the keyboard focus ring: Tab doesn't leave the sidebar in a window without the real keyboard.
