import Foundation

/// 将台本拆分为便于滚动与定位的句段
struct ScriptSegment: Identifiable, Equatable {
    let id: Int
    let text: String
    /// 该句段在标准化字符流中的起始/结束索引（左闭右开）
    let normalizedStart: Int
    let normalizedEnd: Int
    /// 标准化索引到本段原始字符偏移的映射
    let normalizedToRawEndOffset: [Int]
}

/// 智能语音对齐引擎：根据实时口播识别结果，在台本中平滑推进当前阅读进度
final class VoiceAlignmentEngine {
    private(set) var segments: [ScriptSegment] = []
    private var normalizedChars: [Character] = []

    /// 当前已读到的标准化字符位置（0...normalizedChars.count）
    private(set) var currentCursor: Int = 0

    /// 加载或更新台本
    func loadScript(_ rawText: String) {
        let lines = Self.splitIntoSegments(rawText)
        var builtSegments: [ScriptSegment] = []
        var allNormalized: [Character] = []

        for (segIdx, line) in lines.enumerated() {
            let startIdx = allNormalized.count
            var rawEndOffsets: [Int] = []
            var rawOffset = 0

            for ch in line {
                rawOffset += 1
                if let norm = Self.normalizeChar(ch) {
                    allNormalized.append(norm)
                    rawEndOffsets.append(rawOffset)
                }
            }

            let endIdx = allNormalized.count
            builtSegments.append(
                ScriptSegment(
                    id: segIdx,
                    text: line,
                    normalizedStart: startIdx,
                    normalizedEnd: endIdx,
                    normalizedToRawEndOffset: rawEndOffsets
                )
            )
        }

        self.segments = builtSegments
        self.normalizedChars = allNormalized
        self.currentCursor = 0
    }

    func reset() {
        currentCursor = 0
    }

    /// 手动点击某一句段时跳转到该句段开头
    func jumpToSegment(_ segmentIndex: Int) {
        guard segments.indices.contains(segmentIndex) else { return }
        currentCursor = segments[segmentIndex].normalizedStart
    }

    /// 根据实时语音识别文本更新游标，返回是否发生了有效推进
    @discardableResult
    func update(withRecognizedText transcript: String) -> Bool {
        guard !normalizedChars.isEmpty else { return false }

        let spokenChars = transcript.compactMap(Self.normalizeChar)
        guard spokenChars.count >= 2 else { return false }

        // 取识别结果末尾 3~10 个字作为匹配探针（兼顾响应速度与抗同音词误匹配）
        let probeLengths = [8, 5, 3].filter { $0 <= spokenChars.count }
        let searchStart = max(0, currentCursor - 3)
        let searchEnd = min(normalizedChars.count, currentCursor + 48)
        guard searchStart < searchEnd else { return false }

        var bestEndPos: Int?
        var bestScore: Double = 0.0

        for probeLen in probeLengths {
            let probe = Array(spokenChars.suffix(probeLen))
            let minWindow = max(2, probeLen - 2)
            let maxWindow = min(searchEnd - searchStart, probeLen + 2)
            guard minWindow <= maxWindow else { continue }

            for start in searchStart..<(searchEnd - minWindow + 1) {
                for winLen in minWindow...maxWindow {
                    let end = start + winLen
                    if end > searchEnd { break }
                    // 只考虑能推进游标（或贴近当前位置）的候选
                    if end <= currentCursor { continue }

                    let candidate = Array(normalizedChars[start..<end])
                    let similarity = Self.similarityScore(probe, candidate)

                    // 对短探针要求更高相似度，防止单字误跳
                    let threshold: Double = (probeLen <= 3) ? 0.67 : 0.52
                    guard similarity >= threshold else { continue }

                    // 距离惩罚：优先匹配离当前游标更近的位置，防止后文重复短语导致大跳跃
                    let jumpDistance = Double(max(0, start - currentCursor))
                    let distancePenalty = jumpDistance * 0.006
                    let lengthBonus = Double(probeLen) * 0.015
                    let totalScore = similarity + lengthBonus - distancePenalty

                    if totalScore > bestScore {
                        bestScore = totalScore
                        bestEndPos = end
                    }
                }
            }

            // 如果较长探针已经找到高置信度匹配，直接使用
            if bestScore >= 0.72 {
                break
            }
        }

        if let matchedEnd = bestEndPos, matchedEnd > currentCursor {
            currentCursor = min(matchedEnd, normalizedChars.count)
            return true
        }
        return false
    }

    /// 当前正在朗读的句段索引
    var activeSegmentIndex: Int {
        guard !segments.isEmpty else { return 0 }
        for seg in segments {
            if currentCursor < seg.normalizedEnd {
                return seg.id
            }
        }
        return segments.count - 1
    }

    /// 整体朗读进度（0.0 ~ 1.0）
    var progress: Double {
        guard !normalizedChars.isEmpty else { return 0 }
        return Double(currentCursor) / Double(normalizedChars.count)
    }

    /// 获取指定句段中已读到的原始字符数（用于实现逐字高亮/变暗效果）
    func readRawCharacterCount(in segment: ScriptSegment) -> Int {
        if currentCursor <= segment.normalizedStart {
            return 0
        }
        if currentCursor >= segment.normalizedEnd {
            return segment.text.count
        }
        let localNormCount = currentCursor - segment.normalizedStart
        let offsetIndex = min(localNormCount - 1, segment.normalizedToRawEndOffset.count - 1)
        guard offsetIndex >= 0 else { return 0 }
        return segment.normalizedToRawEndOffset[offsetIndex]
    }

    // MARK: - Helpers

    /// 将长文本按换行和标点拆成适合提词器逐句滚动的段落
    private static func splitIntoSegments(_ raw: String) -> [String] {
        let rawLines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var result: [String] = []
        let splitPunctuation: Set<Character> = ["。", "！", "？", "；", ".", "!", "?"]

        for line in rawLines {
            if line.count <= 26 {
                result.append(line)
                continue
            }

            var buffer = ""
            for ch in line {
                buffer.append(ch)
                if splitPunctuation.contains(ch) && buffer.count >= 8 {
                    result.append(buffer.trimmingCharacters(in: .whitespaces))
                    buffer = ""
                }
            }
            if !buffer.trimmingCharacters(in: .whitespaces).isEmpty {
                result.append(buffer.trimmingCharacters(in: .whitespaces))
            }
        }

        return result.isEmpty ? ["请点击右上角「台本」输入你的口播内容"] : result
    }

    /// 过滤标点与空白，统一转为小写
    private static func normalizeChar(_ ch: Character) -> Character? {
        if ch.isLetter || ch.isNumber {
            return ch.lowercased().first
        }
        return nil
    }

    /// 基于编辑距离计算两段字符的相似度（0.0 ~ 1.0）
    private static func similarityScore(_ a: [Character], _ b: [Character]) -> Double {
        let m = a.count
        let n = b.count
        guard m > 0, n > 0 else { return 0 }

        var prev = Array(0...n)
        var curr = Array(repeating: 0, count: n + 1)

        for i in 1...m {
            curr[0] = i
            for j in 1...n {
                let cost = (a[i - 1] == b[j - 1]) ? 0 : 1
                curr[j] = min(
                    prev[j] + 1,
                    curr[j - 1] + 1,
                    prev[j - 1] + cost
                )
            }
            swap(&prev, &curr)
        }

        let distance = prev[n]
        let maxLen = max(m, n)
        return 1.0 - (Double(distance) / Double(maxLen))
    }
}
