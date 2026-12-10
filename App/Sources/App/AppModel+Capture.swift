import Dictation

extension AppModel {
  /// Screen capture is on without Screen Recording. Dictation still works, so Home shows it as
  /// its own notice rather than as unfinished setup.
  var captureNeedsPermission: Bool {
    captureFeature.screenCapture.needsPermission
  }

  func withScreenCaptures(_ services: DictationServices) async -> DictationServices {
    await captureFeature.services(services, database: history.database, paster: paster)
  }
}
