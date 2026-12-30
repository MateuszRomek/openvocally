import AVFoundation
import CoreMedia
import DictationCore
import Foundation
import Testing

@testable import AudioCapture

struct WatchdogLimitTests {
  @Test(arguments: [
    (Microphone.Transport?.some(.bluetooth), Duration.seconds(10)),
    (.builtIn, .seconds(5)),
    (.usb, .seconds(5)),
    (.other, .seconds(5)),
    (nil, .seconds(5)),
  ])
  func `only a Bluetooth mic gets the longer limit`(transport: Microphone.Transport?, limit: Duration) {
    #expect(CaptureLimits.watchdog(base: .seconds(5), transport: transport) == limit)
  }
}
