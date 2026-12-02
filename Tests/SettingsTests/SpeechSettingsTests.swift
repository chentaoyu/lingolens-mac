import Foundation
import Testing
@testable import ModelRuntime
@testable import Settings

@Suite("语音引擎设置")
struct SpeechSettingsTests {
    @Test("默认走系统识别")
    func defaults() {
        let settings = SpeechSettings()
        #expect(settings.engine == .apple)
        #expect(settings.hotwords.isEmpty)
    }

    @Test("词表拆分支持中英文逗号与换行")
    func splitsHotwords() {
        let settings = SpeechSettings(engine: .whisper, hotwords: "ES, API，PRD\ndeadline ,, ")
        #expect(settings.hotwordList == ["ES", "API", "PRD", "deadline"])
    }

    @Test("词表去重且忽略大小写")
    func dedupesHotwords() {
        let settings = SpeechSettings(engine: .whisper, hotwords: "ES, es, Es")
        #expect(settings.hotwordList == ["ES"])
    }

    @Test("词表上限 80 条")
    func capsHotwords() {
        let many = (0..<200).map { "term\($0)" }.joined(separator: ",")
        let settings = SpeechSettings(engine: .whisper, hotwords: many)
        #expect(settings.hotwordList.count == 80)
    }

    @Test("缺失字段时解码回落默认值")
    func decodesLegacy() throws {
        let settings = try JSONDecoder().decode(SpeechSettings.self, from: Data("{}".utf8))
        #expect(settings.engine == .apple)
        #expect(settings.modelID == nil)
    }

    @Test("模型选择默认为自动")
    func modelDefaultsToAuto() {
        #expect(SpeechSettings().modelID == nil)
    }

    @Test("模型选择编解码往返")
    func modelIDCodable() throws {
        let settings = SpeechSettings(engine: .whisper, modelID: "qwen3-asr-0.6b-8bit")
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(SpeechSettings.self, from: data)
        #expect(decoded.modelID == "qwen3-asr-0.6b-8bit")
        #expect(decoded == settings)
    }

    @Test("最终词表：个人词在前，系统词去重并跳过停用项")
    func mergesSystemVocabulary() {
        let settings = SpeechSettings(engine: .whisper, hotwords: "楠姐, prd", disabledSystemTerms: ["UAT"])
        #expect(settings.vocabulary(system: ["PRD", "UAT", "提测"]) == ["楠姐", "prd", "提测"])
    }

    @Test("关闭系统词表后只用个人词")
    func disablesSystemVocabulary() {
        let settings = SpeechSettings(engine: .whisper, hotwords: "楠姐", useSystemVocabulary: false)
        #expect(settings.vocabulary(system: ["PRD"]) == ["楠姐"])
    }

    @Test("旧设置默认启用系统词表")
    func legacyEnablesSystemVocabulary() throws {
        let settings = try JSONDecoder().decode(SpeechSettings.self, from: Data(#"{"hotwords":"ES"}"#.utf8))
        #expect(settings.useSystemVocabulary)
        #expect(settings.disabledSystemTerms.isEmpty)
    }

    @Test("随包系统词表可解析")
    func loadsBundledVocabulary() {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/stt/system_vocabulary.json")
        let vocabulary = SystemVocabulary.load(from: url)
        #expect(!vocabulary.version.isEmpty)
        #expect(vocabulary.terms.contains("提测"))
    }
}
