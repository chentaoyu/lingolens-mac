import AppKit
import Settings
import SwiftUI

/// 领域词表窗口：系统词表随版本更新，个人词表由用户维护。
@MainActor
final class VocabularyWindowController {
    static let shared = VocabularyWindowController()

    private var window: NSWindow?

    private init() {}

    func show() {
        if window == nil {
            let hosting = NSHostingController(
                rootView: VocabularyView().environmentObject(AppEnvironment.shared)
            )
            let window = NSWindow(contentViewController: hosting)
            window.title = "领域词表"
            window.styleMask = [.titled, .closable, .resizable]
            window.setContentSize(NSSize(width: 560, height: 560))
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct VocabularyView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @State private var draft = ""

    private let system = SystemVocabulary.bundled

    private var speech: SpeechSettings { environment.settings.speech }

    var body: some View {
        Form {
            Section {
                Toggle("启用系统词表", isOn: Binding(
                    get: { speech.useSystemVocabulary },
                    set: { value in environment.updateSpeech { $0.useSystemVocabulary = value } }
                ))
                FlowLayout {
                    ForEach(system.terms, id: \.self) { term in
                        let enabled = !speech.disabledSystemTerms.contains { $0.caseInsensitiveCompare(term) == .orderedSame }
                        Button { toggleSystem(term) } label: {
                            TermChip(term: term, enabled: enabled && speech.useSystemVocabulary)
                        }
                        .buttonStyle(.plain)
                        .disabled(!speech.useSystemVocabulary)
                        .help(enabled ? "点击停用" : "点击启用")
                    }
                }
            } header: {
                Text("系统词表 · \(system.version.isEmpty ? "未找到" : "v\(system.version)")")
            } footer: {
                Text("随应用版本更新。点击某个词可单独停用。")
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    TextField("添加词，可用逗号分隔多个", text: $draft)
                        .onSubmit(addDraft)
                    Button("添加", action: addDraft)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if speech.hotwordList.isEmpty {
                    Text("还没有个人词。适合放同事人名、项目代号、内部系统名。")
                        .foregroundStyle(.secondary)
                } else {
                    FlowLayout {
                        ForEach(speech.hotwordList, id: \.self) { term in
                            Button { removePersonal(term) } label: {
                                TermChip(term: term, enabled: true, removable: true)
                            }
                            .buttonStyle(.plain)
                            .help("点击删除")
                        }
                    }
                }
            } header: {
                Text("个人词表")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本次会送给识别模型 \(speech.vocabulary(system: system.terms).count) 个词（上限 80），修改后重新开始会话生效。")
                    Text("只放会议里真实出现、容易认错的业务词、缩写和人名。latency、bug 这类常见英文词模型本来就认得，放进去反而会干扰识别。")
                }
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 420)
    }

    private func addDraft() {
        let added = draft.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == "\n" }).map(String.init)
        guard !added.isEmpty else { return }
        environment.updateSpeech { speech in
            speech.hotwords = (speech.hotwordList + added).joined(separator: ", ")
        }
        draft = ""
    }

    private func removePersonal(_ term: String) {
        environment.updateSpeech { speech in
            speech.hotwords = speech.hotwordList.filter { $0 != term }.joined(separator: ", ")
        }
    }

    private func toggleSystem(_ term: String) {
        environment.updateSpeech { speech in
            if let index = speech.disabledSystemTerms.firstIndex(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) {
                speech.disabledSystemTerms.remove(at: index)
            } else {
                speech.disabledSystemTerms.append(term)
            }
        }
    }
}

private struct TermChip: View {
    let term: String
    let enabled: Bool
    var removable = false

    var body: some View {
        HStack(spacing: 4) {
            Text(term).strikethrough(!enabled)
            if removable {
                Image(systemName: "xmark").font(.caption2)
            }
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(enabled ? .primary : .secondary)
        .background(Capsule().fill(enabled ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1)))
    }
}

/// 简单的自动换行布局。
private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, point) in arrange(width: bounds.width, subviews: subviews).points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (points, CGSize(width: maxX, height: y + rowHeight))
    }
}
