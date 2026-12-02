import Foundation
import Testing
@testable import LiveSubtitle

@Suite("串音去重")
struct EchoSuppressorTests {
    @Test("和对方完全一样的内容判为串音")
    func identicalIsEcho() {
        var suppressor = EchoSuppressor()
        let r1 = suppressor.isEcho("这个 API 的 latency 还是太高了", channel: .other)
        #expect(!r1)
        let r2 = suppressor.isEcho("这个 API 的 latency 还是太高了", channel: .me)
        #expect(r2)
    }

    @Test("双向：自己的话从系统音频回来也会去掉")
    func bidirectional() {
        var suppressor = EchoSuppressor()
        let r3 = suppressor.isEcho("那要不我们先开始吧", channel: .me)
        #expect(!r3)
        let r4 = suppressor.isEcho("哦，那要不我们先开始吧。", channel: .other)
        #expect(r4)
    }

    @Test("同一路的重复不算串音")
    func sameChannelIsKept() {
        var suppressor = EchoSuppressor()
        let r5 = suppressor.isEcho("这个方案还需要再确认", channel: .me)
        #expect(!r5)
        let r6 = suppressor.isEcho("这个方案还需要再确认", channel: .me)
        #expect(!r6)
    }

    @Test("另一路断句不同：本句被前几句拼起来覆盖也算串音")
    func coveredBySeveralLines() {
        var suppressor = EchoSuppressor()
        let start = Date()
        _ = suppressor.isEcho("我们今天先过一下数据", channel: .me, at: start)
        _ = suppressor.isEcho("然后再看 AI 情报的版本", channel: .me, at: start.addingTimeInterval(4))
        let r7 = suppressor.isEcho("我们今天先过一下数据然后再看AI情报的版本", channel: .other, at: start.addingTimeInterval(12))
        #expect(r7)
    }

    @Test("完全不同的内容不是串音")
    func differentIsNotEcho() {
        var suppressor = EchoSuppressor()
        _ = suppressor.isEcho("明天我们再看一下这个方案", channel: .other)
        let r8 = suppressor.isEcho("我先去开个会", channel: .me)
        #expect(!r8)
    }

    @Test("超出时间窗不再比较")
    func expiresAfterWindow() {
        var suppressor = EchoSuppressor()
        let start = Date()
        _ = suppressor.isEcho("这个方案还需要再确认", channel: .other, at: start)
        let r9 = suppressor.isEcho("这个方案还需要再确认", channel: .me, at: start.addingTimeInterval(15))
        #expect(r9)
        let r10 = suppressor.isEcho("这个方案还需要再确认", channel: .me, at: start.addingTimeInterval(40))
        #expect(!r10)
    }

    @Test("太短的文本不做判断，避免误杀")
    func ignoresVeryShortText() {
        var suppressor = EchoSuppressor()
        _ = suppressor.isEcho("好的", channel: .other)
        let r11 = suppressor.isEcho("好的", channel: .me)
        #expect(!r11)
    }
}
