import SwiftUI

/// 提词器字体、透明度、滚动模式与拍摄设置面板
struct SettingsSheetView: View {
    @ObservedObject var settings: TeleprompterSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("字幕外观") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("字体大小")
                            Spacer()
                            Text("\(Int(settings.fontSize)) pt")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.fontSize, in: 14...52, step: 1)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("背景不透明度")
                            Spacer()
                            Text("\(Int(settings.backgroundOpacity * 100))%")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.backgroundOpacity, in: 0.0...0.85, step: 0.05)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("提词框高度")
                            Spacer()
                            Text("\(Int(settings.boxHeight)) pt")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.boxHeight, in: 120...420, step: 10)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("行间距")
                            Spacer()
                            Text("\(Int(settings.lineSpacing)) pt")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.lineSpacing, in: 2...20, step: 1)
                    }

                    Toggle("镜像翻转（外接提词分光镜使用）", isOn: $settings.isMirrored)
                }

                Section("智能滚动模式") {
                    Picker("滚动方式", selection: Binding(
                        get: { settings.scrollMode },
                        set: { settings.scrollMode = $0 }
                    )) {
                        ForEach(ScrollMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if settings.scrollMode == .voiceFollow {
                        Picker("跟词灵敏度", selection: Binding(
                            get: { settings.sensitivity },
                            set: { settings.sensitivity = $0 }
                        )) {
                            ForEach(FollowSensitivity.allCases) { level in
                                Text(level.rawValue).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)

                        Picker("语音识别语言", selection: Binding(
                            get: { settings.language },
                            set: { settings.language = $0 }
                        )) {
                            ForEach(RecognitionLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("匀速滚动速度")
                                Spacer()
                                Text("\(Int(settings.fixedScrollSpeed)) pt/秒")
                                    .foregroundColor(.secondary)
                            }
                            Slider(value: $settings.fixedScrollSpeed, in: 6...80, step: 2)
                        }
                    }
                }

                Section("拍摄倒计时") {
                    Picker("开拍倒计时", selection: $settings.countdownSeconds) {
                        Text("关闭").tag(0)
                        Text("3 秒").tag(3)
                        Text("5 秒").tag(5)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("提词器设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
