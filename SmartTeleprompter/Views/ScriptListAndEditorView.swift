import SwiftUI
import UIKit

/// 台本列表与新建/编辑界面
struct ScriptListAndEditorView: View {
    @EnvironmentObject var scriptStore: ScriptStore
    @Environment(\.dismiss) private var dismiss

    @State private var editingScript: TeleprompterScript?
    @State private var pasteAlertMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        pasteFromClipboardAndUse()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "doc.on.clipboard.fill")
                                .foregroundColor(.yellow)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("一键粘贴剪贴板台词并直接使用")
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text("先在微信/备忘录复制文案，再点这里即可导入")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("我的台本") {
                    ForEach(scriptStore.scripts) { script in
                    HStack(spacing: 12) {
                        Button {
                            scriptStore.select(script)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(script.title.isEmpty ? "未命名台本" : script.title)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                        .lineLimit(1)

                                    if script.id == scriptStore.activeScript.id {
                                        Text("当前使用")
                                            .font(.caption2.bold())
                                            .foregroundColor(.black)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.yellow, in: Capsule())
                                    }
                                }

                                Text(script.content.replacingOccurrences(of: "\n", with: " "))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)

                                Text("\(script.characterCount) 字 · 预计 \(script.estimatedDurationSeconds) 秒")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        Spacer()

                        Button {
                            editingScript = script
                        } label: {
                            Image(systemName: "pencil.circle.fill")
                                .font(.title3)
                                .foregroundColor(.accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete(perform: scriptStore.deleteScripts)
                }
            }
            .navigationTitle("台本管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editingScript = TeleprompterScript(title: "", content: "")
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $editingScript) { script in
                ScriptEditorSheet(script: script) { saved in
                    scriptStore.saveScript(saved)
                }
            }
            .alert("剪贴板提示", isPresented: Binding(
                get: { pasteAlertMessage != nil },
                set: { if !$0 { pasteAlertMessage = nil } }
            )) {
                Button("好的", role: .cancel) {}
            } message: {
                Text(pasteAlertMessage ?? "")
            }
        }
    }

    private func pasteFromClipboardAndUse() {
        guard let raw = UIPasteboard.general.string?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            pasteAlertMessage = "当前剪贴板里没有文字。请先在微信、备忘录或其他 App 里复制你的台词，再回来点此按钮。"
            return
        }

        let firstLine = raw.components(separatedBy: .newlines)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "剪贴板台本"
        let title = String(firstLine.prefix(16))
        let newScript = TeleprompterScript(title: title, content: raw)
        scriptStore.saveScript(newScript)
        dismiss()
    }
}

private struct ScriptEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var content: String
    private let originalID: UUID
    private let onSave: (TeleprompterScript) -> Void

    init(script: TeleprompterScript, onSave: @escaping (TeleprompterScript) -> Void) {
        self.originalID = script.id
        self._title = State(initialValue: script.title)
        self._content = State(initialValue: script.content)
        self.onSave = onSave
    }

    private var trimmedCharCount: Int {
        content.filter { !$0.isWhitespace && !$0.isNewline }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("台本标题") {
                    TextField("例如：产品开箱口播稿", text: $title)
                }

                Section {
                    Button {
                        if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                            content = pasted
                            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                let firstLine = pasted.components(separatedBy: .newlines)
                                    .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "剪贴板台本"
                                title = String(firstLine.prefix(16))
                            }
                        }
                    } label: {
                        Label("从剪贴板一键粘贴正文", systemImage: "doc.on.clipboard")
                    }

                    TextEditor(text: $content)
                        .frame(minHeight: 280)
                        .font(.body)
                } header: {
                    HStack {
                        Text("口播正文")
                        Spacer()
                        Text("\(trimmedCharCount) 字")
                    }
                } footer: {
                    Text("提示：建议按自然语义适当分段，AI 语音跟随会按句平滑高亮并滚动。")
                }
            }
            .navigationTitle("编辑台本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let script = TeleprompterScript(
                            id: originalID,
                            title: finalTitle.isEmpty ? "新建台本" : finalTitle,
                            content: content
                        )
                        onSave(script)
                        dismiss()
                    }
                    .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
