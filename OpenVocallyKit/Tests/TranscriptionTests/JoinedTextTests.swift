import Models
import ModelsTestSupport
import Testing

@testable import Transcription

struct JoinedTextTests {
  @Test(arguments: [
    (["設定を直したので、", "最初の言葉が出ます。"], "設定を直したので、最初の言葉が出ます。"),
    (["ひらがな", "カタカナ"], "ひらがなカタカナ"),
    (["すごい！", "「はい」と言う"], "すごい！「はい」と言う"),
    (["我们修复了设置，", "所以很快。"], "我们修复了设置，所以很快。"),
    (["转换成文字", "然后粘贴"], "转换成文字然后粘贴"),
    (["𠮷野家", "𠮷野家"], "𠮷野家𠮷野家"),
  ])
  func `Japanese and Chinese join without a space`(parts: [String], text: String) {
    #expect(JoinedText.join(parts) == text)
  }

  @Test(arguments: [
    (["글자로 바꾸고", "창에 붙여 넣습니다."], "글자로 바꾸고 창에 붙여 넣습니다."),
    (["It works.", "Next week"], "It works. Next week"),
    (["działa, ale", "źle"], "działa, ale źle"),
    (["Привет,", "мир"], "Привет, мир"),
    (["costs 5", "\"dollars\""], "costs 5 \"dollars\""),
  ])
  func `every other script joins with a space`(parts: [String], text: String) {
    #expect(JoinedText.join(parts) == text)
  }

  @Test(arguments: [
    (["新しい", "Mac を使う"], "新しいMac を使う"),
    (["Open the", "設定"], "Open the設定"),
    (["はい。", "Yes."], "はい。Yes."),
  ])
  func `Japanese on either side joins without a space`(parts: [String], text: String) {
    #expect(JoinedText.join(parts) == text)
  }

  @Test(arguments: [([], ""), (["one"], "one"), (["one", "", "two"], "one two"), (["", "一"], "一")])
  func `an empty part adds nothing`(parts: [String], text: String) {
    #expect(JoinedText.join(parts) == text)
  }

  @Test func `the runtime joins the pieces of a Japanese recording without a space`() async throws {
    let runtime = TranscriptionRuntime { _ in JapaneseTranscriber() }
    await runtime.activate(.hosted(.cohereNano))
    let recording = speech(2.5) + quiet(0.5) + speech(1)

    #expect(try await runtime.transcribe(recording) == "はい。はい。")
    await runtime.shutDown()
  }
}

private struct JapaneseTranscriber: Transcriber {
  let lookahead = Lookahead.pieces(shortest: 2 * second, longest: 4 * second)

  func transcribe(_ samples: [Float]) async throws(TranscriptionError) -> String { "はい。" }
}
