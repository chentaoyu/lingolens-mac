import Foundation
import LLMClient
import ModelRuntime

public struct SceneSettings: Codable, Sendable, Equatable {
    public var useResidentModel: Bool
    public var modelID: String?
    public var parameters: GenerationParameters

    public init(useResidentModel: Bool = true, modelID: String? = nil, parameters: GenerationParameters) {
        self.useResidentModel = useResidentModel
        self.modelID = modelID
        self.parameters = parameters
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        useResidentModel = try container.decodeIfPresent(Bool.self, forKey: .useResidentModel) ?? true
        modelID = try container.decodeIfPresent(String.self, forKey: .modelID)
        parameters = try container.decodeIfPresent(GenerationParameters.self, forKey: .parameters)
            ?? .selectionTranslation
    }
}

/// 按模型保存的服务参数。
public struct ServiceSettings: Codable, Sendable, Equatable {
    public var kvCacheBits: Int?
    public var maxKVCacheLength: Int?
    public var idleUnloadMinutes: Int

    public init(kvCacheBits: Int? = nil, maxKVCacheLength: Int? = nil, idleUnloadMinutes: Int = 10) {
        self.kvCacheBits = kvCacheBits
        self.maxKVCacheLength = maxKVCacheLength
        self.idleUnloadMinutes = idleUnloadMinutes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kvCacheBits = try container.decodeIfPresent(Int.self, forKey: .kvCacheBits)
        maxKVCacheLength = try container.decodeIfPresent(Int.self, forKey: .maxKVCacheLength)
        idleUnloadMinutes = try container.decodeIfPresent(Int.self, forKey: .idleUnloadMinutes) ?? 10
    }
}

public struct GeneralSettings: Codable, Sendable, Equatable {
    public var targetLanguage: String
    public var hotkey: HotkeySpec
    public var launchAtLogin: Bool

    public init(targetLanguage: String = "zh-Hans", hotkey: HotkeySpec = .defaultSelection, launchAtLogin: Bool = false) {
        self.targetLanguage = targetLanguage
        self.hotkey = hotkey
        self.launchAtLogin = launchAtLogin
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        targetLanguage = try container.decodeIfPresent(String.self, forKey: .targetLanguage) ?? "zh-Hans"
        hotkey = try container.decodeIfPresent(HotkeySpec.self, forKey: .hotkey) ?? .defaultSelection
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
    }
}

/// 单路字幕的开关；目标语言是全局的，见 `SubtitleSettings.targetLanguage`。
public struct SubtitleChannelSettings: Codable, Sendable, Equatable {
    public var translate: Bool

    public init(translate: Bool) {
        self.translate = translate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // 旧版本每路各存一个 targetLanguage，现在统一到 SubtitleSettings，解码时忽略即可。
        translate = try container.decodeIfPresent(Bool.self, forKey: .translate) ?? false
    }
}

/// 字幕浮窗的语言与显示设置。
public struct SubtitleSettings: Codable, Sendable, Equatable {
    public var other: SubtitleChannelSettings
    public var me: SubtitleChannelSettings
    /// 统一目标语言：识别出的语言与它相同时只显示原文，不做翻译。
    public var targetLanguage: String
    public var fontSize: Double
    public var opacity: Double

    public init(
        other: SubtitleChannelSettings = .init(translate: true),
        me: SubtitleChannelSettings = .init(translate: false),
        targetLanguage: String = "zh-Hans",
        fontSize: Double = 20,
        opacity: Double = 0.82
    ) {
        self.other = other
        self.me = me
        self.targetLanguage = targetLanguage
        self.fontSize = fontSize
        self.opacity = opacity
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        other = try container.decodeIfPresent(SubtitleChannelSettings.self, forKey: .other)
            ?? .init(translate: true)
        me = try container.decodeIfPresent(SubtitleChannelSettings.self, forKey: .me)
            ?? .init(translate: false)
        targetLanguage = try container.decodeIfPresent(String.self, forKey: .targetLanguage) ?? "zh-Hans"
        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? 20
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 0.82
    }
}

/// 麦克风采集策略。
public enum MicrophoneMode: String, Codable, Sendable, CaseIterable {
    /// 不采集麦克风。
    case off
    /// 只在别的应用（Teams、飞书等）正在占用麦克风时才采集。
    ///
    /// 注意：这里说的是「占用」，不是「静音」。会议软件里静音后它仍然持有输入流，
    /// 所以这个模式在静音时依然会采集，只是不会在完全没开会时才占用设备。
    case follow
    /// 一直采集。
    case always

    public var displayName: String {
        switch self {
        case .off: return "关闭（推荐）"
        case .follow: return "会议软件占用时开启"
        case .always: return "始终开启"
        }
    }
}

public struct AudioSessionSettings: Codable, Sendable, Equatable {
    public var captureSystemAudio: Bool
    public var captureMicrophone: Bool
    public var recordMeetings: Bool
    /// 记录会议时同时保存两路音频（16 kHz 单声道 m4a），便于事后复盘与重新转写。
    public var recordAudio: Bool
    /// 麦克风采集策略。默认关闭：不主动占用麦克风，需要时由用户在面板里切换。
    public var microphoneMode: MicrophoneMode
    public var otherLanguage: String
    public var meLanguage: String

    public init(
        captureSystemAudio: Bool = true,
        captureMicrophone: Bool = true,
        recordMeetings: Bool = false,
        recordAudio: Bool = true,
        microphoneMode: MicrophoneMode = .off,
        otherLanguage: String = AudioLanguageSettings.automatic,
        meLanguage: String = AudioLanguageSettings.automatic
    ) {
        self.captureSystemAudio = captureSystemAudio
        self.captureMicrophone = captureMicrophone
        self.recordMeetings = recordMeetings
        self.recordAudio = recordAudio
        self.microphoneMode = microphoneMode
        self.otherLanguage = otherLanguage
        self.meLanguage = meLanguage
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        captureSystemAudio = try container.decodeIfPresent(Bool.self, forKey: .captureSystemAudio) ?? true
        captureMicrophone = try container.decodeIfPresent(Bool.self, forKey: .captureMicrophone) ?? true
        recordMeetings = try container.decodeIfPresent(Bool.self, forKey: .recordMeetings) ?? false
        recordAudio = try container.decodeIfPresent(Bool.self, forKey: .recordAudio) ?? true
        // 老设置没有这个字段：以前是「开就一直到开」，迁移成 always 保持原行为；
        // 全新安装则用默认的 follow。
        if let mode = try? container.decodeIfPresent(MicrophoneMode.self, forKey: .microphoneMode) {
            microphoneMode = mode
        } else {
            microphoneMode = captureMicrophone ? .always : .off
        }
        otherLanguage = try container.decodeIfPresent(String.self, forKey: .otherLanguage) ?? AudioLanguageSettings.automatic
        meLanguage = try container.decodeIfPresent(String.self, forKey: .meLanguage) ?? AudioLanguageSettings.automatic
    }
}

/// 首次安装 Python 运行时使用的下载源与代理。安装成功后这些设置仅影响重装。
public struct RuntimeInstallSettings: Codable, Sendable, Equatable {
    public var packageSource: PackageIndexSource
    public var customIndexURL: String
    public var proxyURL: String

    public init(
        packageSource: PackageIndexSource = .automatic,
        customIndexURL: String = "",
        proxyURL: String = ""
    ) {
        self.packageSource = packageSource
        self.customIndexURL = customIndexURL
        self.proxyURL = proxyURL
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        packageSource = (try? container.decodeIfPresent(PackageIndexSource.self, forKey: .packageSource)) ?? .automatic
        customIndexURL = (try? container.decodeIfPresent(String.self, forKey: .customIndexURL)) ?? ""
        proxyURL = (try? container.decodeIfPresent(String.self, forKey: .proxyURL)) ?? ""
    }

    /// 转成 ModelRuntime 使用的安装配置。
    public var installConfiguration: InstallConfiguration {
        InstallConfiguration(source: packageSource, customIndexURL: customIndexURL, proxyURL: proxyURL)
    }
}

/// 语音识别引擎与领域词表。
public struct SpeechSettings: Codable, Sendable, Equatable {
    public var engine: SpeechEngine
    /// 指定使用的本地模型 ID；nil 表示自动（优先新模型，未装则回退旧模型）。
    public var modelID: String?
    /// 个人词表：英文缩写、专有名词、人名，逗号分隔。
    public var hotwords: String
    /// 是否启用随应用发布的系统词表。
    public var useSystemVocabulary: Bool
    /// 用户在系统词表里停用的词（按小写比较）。
    public var disabledSystemTerms: [String]

    public init(
        engine: SpeechEngine = .apple,
        modelID: String? = nil,
        hotwords: String = "",
        useSystemVocabulary: Bool = true,
        disabledSystemTerms: [String] = []
    ) {
        self.engine = engine
        self.modelID = modelID
        self.hotwords = hotwords
        self.useSystemVocabulary = useSystemVocabulary
        self.disabledSystemTerms = disabledSystemTerms
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        engine = (try? container.decodeIfPresent(SpeechEngine.self, forKey: .engine)) ?? .apple
        modelID = try? container.decodeIfPresent(String.self, forKey: .modelID)
        hotwords = (try? container.decodeIfPresent(String.self, forKey: .hotwords)) ?? ""
        useSystemVocabulary = (try? container.decodeIfPresent(Bool.self, forKey: .useSystemVocabulary)) ?? true
        disabledSystemTerms = (try? container.decodeIfPresent([String].self, forKey: .disabledSystemTerms)) ?? []
    }

    /// 个人词表拆成数组：去空、去重、限长。
    public var hotwordList: [String] {
        Self.normalized(hotwords.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == "，" }).map(String.init))
    }

    /// 系统词表里当前启用的词。
    public func enabledSystemTerms(_ system: [String]) -> [String] {
        guard useSystemVocabulary else { return [] }
        let disabled = Set(disabledSystemTerms.map { $0.lowercased() })
        return system.filter { !disabled.contains($0.lowercased()) }
    }

    /// 送给识别模型的最终词表：个人词在前，再补启用的系统词。
    public func vocabulary(system: [String]) -> [String] {
        Self.normalized(hotwordList + enabledSystemTerms(system))
    }

    static func normalized(_ terms: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in terms {
            let term = raw.trimmingCharacters(in: .whitespaces)
            guard !term.isEmpty, term.count <= 40, seen.insert(term.lowercased()).inserted else { continue }
            result.append(term)
            if result.count >= 80 { break }
        }
        return result
    }
}

/// 随应用版本发布的系统词表（App 包内 `stt/system_vocabulary.json`）。
public struct SystemVocabulary: Codable, Sendable, Equatable {
    public var version: String
    public var terms: [String]

    public init(version: String = "", terms: [String] = []) {
        self.version = version
        self.terms = terms
    }

    public static func load(from url: URL?) -> SystemVocabulary {
        guard let url, let data = try? Data(contentsOf: url),
              let vocabulary = try? JSONDecoder().decode(SystemVocabulary.self, from: data)
        else { return SystemVocabulary() }
        return vocabulary
    }

    public static let bundled = load(
        from: Bundle.main.resourceURL?.appendingPathComponent("stt/system_vocabulary.json")
    )
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var residentModelID: String?
    public var scenes: [String: SceneSettings]
    public var services: [String: ServiceSettings]
    public var general: GeneralSettings
    public var modelContextOverrides: [String: Int]
    public var scanRoots: [String]
    public var subtitle: SubtitleSettings
    public var audioSession: AudioSessionSettings
    public var runtime: RuntimeInstallSettings
    public var update: UpdateDownloadSettings
    public var speech: SpeechSettings

    public init(
        residentModelID: String? = nil,
        scenes: [String: SceneSettings] = [:],
        services: [String: ServiceSettings] = [:],
        general: GeneralSettings = GeneralSettings(),
        modelContextOverrides: [String: Int] = [:],
        scanRoots: [String] = AppSettings.defaultScanRoots(),
        subtitle: SubtitleSettings = SubtitleSettings(),
        audioSession: AudioSessionSettings = AudioSessionSettings(),
        runtime: RuntimeInstallSettings = RuntimeInstallSettings(),
        update: UpdateDownloadSettings = UpdateDownloadSettings(),
        speech: SpeechSettings = SpeechSettings()
    ) {
        self.residentModelID = residentModelID
        self.scenes = scenes
        self.services = services
        self.general = general
        self.modelContextOverrides = modelContextOverrides
        self.scanRoots = scanRoots
        self.subtitle = subtitle
        self.audioSession = audioSession
        self.runtime = runtime
        self.update = update
        self.speech = speech
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        residentModelID = try container.decodeIfPresent(String.self, forKey: .residentModelID)
        scenes = try container.decodeIfPresent([String: SceneSettings].self, forKey: .scenes) ?? [:]
        services = try container.decodeIfPresent([String: ServiceSettings].self, forKey: .services) ?? [:]
        general = try container.decodeIfPresent(GeneralSettings.self, forKey: .general) ?? GeneralSettings()
        modelContextOverrides = try container.decodeIfPresent([String: Int].self, forKey: .modelContextOverrides) ?? [:]
        scanRoots = try container.decodeIfPresent([String].self, forKey: .scanRoots) ?? AppSettings.defaultScanRoots()
        subtitle = try container.decodeIfPresent(SubtitleSettings.self, forKey: .subtitle) ?? SubtitleSettings()
        audioSession = try container.decodeIfPresent(AudioSessionSettings.self, forKey: .audioSession) ?? AudioSessionSettings()
        runtime = (try? container.decodeIfPresent(RuntimeInstallSettings.self, forKey: .runtime))
            ?? RuntimeInstallSettings()
        update = (try? container.decodeIfPresent(UpdateDownloadSettings.self, forKey: .update))
            ?? UpdateDownloadSettings()
        speech = (try? container.decodeIfPresent(SpeechSettings.self, forKey: .speech))
            ?? SpeechSettings()
    }

    public static func defaultScanRoots() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            home + "/mlx-models",
            home + "/.cache/huggingface/hub",
            home + "/.lmstudio/models"
        ]
    }

    public func scene(_ id: SceneID) -> SceneSettings {
        scenes[id.rawValue] ?? SceneSettings(parameters: id.defaultParameters)
    }

    public mutating func setScene(_ scene: SceneSettings, for id: SceneID) {
        scenes[id.rawValue] = scene
    }

    public func service(for modelID: String) -> ServiceSettings {
        services[modelID] ?? ServiceSettings()
    }

    public mutating func setService(_ service: ServiceSettings, for modelID: String) {
        services[modelID] = service
    }

    /// 场景实际使用的模型 id；返回 nil 表示应使用常驻模型。
    public func specificModelID(for sceneID: SceneID) -> String? {
        let sceneSettings = scene(sceneID)
        return sceneSettings.useResidentModel ? nil : sceneSettings.modelID
    }

    /// 模型上下文长度覆盖值。
    public func contextLengthOverride(for modelID: String) -> Int? {
        modelContextOverrides[modelID]
    }
}
