import DesignSystem
import SwiftUI
import Transcription

/// "25 languages" in a row's line of facts. A click lists them.
struct ModelLanguagesButton: View {
  let name: String
  let languages: [Locale]
  @State private var isOpen = false

  private var count: String { "\(languages.count) languages" }

  var body: some View {
    Button {
      isOpen.toggle()
    } label: {
      HStack(spacing: Space.xxs.points) {
        Text(count).harnessTarget("languages-text-\(name)")
        Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.secondary)
      }
      .textStyle(.callout)
    }
    .appButton(.inline, size: .small)
    .fixedSize()
    .accessibilityLabel("\(count), show the list")
    .popover(isPresented: $isOpen, arrowEdge: .bottom) {
      ModelLanguagesPopover(name: name, languages: languages)
    }
  }
}

/// Every language a model knows, the user's own first. It is only for reading: a model with a
/// language to choose has a `LanguagePicker` for that.
struct ModelLanguagesPopover: View {
  let name: String
  let languages: [Locale]
  @State private var query = ""
  @FocusState private var searching: Bool

  /// More than about three screens of the list.
  private var isLong: Bool { languages.count > 40 }

  private var list: LanguageList {
    LanguageList(
      languages: languages, preferred: Locale.preferredLanguages, region: ModelLibrary.region, query: query,
      name: LanguagePicker.name)
  }

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: Space.s.points) {
        SectionHeader(title: "\(languages.count) languages", detail: name)
          .accessibilityAddTraits(.isHeader)
        if isLong {
          TextField("Search", text: $query, prompt: Text("Search languages"))
            .textFieldStyle(.roundedBorder)
            .focused($searching)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Space.m)
      Divider()
      LanguageSections(list: list, first: "Your Languages", rest: "Other Languages") { locale in
        Text(LanguagePicker.name(of: locale))
      }
    }
    .frame(width: 260, height: 360)
    .onAppear { searching = isLong }
  }
}
