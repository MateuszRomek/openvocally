import Dictation

extension AppModel {
  /// Screen capture is on without Screen Recording. Dictation still works, so Home shows it as
  /// its own notice rather than as unfinished setup.
  var captureNeedsPermission: Bool {
    #if FEATURE_CAPTURE
      captureFeature.screenCapture.needsPermission
    #else
      false
    #endif
  }

  func withScreenCaptures(_ services: DictationServices) async -> DictationServices {
    #if FEATURE_CAPTURE
      await captureFeature.services(services, database: history.database, paster: paster)
    #else
      services
    #endif
  }
}
