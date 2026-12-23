import Testing

@testable import DesignSystem

struct SoleHoverTests {
  @Test func `one element is lit when the pointer comes back to another without an exit`() {
    var hover = SoleHover<Int>()
    hover.report(1, isOn: true)
    #expect(hover.current == 1)
    hover.report(3, isOn: true)
    #expect(hover.current == 3)
  }

  @Test func `a late exit from the last element leaves the new one lit`() {
    var hover = SoleHover<Int>()
    hover.report(1, isOn: true)
    hover.report(3, isOn: true)
    hover.report(1, isOn: false)
    #expect(hover.current == 3)
    hover.report(3, isOn: false)
    #expect(hover.current == nil)
  }

  @Test func `a held hover stays as it is, wherever the pointer goes`() {
    var hover = SoleHover<Int>()
    hover.report(1, isOn: true)
    hover.report(1, isOn: false, isHeld: true)
    hover.report(3, isOn: true, isHeld: true)
    #expect(hover.current == 1)
  }
}
