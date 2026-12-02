# LingoLens for macOS

完全本地运行的 macOS 翻译与会议助手：划词翻译、实时语音翻译、会议纪要。所有推理都在本机完成，不接入任何外部模型供应商。

设计文档见 [docs/specs/2026-11-05-lingolens-mac-design.md](docs/specs/2026-11-05-lingolens-mac-design.md)，
实现说明：[v1 桌面基础](docs/specs/2026-11-05-v1-implementation-notes.md)、
[v2/v3 音频与会议](docs/specs/2026-11-05-v2-v3-implementation-notes.md)。

## 功能

| 场景 | 说明 |
|---|---|
| **划词翻译** | 任意应用选中文字后按 `⌥D`（可在设置里录制修改）弹出浮窗，自动读取选中内容并流式翻译。原文可直接编辑，**直接按 `↩` 翻译**（`⇧↩` 换行），`Esc` 关闭，`⇧⌘C` 复制；浮窗可固定、随时切换目标语言。 |
| **实时双语字幕** | 菜单栏开启音频会话，系统音频与麦克风两路分别转写，按句流式翻译。字幕浮窗支持点击穿透、字号与透明度调节，适合网课、线上会议、外语视频。 |
| **会议纪要** | 转写实时落盘，结束后在会议页搜索、逐条校正、改标题；按模板流式生成纪要，可继续编辑、复制、保存。 |
| **本地模型** | 扫描 / 导入 / 下载 MLX 模型；常驻进程、空闲卸载、KV cache 量化、内存预检、崩溃重启。所有推理都在本机完成，不接外部模型供应商。 |
| **自动更新** | Sparkle 2 + GitHub Releases，下载前多源测速，失败自动换源重试。 |

## 界面

划词翻译浮窗：真实译文流式输出，底部显示模型、首字延迟与吞吐；原文可两行预览，点开即可编辑。

| 划词翻译 | 原文编辑（直接按 `↩` 翻译） |
|---|---|
| ![划词翻译浮窗](docs/images/translation-panel.png) | ![原文编辑，回车即译](docs/images/translation-input.png) |

实时双语字幕：对方 / 我两路转写逐句翻译，浮窗可点击穿透、调字号与透明度。

![实时双语字幕](docs/images/subtitle.png)

会议纪要：转写按时间落盘，右侧选模板在本机生成结构化纪要。

![会议纪要](docs/images/meetings.png)

模型与设置：常驻模型、运行状态与内存占用一屏可见；划词快捷键、目标语言、更新源都在设置里。

| 模型 | 设置 |
|---|---|
| ![模型页](docs/images/models.png) | ![设置页](docs/images/settings.png) |

> 截图为 v0.1.5 在 Apple Silicon / macOS 26 上的实际界面，模型为 Qwen3.5-4B-MLX-4bit。

## 当前进度

| 子项目 | 内容 | 状态 |
|---|---|---|
| v1 桌面基础 | App 外壳、ModelRuntime、ModelLibrary、LLMClient、Settings、SelectionTranslate | 已实现，Xcode 27.2 构建/测试通过 |
| v2 实时音频翻译 | AudioCapture、Transcriber、LiveSubtitle | 已实现（音频权限/设备需真机验证） |
| v3 会议纪要 | Meetings（转写落盘、列表、纪要生成） | 已实现（长会议分段、模板、导出） |

## 环境要求

- Apple Silicon，macOS 26 或更高
- 构建 App：Xcode 26 + [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）
- 仅构建模块与运行单元测试：Command Line Tools 即可（`swift build` / `swift test`）

> `Package.swift` 只包含功能模块与测试；App 目标（SwiftUI）统一由 `project.yml`
> 用 Xcode 构建，以避免两套构建系统重复编译同一批源码。

## 构建

### 模块与测试

```bash
swift build
swift test
```

### App

```bash
# 1. 准备内置 uv（二选一）
#    下载 arm64 的 uv 放到 Resources/uv/uv（构建时会整体复制进 App），或
#    brew install uv —— 开发期会从 PATH / 常见路径回退查找
cp "$(which uv)" Resources/uv/uv

# 2. 生成工程并构建
xcodegen generate
xcodebuild -project LingoLens.xcodeproj -scheme LingoLens -configuration Debug build

# 或直接打开工程
open LingoLens.xcodeproj
```

若 Xcode 尚未安装到 `/Applications`（例如还在 `~/Downloads/Xcode.app`），
先按系统提示移到“应用程序”，或临时指定：

```bash
export DEVELOPER_DIR="$HOME/Downloads/Xcode.app/Contents/Developer"
```

安装好 Xcode 后建议执行一次：

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

App 为菜单栏常驻应用（`LSUIElement`），启动后不显示 Dock 图标，图标在屏幕右上角菜单栏
（`character.bubble`）。首次启动会自动打开主窗口；之后可点击菜单栏图标 → “打开主窗口”。

> 运行 `open` 时请确认当前目录是仓库根目录，或直接使用绝对路径：
> `open "$(pwd)/.xcodebuild/Build/Products/Debug/LingoLens.app"`。

## 首次使用

1. 启动后自动创建 Python 3.12 环境并安装固定版本的 mlx-vlm（进度显示在“模型”页）。
   首次需要下载约 220MB 依赖：默认优先国内镜像，单个源失败会自动回退官方 PyPI，
   界面显示当前包、已下载体积与已用时间。安装失败不会留下半成品状态，下次启动会
   自动重试（复用已下载的包）；也可以在「设置 → 权限与运行时」里换下载源或填代理。
   引导走到「选择模型」这一步时，若本机没有可用模型，点一下「下载 Qwen3.5-4B」
   即可（约 3 GB，默认走魔搭，实测 3.6–5.7 MB/s），不用输入仓库名；
   下载**在后台继续**，可以先往下走完引导，完成后自动设为常驻模型并弹出提示。
2. 在“模型”页导入本地模型文件夹，或输入 Hugging Face 仓库 ID 下载。
3. 选择一个模型作为常驻模型，应用启动时会自动加载。
4. 在“设置 → 权限”中授予辅助功能权限（读取选中文本）。
5. 在任意应用选中文字，按 `⌥D`（可在设置中修改）弹出翻译浮窗；浮窗里可以直接改原文，
   按 `↩` 翻译（`⇧↩` 换行），不用组合键，`Esc` 关闭。
6. 在菜单栏选择“开始音频会话”，字幕浮窗会显示“对方/我”两路实时字幕；
   在“设置 → 音频会话”里选择来源、每路语言，并决定是否记录会议。
7. 菜单栏“记录会议”开启时，结束后到主窗口“会议”页查看转写、生成纪要。

### 中英混说或环境声误识别怎么办

系统语音识别（SpeechAnalyzer）是「一句话一种语言」，中英混说时英文缩写常被按读音写成
汉字——实测 ES 会变成「淹死」，API latency 会变成 ATI LantonC。

在「设置 → 音频与字幕」里把识别引擎切到 **本地模型（更准）**，选择 **Qwen3-ASR**，
确认「我的语言」和「对方语言」为 **自动识别**（两路默认值），然后重新开始会话。
默认的 Qwen3-ASR 0.6B 8bit 从魔搭下载，约 1 GB。下表是同一段混说音频在系统识别和旧版 Whisper 上的结果。

| 词 | 系统识别 | Whisper |
|---|---|---|
| API latency | ATI LantonC | API latency |
| deadline | dataline | deadline |
| feature | feture | feature |
| release | realase | release |
| beta | fito | beta |

Qwen3-ASR 0.6B 在 WenetSpeech 会议测试集上的字错率约为 6.9%，Whisper-large-v3 为 19.1%。
真实录音对比中，「生成式」「栩栩如生」「ChatGPT」等词都更准，解码速度快约 3 倍。
已下载旧 Whisper 模型（约 464 MB）的用户会继续
用它作回退，无需重新下载。也可以在「设置 → 音频与字幕 → 本地模型」下载并选用
Qwen3-ASR 1.7B 8bit（约 2.5 GB）。模型选择为「自动」时，按 0.6B、1.7B、Whisper
的顺序选用已下载的模型。
代价：本地模型按句出字幕，没有实时草稿。

**领域词表**在「设置 → 音频会话 → 领域词表 → 管理…」里维护，分两部分：

- **系统词表**：`Resources/stt/system_vocabulary.json`，随应用版本一起更新；可整体关闭或单独停用某个词。
- **个人词表**：自己添加的人名、项目代号等，优先级高于系统词。两者合并去重后最多 80 个词送给模型。

只放会议里真实出现、容易认错的业务词、缩写和人名，30 个以内为宜。用 6 场真实会议抽样（40 段、1410 字）实测 Qwen3-ASR 0.6B 字错率：

| 词表 | 字错率 |
|---|---|
| 不填 | 5.2% |
| 30 多个通用英文词（latency、bug、review…） | 6.4% |
| 29 个会议领域词 | 3.3% |

通用英文词模型本来就认得，放进去反而会诱导误识别（如 UAT 被写成「UI七」）。
同一测试里 Qwen3-ASR 1.7B 为 3.2%，Fun-ASR-Nano 5.7%，FireRedASR2 8.7%，Whisper turbo 28%。

同处一室开会时，自己的声音会经会议软件从系统音频回来；两路的同一句话只保留先定稿的那条。
「领域词表」里填 ES, API, PRD, deadline 这类缩写还能进一步提高命中率。

本地引擎使用 [Silero VAD](Resources/stt/silero-vad/README.md) 检测人声，减少键盘声、风扇声和静音触发的错误字幕。
检测在本机进行，权重随应用附带。如果背景里有人说话或音乐里有歌词，仍可能被转写；开会时用耳机可减少外放声音串进麦克风。

### 更新下载失败怎么办

- 更新包默认从 GitHub Releases 下载，国内可能超时或被重置。
- 「自动」模式下**镜像优先、官方兜底**（GitHub 直连常见「小请求能通、整包下载超时」，
  按速度择优反而会选中下不完的那个），下载失败会依次换到下一个源，直到成功或候选耗尽。
- 可以在「设置 → 通用 → 更新」里改成「仅官方」或填自建 CDN/镜像前缀
  （`https://gh-proxy.com/{url}` 是镜像式，`https://cdn.example.com/updates/` 是 CDN 式）。
- 完整性由 appcast 里的 EdDSA 签名校验，经过第三方镜像也不会被掉包。

### 首次安装卡住怎么办

- 默认走阿里云镜像，不需要代理；如果镜像也不通，会**自动**改用官方 PyPI 再试一次。
- 进度条上的「已用 3:20」「已下载 76 MB / 232 MB」是真实下载量；45 秒没有新输出会提示网络较慢。
- 可以在「设置 → 权限与运行时 → 依赖下载」换成清华/腾讯镜像、填自定义索引或 HTTP 代理。
- 依赖缓存在 `~/Library/Application Support/LingoLens/cache/uv`，取消或失败后重试不会从头下载。

模型扫描目录默认为 `~/mlx-models`、`~/.cache/huggingface/hub`、`~/.lmstudio/models`，
可在“设置 → 扫描目录”中增删。

## 目录结构

```
lingolens-mac/
├── Package.swift              # SwiftPM：功能模块 + 测试
├── project.yml                # XcodeGen：App 工程
├── App/                       # App 入口、菜单栏、主窗口、设置页
├── Modules/
│   ├── ModelRuntime/          # Python 环境、进程池、内存预检、PID 清理
│   ├── ModelLibrary/          # 扫描/导入/下载、模型信息解析
│   ├── LLMClient/             # SSE 流式客户端、场景生成参数
│   ├── Settings/              # settings.json、场景/服务/通用设置
│   └── SelectionTranslate/    # 全局快捷键、取词、翻译浮窗
├── Resources/uv/              # 内置 uv（构建时复制进 App）
├── Tests/                     # Swift Testing 单元测试
└── docs/specs/                # 设计文档与实现说明
```

## 本地数据

- 设置：`~/Library/Application Support/LingoLens/settings.json`
- 模型列表：`~/Library/Application Support/LingoLens/library.json`
- Python 环境：`~/Library/Application Support/LingoLens/runtime/`
- 下载的模型：`~/Library/Application Support/LingoLens/models/`
- 日志：`~/Library/Logs/LingoLens/<模型名>.log`
- 会议（v3）：`~/Library/Application Support/LingoLens/meetings/<日期-时间>/`
  - `meta.json` / `transcript.jsonl` / `minutes.md`
  - `audio-other.m4a` / `audio-me.m4a`（开启「同时保存音频」时；16 kHz 单声道，约 16 MB/小时）

## 测试

```bash
swift test
```

覆盖：模型目录识别与信息解析、safetensors 参数统计、扫描与列表持久化、SSE 增量解析、
场景参数合并与默认值、ServerPool 状态机（启动/复用/空闲卸载/租约/崩溃重启/内存拦截/超时/退出）、
Python 环境安装与版本变更重装、快捷键描述、翻译方向判定与提示词。

应用安装本地运行时后，可运行转写边车测试，覆盖语言传参、人声检测及短句断句：

```bash
"$HOME/Library/Application Support/LingoLens/runtime/venv/bin/python3" -B -m unittest discover -s Tests/SidecarTests
```

有真实模型时，可额外运行端到端集成测试（默认跳过）：直接调用 server、走完整的
`TranslationService` 链路，以及用真实模型生成会议纪要：

```bash
LINGOLENS_INTEGRATION_MODEL=~/mlx-models/Qwen3.5-4B-MLX-4bit swift test --filter Integration
```

语音转写可用本地生成的音频文件验证（默认跳过）：

```bash
say -v Tingting -o /tmp/zh.aiff "今天天气很好，我们下午三点开会。"
LINGOLENS_SPEECH_TEST_FILE=/tmp/zh.aiff LINGOLENS_SPEECH_LOCALE=zh-Hans \
  swift test --filter SpeechTranscriptionIntegrationTests
```

## 许可证

本项目采用 **[PolyForm Noncommercial License 1.0.0](LICENSE)**（非商业许可），许可证全文见 [LICENSE](LICENSE)。

**可以做的事**

- 个人使用：学习、研究、试用、业余项目
- 改动源码、二次开发（非商业用途）
- 分发副本（需随附本许可证，并保留 `Required Notice` 版权声明）
- 教育机构、公益组织、公共科研机构、政府机构使用

**不可以做的事**

- 任何商业用途：包括但不限于公司内部生产使用、对外提供付费服务、
  打包进商业产品、以引流/获客为目的的分发
- 需要商业授权请联系作者

**第三方组件分别适用其各自的许可证**，不受本项目许可影响：

| 组件 | 许可证 |
|---|---|
| [Sparkle](https://github.com/sparkle-project/Sparkle)（自动更新框架） | MIT |
| [uv](https://github.com/astral-sh/uv)（内置 Python 包管理器） | Apache-2.0 / MIT |
| [mlx-vlm](https://github.com/Blaizzy/mlx-vlm)、mlx-audio（运行时安装） | MIT |
| Whisper 模型权重（用户自行下载） | MIT（OpenAI） |
| Qwen3-ASR 语音模型权重（用户自行下载） | Apache-2.0 |
| Silero VAD 权重（随应用打包） | [MIT（Silero Team）](Resources/stt/silero-vad/LICENSE) |
| Qwen 模型权重（用户自行下载） | 见模型仓库自带许可 |

语音转写和大语言模型的权重由用户按各自许可自行下载。

## 已知限制

- 仅本地签名运行，未做 Apple 公证（首次打开需要手动放行）；自动更新走 Sparkle + GitHub Releases。
- 实时音频/会议纪要已实现，但系统音频采集需要 TCC 授权，双路字幕与回声效果需真机手动验收。
- 音频设备选择尚未实现；会议音频已支持保存为 16 kHz 单声道 m4a（设置里可关）。
- 固定版本的 mlx-vlm 服务参数（`--kv-bits`、`--max-kv-size`）以实际安装版本为准，
  如版本不支持可在服务参数中改用额外参数覆盖。
