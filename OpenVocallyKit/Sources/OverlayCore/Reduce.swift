import CoreGraphics
import DictationCore

extension PillInputs {
  mutating func apply(_ event: PillEvent, at now: HostTime) {
    switch event {
    case .dictation(let phase): apply(phase, at: now)
    case .pointer(let display): pointerDisplay = display
    case .displays(let displays): menuBarDisplays = displays
    case .captures(let captures): if isLive { dictation?.captures = captures }
    case .video(let event): dictation?.apply(event)
    case .level(let level): dictation?.hear(level, at: now)
    case .hover(let target): if scene.isPressable { hover = HoverInput(target: target) }
    case .leave(let target):
      if scene.isPressable, hover?.target == target { hover?.endsAt = now.advanced(by: PillCore.hoverGrace) }
    #if FEATURE_LEARN_FROM_EDITS
      case .offer(let offer): self.offer = offer
    #endif
    case .tick:
      if let deadline = connectingDeadline, now >= deadline { dictation?.voice = .connecting }
      if let deadline = longWaitDeadline, now >= deadline { dictation?.isWaitLong = true }
      if let end = hover?.endsAt, now >= end { hover = nil }
    }
    // A shape with nothing to press, or one that goes away under the pointer, reports no exit.
    if let hover, !hears(hover.target) { self.hover = nil }
    #if FEATURE_LEARN_FROM_EDITS
      typingDisplay = scene.isTyping ? typingDisplay ?? pointerDisplay : nil
    #endif
  }

  /// Where the pill shows if that display has a menu bar.
  var display: CGDirectDisplayID? {
    #if FEATURE_LEARN_FROM_EDITS
      if let typingDisplay { return typingDisplay }
    #endif
    return pointerDisplay
  }

  private var isLive: Bool { dictation?.voice.isLive == true }

  var connectingDeadline: HostTime? {
    guard let dictation, dictation.voice == .starting, let startedAt = dictation.startedAt else {
      return nil
    }
    return startedAt.advanced(by: PillCore.connectingDelay)
  }

  var longWaitDeadline: HostTime? {
    guard let dictation, !dictation.isWaitLong else { return nil }
    return dictation.releasedAt?.advanced(by: PillCore.longWaitDelay)
  }

  var scene: PillScene {
    if let dictation {
      return PillScene(
        lead: .voice(dictation.voice), video: dictation.videoFace(isHovered: hover?.target == .pill),
        drop: CaptureDrop(dictation.captures, isListOpen: hover?.target == .drop),
        isWaitLong: dictation.isWaitLong)
    }
    if let notice { return PillScene(lead: .notice(notice)) }
    if let flash { return PillScene(lead: .flash(flash)) }
    #if FEATURE_LEARN_FROM_EDITS
      if let offer { return PillScene(lead: .offer(offer)) }
    #endif
    return .hidden
  }

  private func hears(_ target: HoverTarget) -> Bool {
    switch target {
    case .pill: scene.takesPointer
    case .drop: scene.drop != nil
    }
  }

  private mutating func apply(_ phase: DictationPhase, at now: HostTime) {
    switch phase {
    case .idle, .failed(.aborted):
      dictation = nil
      notice = nil
      flash = nil
    case .starting:
      if let dictation, dictation.voice == .starting || dictation.voice == .connecting { return }
      dictation = DictationInput(voice: .starting, startedAt: now)
      notice = nil
      flash = nil
    case .recording: enter(.recording, at: now)
    case .stopping, .transcribing: enter(.transcribing, at: now)
    case .pasting: enter(.pasting, at: now)
    case .complete:
      dictation = nil
      notice = nil
      flash = .pasted
    case .failed(let reason):
      dictation = nil
      notice = .failure(reason)
    case .awaitingManualPaste(let until):
      dictation = nil
      notice = .manualPaste(until: until)
    }
  }

  private mutating func enter(_ voice: Voice, at now: HostTime) {
    var next = dictation ?? DictationInput(voice: voice)
    if voice != .recording {
      next.video = .none
    } else if next.heardAt == nil {
      next.heardAt = now
    }
    next.voice = voice
    next.startedAt = nil
    next.releasedAt = voice.isLive ? nil : next.releasedAt ?? now
    if voice.isLive { next.isWaitLong = false }
    dictation = next
    if !voice.isLive { hover?.endsAt = nil }
  }
}

extension DictationInput {
  fileprivate mutating func apply(_ event: VideoEvent) {
    switch (event, video) {
    case (.picked, .none) where voice.isLive: video = .awaitingFirstFrame
    case (.started(let date), .awaitingFirstFrame): video = .recording(since: date, asksToDiscard: false)
    case (.trashPressed, .recording(let since, _)): video = .recording(since: since, asksToDiscard: true)
    case (.keepPressed, .recording(let since, _)): video = .recording(since: since, asksToDiscard: false)
    case (.ended, _): video = .none
    case (.picked, _), (.started, _), (.trashPressed, _), (.keepPressed, _): break
    }
  }

  fileprivate mutating func hear(_ level: Float, at now: HostTime) {
    guard voice == .recording, let heardAt else { return }
    if level > PillCore.speechThreshold {
      self.heardAt = now
      isQuiet = false
    } else {
      isQuiet = now >= heardAt.advanced(by: PillCore.silenceDelay)
    }
  }

  fileprivate func videoFace(isHovered: Bool) -> VideoScene? {
    guard case .recording(let since, let asksToDiscard) = video else { return nil }
    if asksToDiscard { return VideoScene(firstFrameAt: since, face: .discardQuestion) }
    if isHovered { return VideoScene(firstFrameAt: since, face: .controls) }
    return VideoScene(firstFrameAt: since, face: voice != .recording || isQuiet ? .clock : .voice)
  }
}
