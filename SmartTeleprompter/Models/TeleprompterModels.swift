import Foundation
import SwiftUI

/// 单篇提词台本模型
struct TeleprompterScript: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var content: String
    var updatedAt: Date = Date()

    /// 有效字数（去除空白与换行）
    var characterCount: Int {
        content.filter { !$0.isWhitespace && !$0.isNewline }.count
    }

    /// 按正常口播语速（约 220 字/分钟）估算时长（秒）
    var estimatedDurationSeconds: Int {
        max(1, Int(Double(characterCount) / 220.0 * 60.0))
    }

    static let sample = TeleprompterScript(
        title: "示例口播：智能提词器演示",
        content: """
        大家好，欢迎来到我的频道！今天给大家分享一个拍视频非常实用的小技巧。
        很多人在面对镜头录口播的时候，总是容易忘词，或者眼神不断往下瞟，看起来很不自然。
        使用这款智能悬浮提词器，字幕会紧贴在手机前置摄像头的下方。
        你只需要像平时聊天一样自然地读出来，系统就会实时识别你的声音，自动把台词滚动到你正在讲的那一句。
        如果你觉得字太小看不清，可以直接在提词框上双指捏合放大，或者点开设置调节字体大小和背景透明度。
        好了，今天的分享就到这里，觉得有用的话记得点赞关注，我们下期见！
        """
    )
}

/// 提词滚动模式
enum ScrollMode: String, CaseIterable, Identifiable, Codable {
    case voiceFollow = "AI 语音跟随"
    case fixedSpeed = "匀速自动滚动"

    var id: String { rawValue }
}

/// 识别语言选项
enum RecognitionLanguage: String, CaseIterable, Identifiable, Codable {
    case zhCN = "zh-CN"
    case enUS = "en-US"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zhCN: return "中文（普通话）"
        case .enUS: return "English (US)"
        }
    }
}

/// 语音跟随灵敏度档位
enum FollowSensitivity: String, CaseIterable, Identifiable, Codable {
    case steady = "稳健"
    case balanced = "标准"
    case snappy = "灵敏"

    var id: String { rawValue }
}

/// 提词器外观与行为设置（持久化）
final class TeleprompterSettings: ObservableObject {
    @AppStorage("tp_fontSize") var fontSize: Double = 24.0
    @AppStorage("tp_backgroundOpacity") var backgroundOpacity: Double = 0.55
    @AppStorage("tp_boxHeight") var boxHeight: Double = 210.0
    @AppStorage("tp_scrollMode") var scrollModeRaw: String = ScrollMode.voiceFollow.rawValue
    @AppStorage("tp_fixedSpeed") var fixedScrollSpeed: Double = 20.0 // pt/s
    @AppStorage("tp_language") var languageRaw: String = RecognitionLanguage.zhCN.rawValue
    @AppStorage("tp_sensitivity") var sensitivityRaw: String = FollowSensitivity.balanced.rawValue
    @AppStorage("tp_mirrorMode") var isMirrored: Bool = false
    @AppStorage("tp_countdownSeconds") var countdownSeconds: Int = 3
    @AppStorage("tp_lineSpacing") var lineSpacing: Double = 8.0

    var scrollMode: ScrollMode {
        get { ScrollMode(rawValue: scrollModeRaw) ?? .voiceFollow }
        set { scrollModeRaw = newValue.rawValue; objectWillChange.send() }
    }

    var language: RecognitionLanguage {
        get { RecognitionLanguage(rawValue: languageRaw) ?? .zhCN }
        set { languageRaw = newValue.rawValue; objectWillChange.send() }
    }

    var sensitivity: FollowSensitivity {
        get { FollowSensitivity(rawValue: sensitivityRaw) ?? .balanced }
        set { sensitivityRaw = newValue.rawValue; objectWillChange.send() }
    }

    func clampFontSize(_ newSize: Double) {
        fontSize = min(max(newSize, 14.0), 52.0)
    }
}

/// 台本存储管理
final class ScriptStore: ObservableObject {
    @Published var scripts: [TeleprompterScript] = []
    @Published var activeScriptID: UUID?

    private let storageKey = "smart_teleprompter_scripts_v1"
    private let activeKey = "smart_teleprompter_active_id_v1"

    init() {
        load()
    }

    var activeScript: TeleprompterScript {
        if let id = activeScriptID, let found = scripts.first(where: { $0.id == id }) {
            return found
        }
        return scripts.first ?? .sample
    }

    func select(_ script: TeleprompterScript) {
        activeScriptID = script.id
        UserDefaults.standard.set(script.id.uuidString, forKey: activeKey)
    }

    func saveScript(_ script: TeleprompterScript) {
        var updated = script
        updated.updatedAt = Date()
        if let idx = scripts.firstIndex(where: { $0.id == script.id }) {
            scripts[idx] = updated
        } else {
            scripts.insert(updated, at: 0)
        }
        select(updated)
        persist()
    }

    func deleteScripts(at offsets: IndexSet) {
        scripts.remove(atOffsets: offsets)
        if scripts.isEmpty {
            scripts = [.sample]
        }
        if activeScriptID == nil || !scripts.contains(where: { $0.id == activeScriptID }) {
            select(scripts[0])
        }
        persist()
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([TeleprompterScript].self, from: data),
           !decoded.isEmpty {
            scripts = decoded
        } else {
            scripts = [.sample]
        }

        if let idStr = UserDefaults.standard.string(forKey: activeKey),
           let uuid = UUID(uuidString: idStr),
           scripts.contains(where: { $0.id == uuid }) {
            activeScriptID = uuid
        } else {
            activeScriptID = scripts.first?.id
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(scripts) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
