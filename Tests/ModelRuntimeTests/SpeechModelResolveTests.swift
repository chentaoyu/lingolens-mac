import Foundation
import Testing
@testable import ModelRuntime

@Suite("语音模型解析")
struct SpeechModelResolveTests {
    @Test("显式选择优先于目录顺序", arguments: [SpeechModel.qwen3ASR17B, SpeechModel.whisperTurboQ4])
    func explicitPreferred(preferred: SpeechModel) {
        let model = SpeechModel.resolve(
            preferredID: preferred.id,
            installedIDs: Set(SpeechModel.all.map(\.id))
        )
        #expect(model == preferred)
    }

    @Test("自动模式优先 0.6B，其次选用 1.7B")
    func autoPrefersLightweightModel() {
        let model = SpeechModel.resolve(
            preferredID: nil,
            installedIDs: Set(SpeechModel.all.map(\.id))
        )
        #expect(model == .qwen3ASR)
        #expect(SpeechModel.resolve(
            preferredID: nil, installedIDs: [SpeechModel.qwen3ASR17B.id, SpeechModel.whisperTurboQ4.id]
        ) == .qwen3ASR17B)
    }

    @Test("所选模型未安装时回退已安装的")
    func fallbackWhenMissing() {
        let model = SpeechModel.resolve(
            preferredID: SpeechModel.qwen3ASR.id,
            installedIDs: [SpeechModel.whisperTurboQ4.id]
        )
        #expect(model == .whisperTurboQ4)
    }

    @Test("未安装任何模型时返回 nil")
    func noneInstalled() {
        #expect(SpeechModel.resolve(preferredID: nil, installedIDs: []) == nil)
        #expect(SpeechModel.resolve(preferredID: "不存在的模型", installedIDs: [SpeechModel.qwen3ASR.id]) == .qwen3ASR)
    }

    @Test("体积展示")
    func sizeText() {
        #expect(SpeechModel.qwen3ASR.sizeText == "1.0 GB")
        #expect(SpeechModel.qwen3ASR17B.sizeText == "2.5 GB")
        #expect(SpeechModel.whisperTurboQ4.sizeText == "468 MB")
    }
}
