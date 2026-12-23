import DictationCore

extension NotchInputs {
  mutating func apply(_ event: NotchEvent, at now: HostTime) {
    switch event {
    case .dictation(let phase): apply(phase, at: now)
    case .pointer(let display): pointerDisplay = display
    case .displays(let displays): menuBarDisplays = displays
    // From the release to the paste the pill stands still, and after it nothing needs the change.
    case .captures(let captures): if isLive { dictation?.captures = captures }
    case .video(let event): dictation?.apply(event)
    case .level(let level): dictation?.hear(level, at: now)
    case .hover(let target): if isLive { hover = HoverInput(target: target) }
    case .leave(let target):
      if isLive, hover?.target == target { hover?.endsAt = now.advanced(by: NotchCore.hoverGrace) }
    case .tick:
      if let deadline = connectingDeadline, now >= deadline { dictation?.voice = .connecting }
      if let end = hover?.endsAt, now >= end { hover = nil }
    }
    // A shape that goes away under the pointer reports no exit.
    if let hover, dictation == nil || !shows(hover.target) { self.hover = nil }
  }

  private var isLive: Bool { dictation?.voice.isLive == true }

  var connectingDeadline: HostTime? {
    guard let dictation, dictation.voice == .starting, let startedAt = dictation.startedAt else {
      return nil
    }
    return startedAt.advanced(by: NotchCore.connectingDelay)
  }

  var scene: NotchScene {
    if let dictation {
      return NotchScene(
        strip: .voice(dictation.voice), video: dictation.videoFace(isHovered: hover?.target == .pill),
        drop: CaptureDrop(dictation.captures, isListOpen: hover?.target == .drop))
    }
    if let notice { return NotchScene(strip: .notice(notice)) }
    if let flash { return NotchScene(strip: .flash(flash)) }
    return .hidden
  }

  private func shows(_ target: HoverTarget) -> Bool {
    switch target {
    case .pill: scene.strip != nil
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
    if level > NotchCore.speechThreshold {
      self.heardAt = now
      isQuiet = false
    } else {
      isQuiet = now >= heardAt.advanced(by: NotchCore.silenceDelay)
    }
  }

  fileprivate func videoFace(isHovered: Bool) -> VideoScene? {
    guard case .recording(let since, let asksToDiscard) = video else { return nil }
    if asksToDiscard { return VideoScene(firstFrameAt: since, face: .discardQuestion) }
    if isHovered { return VideoScene(firstFrameAt: since, face: .controls) }
    return VideoScene(firstFrameAt: since, face: voice != .recording || isQuiet ? .clock : .voice)
  }
}
