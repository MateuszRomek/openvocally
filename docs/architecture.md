# Architecture

This page explains how OpenVocally is put together: the modules, the path one dictation takes, what runs where, and where data lives. Read it before your first change. The design system is in [design.md](design.md), and the latency targets are in [latency-budgets.md](latency-budgets.md).

## Two layers

The code is split into a Swift package and a thin app target.

- `OpenVocallyKit/` is a Swift package with one library per area. The package builds and tests with `make test`, without the generated Xcode project. `make test` first runs `make whisper` to build the whisper framework, then `swift test`.
- `App/` is the macOS app target. It composes the modules, owns the windows, menus and settings, and holds the screens.
- `project.yml` describes the Xcode project. `make generate` creates `OpenVocally.xcodeproj` from it.

### Package modules

| Module | What it does |
| --- | --- |
| `DictationCore` | The shared types and the dictation state machine, `DictationMachine`. It has no dependencies. |
| `Hotkeys` | The keyboard event tap, shortcut bindings, chords, one-key holds and double taps. |
| `AudioCapture` | Opens the selected microphone, records 16 kHz mono audio, follows device changes, and publishes levels for the overlay. |
| `Models` | The model catalog, pinned manifests and the downloader. |
| `Transcription` | Installs and loads models, and runs the Parakeet, Whisper, Cohere and Apple speech engines. |
| `VocabularyCore` | Finds the user's terms in a transcript and writes them their way. It has no dependencies. |
| `Vocabulary` | The user's words around `VocabularyCore`: the text step, the vocabulary file, the macOS spelling dictionaries, and the models of the Vocabulary page and of a fix in Transcripts. |
| `EditLearning` | Reads the field that a dictation was pasted into, finds the words fixed there, and says when their offers come and go. Debug builds only so far. |
| `Paste` | Writes the transcript to the clipboard, posts Command-V, and restores the clipboard. |
| `Dictation` | `DictationPipeline`, which connects the state machine to capture, transcription, paste and storage. |
| `Overlay` | The dictation pill, one panel per display, the capsule that offers a corrected word at its place, and the Capture key's selection overlay. |
| `SoundCues` | The start, cancel and error sounds. |
| `Storage` | The SQLite database (GRDB) for transcripts, sessions and shortcuts, and the recording archive. |
| `Reporting` | The statistics and charts data for Home. |
| `Diagnostics` | The diagnostics file for bug reports, with logs that leave out user content. |
| `DesignSystem` | Tokens and components shared by every screen. |

### App target

`App/Sources` has one folder per area. `App/` holds `AppModel`, the composition root that starts the modules in order and shuts them down in order. `Home`, `Transcripts`, `Vocabulary`, `Models`, `Settings` and `Onboarding` hold the screens. `Debug/` holds the Design Gallery and the harnesses that drive the app in tests, and builds only in Debug.

## One dictation, start to finish

1. **Press.** The `Hotkeys` event tap sees the shortcut and sends a timestamped command into the pipeline.
2. **Record.** `AudioCapture` starts recording at the press and streams levels to the overlay.
3. **Transcribe early.** While you speak, `TranscriptionRuntime` transcribes the audio so far at each pause. Parakeet transcribes the whole recording. Whisper and Cohere transcribe it in pieces of 10 to 15 seconds.
4. **Release.** Capture stops and returns the samples. The runtime trims the trailing quiet and reuses each early result whose input has not changed, so it only decodes what is new.
5. **Process.** The `TextProcessor` writes the terms of the user's vocabulary their way. With an empty vocabulary it returns the text as it is.
6. **Paste.** `Paster` saves the clipboard, writes the text, posts Command-V into the frontmost app and restores the clipboard. If no text field has focus, the text stays on the clipboard for 10 seconds so you can paste it yourself.
7. **Save.** `Storage` saves the transcript and the session, and Home and Transcripts update.

## The state machine decides, the pipeline acts

`DictationMachine` in `DictationCore` is a value type. Its `handle(_:)` method takes an event, such as a key press or a finished transcription, and returns effects, such as "start capture" or "paste". It does no work itself, so tests drive it with plain values.

Each completion carries a session ID. A completion for an old session, or for a stage the session has already left, changes nothing. That one rule settles races between the user's commands and slow work, such as a cancel that arrives while a transcription runs.

`DictationPipeline` owns the only copy of the machine. Hotkey events and completions enter one inbox, and one loop drains it. The loop never waits on a service. It turns each effect into a job on a queue, and the job sends its result back through the inbox. Capture jobs run in order, transcription jobs run in order, and recording and save jobs run in order on their own queue, so disk writes never delay a transcription.

## What runs off the main actor

Dictation must feel instant, so nothing on the audio and transcription path waits for the main actor.

| Work | Where it runs |
| --- | --- |
| Keyboard event tap | A dedicated thread owned by `Hotkeys` |
| Pipeline loop and its job queues | A detached task (`DictationPipeline.run()` is `@concurrent`) |
| Recording | `AudioCapture`, behind a watchdog that replaces a recorder whose call hangs |
| Model loading and transcription | The `TranscriptionRuntime` actor |
| Vocabulary | The `VocabularyStep` actor. Only spelling lookups of new words run on the main actor |
| Clipboard and paste | The `Paster` actor |
| Recording files | The `RecordingArchive` actor |
| Reading the field of another app | The thread of `EditLearner`, also its actor's executor. It sleeps while nothing is watched |
| Sound cues | The `CueOutput` actor in `SoundCues`, on its own serial queue |
| Database | A GRDB `DatabasePool` in WAL mode |

The vocabulary is the one exception. Apple does not say that `NSSpellChecker` is safe off the main thread, so `SystemDictionary` looks each new word up on the main actor, one job per word, and keeps the answers. It waits at most 60 ms. A word without an answer by then counts as ordinary, and the text keeps it.

The main actor runs SwiftUI, `AppModel`, the overlay and the settings. It reads pipeline state from the `updates` stream and never blocks the pipeline. The pill's panels never become the key window, so they cannot take focus from the app that receives the paste. The one overlay window that can is the word offer's text field (`WordFieldPanel`, Debug builds only so far), and a dictation that covers the offer closes it.

## Speech models

Seven models ship in the catalog (`OpenVocallyKit/Sources/Models/ModelCatalog.swift`):

- Parakeet v3 and Parakeet Ultra run on Core ML through FluidAudio.
- Whisper Turbo runs on whisper.cpp with Metal. `make whisper` builds whisper.cpp from a pinned commit with one patch from `scripts/whisper`.
- Cohere Transcribe 2.0 Nano and Cohere Transcribe 2.0 run on Core ML through FluidAudio.
- Apple Dictation and Apple Speech run through SpeechAnalyzer on macOS 26 or newer. macOS installs their files, one set per language.

`ModelID.provider` is the one switch from a model to where it comes from: `.hosted(HostedModel)` for the five models OpenVocally downloads, `.system(SystemModel)` for the two that macOS installs. Every other fact about a model, such as its engine, its install path and how it loads, derives from that value. A new model or engine fails the build at each switch that must handle it.

The app downloads no hosted model until the user picks one. `ModelDownloader` first checks that the disk has room for the files and, for a Core ML model, for the compiled copy Core ML makes on the first load. It then fetches each file from Hugging Face at a pinned revision into a hidden folder, checks its size and SHA-256 against `ModelManifests.swift`, and then moves the model into place. `scripts/models/pin-manifests.py` generates the manifests. `ModelFolder` is the only reader of a manifest, so tests swap in small ones by building a folder with them.

Core ML keeps the compiled copies in `~/Library/Caches/<bundle ID>/com.apple.e5rt.e5bundlecache`, named by a hash that doesn't identify the model. `CompiledCopies` therefore marks each copy that appears while only one model loads with an extended attribute, `com.openvocally.model`, that holds the model's id. A copy stays unmarked when two models loaded at once, when the app quit during the load, or when an app version from before the marking made it.

`ModelFolder.delete` removes the model's files and every copy that isn't marked for another installed model, so the unmarked ones go too. While a model loads, the unmarked copies wait until the last load ends, because that load may still be writing one. The file `com.openvocally.interrupted-delete`, next to Core ML's folder, exists from the start of a delete until its copies are gone. When the app quits or crashes first, the next launch finds that file and finishes the delete before it loads a model. A launch without that file removes nothing. Downloading a model again removes copies by the same rule. An installed model can lose an unmarked copy this way. It keeps working while it is loaded, and its next load compiles a new copy, once. On an M1 Pro that load takes 24 to 29 s for Parakeet v3 and Nano instead of about 0.5 s. Each such load also leaves a Neural Engine program in macOS's own cache, 0.46 GB for Parakeet v3 and 0.37 GB for Nano. The app can't read or delete that cache, so free disk space drops by more than the app's own folders grow.

`Provisioner` (`OpenVocallyKit/Sources/Transcription/Provisioner.swift`) checks, installs and removes both kinds. A system model needs a language before it can be checked or loaded. `ResolvedModel` holds a model together with that language, and it is what the runtime loads, so a system model without a language cannot reach the loader.

`ModelLibrary` owns what the Models screen shows. It keeps one entry per model in `ModelStates`, and each entry runs at most one piece of work at a time: a check, an install or a removal. An entry's result is written only with the token its work was given, so a slow check cannot overwrite an install that finished after it started. Views read `state(of:)` and never ask which kind of model they show. After every change the library works out what the runtime should hold and applies it from one task, in order.

`TranscriptionRuntime` loads the active model at launch and after a model change. It unloads the model after 20 idle minutes and loads it again at the next dictation. While you speak it calls the model's `keepWarm()` once a second. Most engines run a short silent pass there. On an M1 Pro, Cohere Transcribe 2.0 runs on the CPU from a 4 GB file that Core ML maps into memory, so its ping reads that file back in when macOS dropped it (`MappedFiles`). The dictation harness loads a model through `Provisioner.prepare` and the runtime alone, so it never starts `ModelLibrary` or changes the stored active model.

## Vocabulary

A vocabulary entry is a term and its wrong spellings, `soundsLike` in `vocabulary.json`. A wrong spelling always becomes the term, even when it is an ordinary word, because the user listed it: with `kursor` for Cursor, every "kursor" changes. It keeps its ending, so `kodeks` for Codex turns "kodeksu" into "Codexu". The term itself can be listed as well: "move the cursor" changes only when `cursor` is a wrong spelling of Cursor. `VocabularyIndex` prepares the entries once per change. A correction then takes three steps:

1. `VocabularyIndex.correction(of:)` finds every place that may be a term: the same letters in another case or spacing, a wrong spelling, or a close sound, each with a Polish ending. An English `'s` at the end stays as it is, and so do the symbols of a term such as `.env` or `Kahoot!` that the text already has. `Ending` has the endings by the kind of name. The forms of an adjective name (Jagielskiego) and of a name in -ea (Ikei) need the same letters, and never replace ordinary words: "Pula skim" is not Pulaski. An ending it does not know, as in `deploye`, leaves the word alone. `SoundKey` knows Latin letters only, so a word with others, such as Greek or Japanese ones, is never a part of a close sound.
2. The `WordDictionary` says which of the words heard there are ordinary.
3. `Correction.text(ordinary:)` replaces the wrong spellings and the places that are not ordinary words, the closest match first.

A correction leaves paths, addresses and code alone, a listed spelling too: with `kursor` for Cursor, `kursor/mysz`, `@kursor` and `kursor.app` stay as they are. That is the one exception to the rule. So a spelling such as `foo/bar` or `x & yz` can never work, and the app refuses it. A hyphen is no part of this: "cloud code-review" becomes "Claude Code-review" when `cloud code` is listed. Several words before a hyphen that nobody listed stay, because "in post-processing" is not InPost.

A wrong spelling counts as listed only with the spaces it has in the list. Heard with others, such as "tonie" for `to nie`, it is left alone when it is ordinary words, like everything else that nobody listed.

A term's own words, such as `visual studio`, always get their capitals. Words that only joined are the term, such as `use state` and `web socket`, are ordinary English words too. In a Polish sentence they are the term, unless they are all Polish words and one of them is not English, as in `super sprawa`. The Polish dictionary also has `change`, `set` and `turbo`, so `change set` is ChangeSet there. In any other sentence they need a sign: a capital, an article before `use state`, or no subject or modal verb before `web socket`. A term that does not show it is two words, such as Tailscale, is never joined there from ordinary words.

`VocabularyStep` gives a correction 150 ms. After that the text goes on as it was heard, so a long text never holds up the paste. An empty vocabulary never asks the spelling dictionaries, at launch or in a dictation.

`VocabularyStore` owns the words and is the only writer of `vocabulary.json`. After a change it first gives the words to `VocabularyStep`, so the next dictation uses them, and then writes the file. One task does both, in order, and changes made while it works go into its next round. `load()` and `startOver()` run one at a time, so a file that is being read is never set aside. When the file can't be read, the store refuses changes until the user starts a new list, and that renames the old file instead of replacing it. A file that no longer decodes at a save is renamed too. A person who edits the file by hand must quit the app first, because the app reads it once.

`VocabularyPage` holds what the page shows: the search, the new word, and the side of a row that is being edited. The field above the list takes the word alone, because the corrector finds close sounds by itself. The row of the last new word shows **Add** on its left side, where a wrong spelling goes. A row is the wrong spellings, an arrow and the word. Either side turns into a text field in place, and the left one takes a list with commas. Return or a loss of focus keeps what is typed, and Escape does not. A wrong spelling belongs to one word, so it leaves the word that had it. A rename to a word that exists merges the two. The row says when a wrong spelling can't work: it has under three letters or over four words, it has symbols that only a path, an address or code has, or it is another word of the list. Deleting a word that is being edited first keeps what is typed, so Undo brings that back too.

`VocabularyFix` adds a word from the detail of a transcript. The person selects up to four words there, and `VocabularyIndex.wrongSpelling(in:touching:)` grows the selection to whole words. A part of a path, an address or code offers nothing, because the next dictation would not change it. A popover at the words shows **Fix**, then a field that starts with the words heard. `VocabularyStore.outcome(of:in:as:)` first judges the selected words in their transcript, without a change:

- The words become a wrong spelling. When they are ordinary words, the popover says that every one of them will change, unless they are a part of another word of the list that stays there.
- A spelling of another word moves to this one. Words that are another word themselves can't be a spelling, and the popover says so.
- When the word alone already writes what was heard, only the word is added. Vercel does that with "wersela", which as a wrong spelling would lose its ending, and useState with "use state" in a Polish sentence.

`VocabularyStore.save` saves that fix. `learn` saves a word fixed in another app, where the person also wrote its ending. It lists a wrong spelling only when the word alone does not give what the person wrote, and without the ending if that works: `strajp` for "strajpa" and "Stripe'a". A spelling that would change another form of the name is not listed, so `wojtk` is not listed for Wojtek.

When the base form of a word is not certain, its entry gets `mayHaveEnding` in `vocabulary.json`. The corrector then never writes the word for a close sound, so a saved "Zustanda" leaves "Zustand" alone. The mark goes away when the person edits the entry or saves the word again with a certain base form.

The transcript stays as it is. `FixableText` shows it in an `NSTextView`, because a SwiftUI `Text` does not say what is selected. When the text scrolls or changes width, the popover closes, or stays at its word while something is typed in it and the word is in sight.

`scripts/vocabulary` measures the corrector and the words learned from edits, and walks the page.

### Words learned from edits

Debug builds only so far, behind `FEATURE_LEARN_FROM_EDITS`. When the person fixes a misheard word in the text just pasted, the app offers to add it. `VocabularyStore.learnedWords` finds the words off the main actor. It compares the field before and after, and keeps small replacements inside the paste that sound alike. It drops a fix when the words heard are ordinary, another name or another form of the same name, and when the vocabulary already writes the word. The term is the base form when the ending or a dictionary shows it, and otherwise the word as written.

`SystemDictionary` guesses the language of a text in two ways. A correction takes the dictionary of every language that the text may be in, so it changes too little rather than too much. Without a dictionary for it, every word counts as ordinary. An offer takes one language, whose dictionary must know half of the text's words. Without such a dictionary, as in Romanian or Ukrainian, nothing tells an ordinary word from a misheard name. An offer then needs a word heard with a capital that sounds almost the same as the name.

`EditWatch` decides when a fix is finished. It is a pure value like `DictationMachine`, and the reasons for its times are comments there.

- **One watch.** It starts when the field shows the pasted text. It ends 2 minutes after the last change in that text, or with the next paste.
- **When a fix is judged.** 1 s after the last key, or at once when the caret leaves the word, the field loses focus, the message is sent or a dictation starts.
- **How long an offer stays.** 5 s, one offer at a time, the word fixed last first. The pointer on the offer and typing in it stop the time. During a dictation the offer hides and comes back.
- **Where it shows.** At the word, or in the pill after a send or when the app does not say where the word is.
- **What ends it.** The person's own text, or another app in front, OpenVocally itself too. A click on the offer does not bring OpenVocally to the front. A word that was added or shown for its whole time is not offered again in that session.

`EditLearner` does what `EditWatch` asks for. Except for the check of the front app at the paste, it talks to other apps only on `FieldThread`. The text must be read inside the Accessibility callback, because a chat empties its field 40 ms after the last key. Tests put a fake app behind the `OtherApps` protocol.

- **On and off.** `LearnerSwitch` has a learner only while the switch in Settings is on, as it is at first, and Accessibility is granted. Without a learner there is no thread, observer or text. Turning it off and quitting put woken apps back, except while VoiceOver runs, and finish a save, within the 2.5 s that a quit has.
- **Which field.** The one with the focus right after the paste, in the app that got the paste. `OpenField` never asks for the text of a password field, of a field over 20,000 characters, or while macOS protects the keyboard. Terminals and the editors in `PasteTarget` are left out.
- **Where the word is.** ChatGPT, Claude and Discord answer only for the pieces of text inside the field, so `OpenField.spot` asks those too. While an offer shows it asks every 100 ms, because no app tells when it scrolls.
- **Waking.** Apps built on Chromium name no field until `AXEnhancedUserInterface` is set. `AppWaker` sets it when a dictation starts there. It puts it back 20 minutes after the last one, or when the learning goes off. While VoiceOver runs, the app stays on: VoiceOver needs it too. After a crash the app keeps it until that app restarts.
- **Privacy.** `scripts/check-banned-apis.sh` refuses file, network, settings, clipboard and log calls in this module. The learner has its own `VocabularyStep`, because the dictionaries remember the words they are asked.

## Storage

All data lives under `~/Library/Application Support/<bundle ID>`. Debug and Release builds have different bundle IDs, so they never share data.

- `openvocally.sqlite` is the database. Migrations are named, ordered and append-only. A shipped migration is never edited. A new one comes with a committed snapshot (`scripts/storage/record-snapshot.sh`) that the tests check.
- `vocabulary.json` holds the user's vocabulary, with a version number. Without the file the vocabulary is empty. A file that couldn't be read is kept as `vocabulary-<time>-<random>.json` once the user starts a new list.
- `recordings/` holds the audio of a dictation while it transcribes. The audio of a failed dictation stays in `recordings/failed` for 7 days. `RecordingArchive` deletes expired audio at launch and every 24 hours.
- `local-models/` holds the downloaded models.
- `Captures/` holds the screenshots and videos taken while dictating, named `<UTC time>-<random>.png|mp4` when taken and never renamed. The database stores each file name with its transcript. Deleting a transcript, by hand or through retention, queues its files in `capture_trash`, and `CaptureStore` deletes them.

Preferences, such as the theme and the sound volume, live in `UserDefaults`. Secrets would go in the Keychain. The app stores none today.

## Updates

Every build links Sparkle, but only a build whose `Info.plist` names a feed creates an updater (`App/Sources/App/Updates.swift`). Release builds made by `scripts/release.sh` set the feed. The script sets the feed URL and the EdDSA public key in `Info.plist`, signs and notarizes the app, adds the update to `appcast.xml`, and creates the GitHub release. Installed apps read `appcast.xml` from `main`.

A build without a feed URL has no updater. That covers every build from source. A scheduled check never opens a window, because a window that takes focus during dictation would receive the paste. The app shows a found update in its menu instead.
