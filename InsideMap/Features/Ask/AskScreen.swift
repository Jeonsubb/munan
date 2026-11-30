import AVFoundation
import SwiftUI

/// 질문 하나와 그에 대한 답(사실 문장 묶음).
struct AskEntry: Identifiable, Hashable {
    var id = UUID()
    var question: String
    var interpretation: Interpretation?
    var facts: [VenueFact]
    /// 주제 칩을 눌러 바로 본 경우 true
    var isDirectTopic = false
}

@MainActor
@Observable
final class AskViewModel {
    let venue: Venue
    private let interpreter = QuestionInterpreter()
    private let synthesizer = AVSpeechSynthesizer()
    var entries: [AskEntry] = []
    var text = ""
    var isThinking = false
    private(set) var facts: [VenueFact] = []
    private(set) var isReady = false

    init(venue: Venue) {
        self.venue = venue
    }

    var isModelAvailable: Bool { interpreter.isModelAvailable }

    func prepare(environment: AppEnvironment) async {
        guard !isReady else { return }
        let congestion = await environment.parking.congestion().value
        facts = VenueFactBuilder.facts(.init(venue: venue, scene: environment.venues.scene(for: venue.id), park: environment.venues.park,
                                             mobility: environment.mobility, congestion: congestion))
        isReady = true
    }

    func ask(_ question: String) async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isThinking else { return }
        text = ""
        isThinking = true
        let interpretation = await interpreter.interpret(trimmed)
        let matched = facts.filter { interpretation.topics.contains($0.topic) }
        let entry = AskEntry(question: trimmed, interpretation: interpretation, facts: matched)
        entries.append(entry)
        isThinking = false
        announce(entry)
    }

    func show(topic: AskTopic) {
        let entry = AskEntry(question: String(localized: topic.title), interpretation: Interpretation(topics: [topic], method: .keywords),
                             facts: facts.filter { $0.topic == topic }, isDirectTopic: true)
        entries.append(entry)
        announce(entry)
    }

    private func announce(_ entry: AskEntry) {
        let message = entry.facts.isEmpty ? String(localized: "이 질문에 해당하는 확인된 정보가 없습니다.") : String(localized: "답변 \(entry.facts.count)개를 표시했습니다.")
        AccessibilityNotification.Announcement(message).post()
    }

    /// 답을 소리로 읽는다(기기 안의 음성 합성).
    func speak(_ entry: AskEntry) {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: entry.facts.map(\.text).joined(separator: " "))
        utterance.voice = AVSpeechSynthesisVoice(language: AppLanguage.current == .en ? "en-US" : "ko-KR")
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

struct AskScreen: View {
    @Environment(AppEnvironment.self) private var environment
    var venue: Venue
    @State private var model: AskViewModel?
    @FocusState private var inputFocused: Bool

    private var suggestions: [String] {
        [String(localized: "앞사람이 일어서면 무대가 보이나요?"),
         String(localized: "자리까지 계단 없이 갈 수 있나요?"),
         String(localized: "차 가지고 가도 될까요?"),
         String(localized: "불이 나면 어디로 나가요?")]
    }

    var body: some View {
        Group {
            if let model { content(model) } else { ProgressView("확인된 정보를 모으는 중입니다.") }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("AI에게 묻기")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model == nil {
                let created = AskViewModel(venue: venue)
                await created.prepare(environment: environment)
                model = created
            }
        }
        .onDisappear { model?.stopSpeaking() }
    }

    private func content(_ model: AskViewModel) -> some View {
        @Bindable var model = model
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    intro(model)
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            Task { await model.ask(suggestion) }
                        } label: {
                            Label {
                                Text(verbatim: suggestion).multilineTextAlignment(.leading)
                            } icon: {
                                Image(systemName: "text.bubble")
                            }
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(AskTopic.allCases) { topic in
                            Button { model.show(topic: topic) } label: {
                                Label { Text(topic.title) } icon: { Image(systemName: topic.symbolName) }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 6)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("ask.topic.\(topic.rawValue)")
                        }
                    }
                    ForEach(model.entries) { entry in
                        AskEntryView(entry: entry, venueName: venue.name.text()) { model.speak(entry) }
                            .id(entry.id)
                    }
                    if model.isThinking {
                        ProgressView("질문을 이해하는 중입니다.")
                            .frame(maxWidth: .infinity)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.entries.count) {
                withAnimation(nil) { proxy.scrollTo(model.entries.last?.id, anchor: .top) }
            }
        }
        .safeAreaInset(edge: .bottom) { inputBar(model) }
        .sensoryFeedback(.success, trigger: model.entries.count)
    }

    private func intro(_ model: AskViewModel) -> some View {
        SolidCard {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 10) {
                    Label {
                        Text("AI는 지어내지 않습니다").font(.headline)
                    } icon: {
                        Image(systemName: "sparkles").foregroundStyle(.tint)
                    }
                    FlowLayout(spacing: 8) {
                        if model.isModelAvailable {
                            InfoBadge(kind: .verified, title: "기기 안에서 실행")
                        } else {
                            InfoBadge(kind: .needsCheck, title: "낱말 대조 방식")
                        }
                        InfoBadge(kind: .verified, title: "서버 전송 없음")
                    }
                }
                Spacer(minLength: 0)
                InfoButton(title: "AI를 어떻게 쓰나요?", lines: [
                    String(localized: "AI는 질문을 이해하는 데만 씁니다. 답은 이 앱이 공식 자료에서 확인한 문장을 그대로 보여 줍니다."),
                    String(localized: "AI가 문장을 지어내지 않으므로, 확인되지 않은 시설을 있다고 하거나 없다고 하는 일이 없습니다."),
                    model.isModelAvailable
                        ? String(localized: "질문 이해에는 기기 안에서 실행되는 Apple의 언어 모델을 씁니다. 질문은 기기 밖으로 나가지 않습니다.")
                        : String(localized: "이 기기는 기기 내 AI를 지원하지 않아, 질문에 들어 있는 낱말을 대조하는 방식으로 이해합니다."),
                ])
            }
        }
        .accessibilityIdentifier("ask.intro")
    }

    private func inputBar(_ model: AskViewModel) -> some View {
        @Bindable var model = model
        return HStack(alignment: .bottom, spacing: 10) {
            TextField("궁금한 것을 적어 주세요", text: $model.text, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit { send(model) }
                .frame(minHeight: 44)
                .accessibilityIdentifier("ask.input")
            Button {
                send(model)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(.largeTitle))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .tint(Color.actionFill)
            .disabled(model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isThinking)
            .accessibilityLabel(Text("질문 보내기"))
            .accessibilityIdentifier("ask.send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
        .overlay(alignment: .top) { Divider() }
    }

    private func send(_ model: AskViewModel) {
        let question = model.text
        inputFocused = false
        Task { await model.ask(question) }
    }
}

private struct AskEntryView: View {
    var entry: AskEntry
    var venueName: String
    var onSpeak: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(verbatim: entry.question).font(.title3.weight(.bold))
            } icon: {
                Image(systemName: entry.isDirectTopic ? "list.bullet" : "person.wave.2")
            }
            .accessibilityAddTraits(.isHeader)

            if let interpretation = entry.interpretation, !entry.isDirectTopic {
                understanding(interpretation)
            }

            if entry.facts.isEmpty {
                SolidCard {
                    Label {
                        Text("확인된 정보가 없는 질문입니다. 위의 주제 버튼을 눌러 보세요.").font(.subheadline)
                    } icon: {
                        Image(systemName: "questionmark.circle").foregroundStyle(StatusTone.warning.color)
                    }
                }
                .accessibilityIdentifier("ask.noAnswer")
            } else {
                ForEach(entry.facts) { fact in
                    FactCard(fact: fact)
                }
                Button(action: onSpeak) {
                    Label("소리로 듣기", systemImage: "speaker.wave.2").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("ask.speak")
            }
        }
        .padding(.top, 8)
    }

    private func understanding(_ interpretation: Interpretation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(interpretation.method == .onDeviceModel ? "AI가 이해한 주제" : "낱말로 찾은 주제",
                  systemImage: interpretation.method == .onDeviceModel ? "sparkles" : "text.magnifyingglass")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.subtleText)
            if interpretation.topics.isEmpty {
                Text("해당하는 주제 없음").font(.subheadline)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(interpretation.topics) { topic in
                        Label { Text(topic.title) } icon: { Image(systemName: topic.symbolName) }
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ask.understanding")
    }
}

private struct FactCard: View {
    var fact: VenueFact

    var body: some View {
        SolidCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: fact.text).font(.body)
                FlowLayout(spacing: 8) {
                    if fact.needsCheck { InfoBadge(kind: .needsCheck) } else { InfoBadge(kind: .verified) }
                }
                if let route = fact.route {
                    NavigationLink(value: route) {
                        Label("자세히 보기", systemImage: "arrow.right.circle").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                }
            }
        }
        .accessibilityIdentifier("ask.fact.\(fact.id)")
    }
}
