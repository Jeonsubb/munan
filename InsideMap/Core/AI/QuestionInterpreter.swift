import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 질문을 어떻게 이해했는지.
struct Interpretation: Hashable, Sendable {
    enum Method: Hashable, Sendable {
        /// 기기 안에서 실행되는 언어 모델(Apple Foundation Models)
        case onDeviceModel
        /// 질문에 들어 있는 낱말 대조
        case keywords
    }

    var topics: [AskTopic]
    var method: Method
}

/// 낱말 대조로 질문의 주제를 찾는다. 기기 내 모델을 쓸 수 없는 기기에서도 동작하고, 모델을 쓸 수 있을 때도 먼저 적용한다.
/// (시험에서 기기 내 모델이 "수유실"을 화장실로 분류한 사례가 있어, 뜻이 분명한 낱말은 모델에 묻지 않고 바로 정한다.)
enum KeywordInterpreter {
    private static let table: [(AskTopic, [String])] = [
        (.nursingRoom, ["수유", "기저귀", "nursing", "breastfeed", "diaper", "baby care"]),
        (.strollerStorage, ["유아차", "유모차", "stroller", "pram", "buggy"]),
        (.wheelchairRental, ["휠체어 대여", "휠체어대여", "휠체어 빌", "휠체어를 빌", "빌릴", "대여", "rent", "borrow", "loan"]),
        (.elevator, ["엘리베이터", "엘베", "승강기", "리프트", "elevator", "lift"]),
        (.restroom, ["화장실", "restroom", "toilet", "bathroom", "washroom"]),
        (.evacuation, ["대피", "비상", "화재", "불이 나", "불나", "탈출", "evacuat", "emergency", "fire"]),
        (.arrivalTime, ["몇 시", "몇시", "언제 도착", "언제 가", "일찍", "혼잡", "붐비", "what time", "when should", "crowded", "busy"]),
        (.parking, ["주차", "차를 대", "parking", "park my", "do i park", "car park"]),
        (.sightline, ["시야", "보이", "보여", "보일", "가리", "가려", "일어서", "기립", "see the stage", "view", "sightline", "visible", "standing"]),
        (.seats, ["휠체어석", "장애인석", "몇 석", "몇 자리", "좌석 수", "wheelchair seat", "accessible seat", "how many seats"]),
        (.route, ["가는 길", "동선", "어떻게 가", "출입문", "입구", "계단", "경사", "문 폭", "거리", "얼마나 걸", "route", "how do i get", "entrance", "gate", "stairs", "step-free", "ramp", "how far"]),
    ]

    static func topics(for question: String) -> [AskTopic] {
        let text = question.lowercased()
        var found: [AskTopic] = []
        for (topic, words) in table where words.contains(where: { text.contains($0) }) {
            found.append(topic)
        }
        // "휠체어 대여"의 "대여"처럼 넓은 낱말은 휠체어가 함께 나올 때만 인정한다.
        if found.contains(.wheelchairRental), !(text.contains("휠체어") || text.contains("wheelchair")) {
            found.removeAll { $0 == .wheelchairRental }
        }
        // "휠체어석"만 물었는데 시야 낱말이 없으면 좌석 주제만 남긴다.
        return Array(found.prefix(3))
    }
}

/// 질문 이해기. 뜻이 분명한 낱말이 있으면 그대로 쓰고, 없으면 기기 내 모델에 주제 분류를 맡긴다.
/// 모델은 정해진 주제 목록 가운데에서만 고를 수 있고(유도 생성), 답 문장을 만들지 않는다.
@MainActor
final class QuestionInterpreter {
    /// 기기 내 모델을 쓸 수 있는지. 쓸 수 없으면 낱말 대조만 한다.
    var isModelAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    func interpret(_ question: String) async -> Interpretation {
        let byKeywords = KeywordInterpreter.topics(for: question)
        if !byKeywords.isEmpty { return Interpretation(topics: byKeywords, method: .keywords) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), isModelAvailable, let topics = await OnDeviceTopicClassifier.classify(question) {
            return Interpretation(topics: topics, method: .onDeviceModel)
        }
        #endif
        return Interpretation(topics: [], method: .keywords)
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
enum ModelTopic: String, CaseIterable {
    case sightline, route, restroom, elevator, nursingRoom, wheelchairRental, strollerStorage
    case parking, arrivalTime, evacuation, seats, other
}

@available(iOS 26.0, *)
@Generable
struct ModelIntent {
    @Guide(description: "질문이 묻는 주제. 해당하는 것이 없으면 other 하나만 넣는다.", .count(1...2))
    var topics: [ModelTopic]
}

@available(iOS 26.0, *)
enum OnDeviceTopicClassifier {
    static let instructions = """
    공연장 접근성 앱의 질문을 주제로 분류한다. 주제의 뜻:
    sightline: 좌석에서 무대가 보이는지, 시야, 앞사람이 서면 가리는지
    route: 좌석까지 가는 길, 출입문, 동선, 거리, 계단이나 경사 여부
    restroom: 화장실, 장애인 화장실
    elevator: 엘리베이터, 승강기, 리프트
    nursingRoom: 수유실, 기저귀 교환
    wheelchairRental: 휠체어 대여
    strollerStorage: 유아차(유모차) 보관
    parking: 주차장, 주차 위치, 장애인 주차
    arrivalTime: 주차가 혼잡해지기 전에 몇 시까지 도착해야 하는지
    evacuation: 비상 대피, 화재, 대피로
    seats: 휠체어석 위치와 좌석 수
    other: 위에 해당하지 않는 질문(공연 시간, 예매, 환불, 가격 등)
    """

    /// 모델이 고른 주제. 모델이 응답하지 못했거나(안전 필터 포함) 해당 주제가 없다고 하면 nil 또는 빈 배열.
    static func classify(_ question: String) async -> [AskTopic]? {
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: "질문: \(question)", generating: ModelIntent.self)
            return response.content.topics.compactMap { AskTopic(rawValue: $0.rawValue) }
        } catch {
            return nil
        }
    }
}
#endif
