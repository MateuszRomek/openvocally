import DictationCore

#if FEATURE_VOCABULARY
  import Vocabulary
#endif

/// What a dictation's text goes through before the paste.
enum TextStep {
  nonisolated static func processor() async -> TextProcessor {
    #if FEATURE_VOCABULARY
      let step = VocabularyStep()
      await step.load(VocabularyFile(folder: AppData.directory))
      return step.processor
    #else
      return .passThrough
    #endif
  }
}
