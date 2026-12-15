import SwiftUI

/// 台本列表与新建/编辑界面
struct ScriptListAndEditorView: View {
    @EnvironmentObject var scriptStore: ScriptStore
    @Environment(\.dismiss) private var dismiss

    @State private var editingScript: TeleprompterScript?

    var body: some View {
        NavigationStack {
            List {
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
        }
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
