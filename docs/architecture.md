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

1. `VocabularyIndex.correction(of:)` finds every place that may be a term: the same letters in another case or spacing, a wrong spelling, or a close sound, each with a Polish ending. An English `'s` at the end stays as it is, and so do the symbols of a term such as `.env` or `Kahoot!` that the text already has. `Ending` has the endings by the kind of name. Three kinds of form are only for the same letters or a wrong spelling's, never for a close sound, and they never replace ordinary words, even when the wrong spelling is one, or words in capitals: an adjective name (Jagielskiego), a plural name without its last letter (do Jakuszyc) and a name in -ea (Ikei). So "Pula skim" is not Pulaski, and `nice` listed for Nice leaves "nic" alone. An ending it does not know, as in `deploye`, leaves the word alone. `SoundKey` knows Latin letters only, so a word with others, such as Greek or Japanese ones, is never a part of a close sound.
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

`VocabularyStore.save(_:in:as:written:)` is the one way to save a correction. With `written`, what the person wrote in place of the words heard, it asks more: the word alone is enough when the corrector then writes that text. Otherwise it lists the words heard without the ending they share with `written`, such as `strajp` for "strajpa" and "Stripe'a", when the corrector then writes the right text and the shorter spelling is not an ordinary word. `git hub` for GitHub is fine, because it has the name's own letters. Otherwise it lists the words as they were heard, if that writes the right text. Before it lists a spelling, it also corrects every form of the name, with and without that spelling. `VocabularyIndex.forms(of:)` has them: the endings of `Ending`, and the stem changes such as Wojtek and Wojtka. When a form comes out differently, the spelling is not listed. So `figm` is listed for Figma, and `git hubem` for GitHub or `wojtk` for Wojtek is not. For a word whose base form is not known, the forms of each name that it may come from count too. When no spelling works, only the word is saved. A fix in Transcripts knows only the word, so it passes no `written`.

A word saved without `isBaseCertain` gets `mayHaveEnding` in `vocabulary.json`, a field that other entries lack. The corrector writes such a word only for its own letters and for its wrong spellings with their endings, never for a close sound. So a saved "Zustanda" leaves "Zustand" and "Zustandem" alone. The field goes away when the person edits the word or its spellings, types the word on the page again, fixes it in Transcripts, or saves it again with a certain base form. An app version from before the field reads the file, ignores the field and drops it at its next save.

`VocabularyStore.learnedWords(field:paste:edited:)` finds the words to offer after a person edited a paste in another app. It is behind `FEATURE_LEARN_FROM_EDITS`. `EditedPaste` compares the field before and after, and keeps the small replacements inside the paste that sound alike. `LearnedWord.swift` then drops those where the words heard are ordinary, another name, the same name in another form or case, or have other digits. An offer that would change nothing in the vocabulary is dropped too. The term is the base form only when the ending or a dictionary shows it. Otherwise it is the word as written, and when it may have an ending `isBaseCertain` is false. All of this runs off the main actor, except the dictionary lookups, and the field's text is never logged or saved.

One rule judges every language. `WordDictionary` answers it, and for a text that is not Polish or English `SystemDictionary` says which answers count:

- **With a dictionary**, such as German or Czech, a heard word that it or the English one has gives no offer. Every German noun has a capital, so a word that can end a compound ("Haupttermin") is never offered.
- **Without one**, such as Romanian or Ukrainian, nothing tells an ordinary word from a misheard name. So the word heard needs a capital too, and almost the same sound. In Greek or Cyrillic text only a Latin name gives an offer ("Версель" and Vercel), because another word in the same letters is mostly the same name in another case. A common name, alone or with an ending, gives no offer. Neither does a word that only got letters: "Német" is an ordinary word and may be right, though the person wrote Németh.

macOS lists dictionaries that have no words and call everything right, and takes Latvian for Dutch. So a dictionary counts only when it has half of the text's words, and a word only when the dictionary has all its letters. A text under four words is Polish or English, unless it has a foreign letter or the dictionary of another language knows more of its words.

A name after an article, such as "dell'Ansa", gives no offer, because the corrector reads the two as one word.

`EditWatch` in `EditLearning` decides when such an edit is finished. It is a value type like `DictationMachine`: `handle(_:at:)` takes an event, such as a reading of the field, a dictation or a click on the offer, and returns effects, and `nextDeadline` says when to send the next `.tick`. It follows these rules:

- It watches one paste. The first reading that holds the pasted text as whole words, up to 3 s after the paste, is the starting point. A text under four words has to end at the caret when the app says where that is, so a short paste is not taken for the same word elsewhere. A longer one may also stand in the field just once, because the person may have moved on. Spaces around the text, quotes and line breaks may differ. The watch ends 2 minutes after that reading, or after the last change inside the pasted text. A fix under way then is finished and offered first. A new paste ends the old watch.
- `TextChange.followed` says whether a change is inside the pasted text, and follows that text through the changes. Text written at its edge is inside only when it goes on with the last word or takes the place of a deleted one. Everything else is the person's own text, such as the rest of the message. It does not keep the watch open.
- An empty field means that the message was sent. But a field with up to four words may hold only a name that the person clears to write it again, so there the watch stays on. A text with no more words than before, and none of the same, is then judged as a fix, and a longer one ends the watch. A text with the caret before it is the app's own placeholder and no typing.
- A fix is judged 1 s after the last key, or at once when the caret leaves the word, the field loses focus, the message is sent or a dictation starts. Typing makes a judgement that is still under way stale, and a send or a dictation does not.
- One offer shows at a time, for 5 s. The pointer and typing in the offer stop that time, and at least 2 s are left after them and after a dictation. A send does not end the offer.
- Someone without a vocabulary fixes many words of one text in a row. A fix hides the offer that shows, and the next judgement has all the fixes again. The word fixed last is offered first, and the others follow in the order of the text. So each pause offers the word just fixed, and each offer gets its 5 s once the person stops. The person's own text ends the offers that show or wait.
- An offer hides during a dictation and comes back at its word, or in the pill when the field does not hold the word any more. Another app in front ends the watch and its offers.
- A word and its fix do not come back in a session once the word was added, the offer showed for its whole time, or the person's own text ended it.

Each request has a `RequestID`, and an answer with an old one changes nothing. `FieldText` holds the text of the field. It prints only its length, and it refuses a text over 20,000 characters, where a key would cost too much. The types around it are `Wordless` and print only their names.

`EditLearner` owns the only `EditWatch` and does what it asks for. Everything about other apps runs on `FieldThread`, because Accessibility calls back on a run loop, and the text has to be read inside that call: a chat empties its field 40 ms after the last key. `OtherApps` is the protocol for every question to another app, so a test can be that app.

- **On and off.** `LearnerSwitch` has a learner while the switch in Settings is on and Accessibility is granted. The switch is on until the person turns it off. Otherwise there is no learner, and so no thread, observer or text. Turning it off removes the offer at once, and then the learner stops and puts the woken apps back. Quitting does the same and then writes a word that was just added. All of it has 2.5 s with the rest of the quit. When an app hangs for longer, that word is lost and woken apps stay on.
- **What it hears.** `DictationServices.onPasted` tells it of each dictation once its Command-V is posted, off the main actor. Paste Last and the person's own Command-V are not told of. `AppModel` passes on the phases that the pill shows, so an offer hides until the pill is free again.
- **Which field.** `EditLearner` takes the focused field of the app that the paste went to, if that app is still in front. It asks for the focus once, right after the paste. An app that is still waking up, as Safari is at the first question, or that answers late may name its field up to 3 s later. Then the first one named counts. `OpenField` is the only way to the text of a field. Before each reading it asks for the subrole, for whether the field takes text, and for its length. A password field, a field over the limit, or a field that does not answer is never asked for its text, and neither is any field while macOS protects the keyboard. Terminals and the editors in `PasteTarget` are left out. Another field is read only when the first one is dead, once, and it is watched only if it has most of the last text.
- **What of a wrong field is still read.** When the focus moves between the paste and the question for it, or an app that named none at first then names another field, the text of that field is read and compared with the paste. It is read at each change for up to 3 s, or until the focus leaves it, and nothing of it is kept. It is watched only if it has the same words as the paste. The field that takes the place of a dead one is read once.
- **Where the word is.** `OpenField.spot` asks the field for the rectangle. ChatGPT, Claude and Discord answer only for the pieces of text inside the field, so it asks those next. It refuses a place that reads as another word, is not one line high, or is out of sight. While an offer shows, it asks again every 100 ms, because no app tells when it scrolls.
- **Waking.** Apps built on Chromium name no focused field until `AXEnhancedUserInterface` is set on them. `AppWaker` sets it when a dictation starts in such an app. It sets it back on `stop()` and 20 minutes after the last dictation into that app. An app that had it on keeps it. While VoiceOver runs, `stop()` leaves the app on, and the 20 minutes start again. An app is known by its process id and its launch date, so a later app with the same id is left alone. When OpenVocally crashes, the app keeps it until that app restarts.
- **What stays.** With no watch there is no observer, no text and no timer, except the one that puts a woken app back. Each call to another app waits 0.25 s at most, a field that fails to answer ten times in a row is given up, and the search for a word's place ends at the first question without an answer or after 0.5 s. After `stop()` every call does nothing. The thread ends with the learner, and a learner that is dropped without `stop()` cleans up the same way.
- **Privacy.** `scripts/check-banned-apis.sh` refuses file, network, settings, clipboard and log calls and failure messages in this module. The spelling dictionaries remember the words they are asked, so the learner has a `VocabularyStep` of its own, which goes with it.

The transcript stays as it is. `FixableText` shows it in an `NSTextView`, because a SwiftUI `Text` does not say what is selected. When the text scrolls or changes width, the popover closes, or stays at its word while something is typed in it and the word is in sight.

`scripts/vocabulary` measures the corrector and the words learned from edits, and walks the page.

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
