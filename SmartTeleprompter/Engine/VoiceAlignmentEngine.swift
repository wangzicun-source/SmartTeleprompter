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
    func update(withRecognizedText transcript: String, sensitivity: FollowSensitivity = .balanced) -> Bool {
        guard !normalizedChars.isEmpty else { return false }

        let spokenChars = transcript.compactMap(Self.normalizeChar)
        guard spokenChars.count >= 2 else { return false }

        // 按灵敏度档位动态调整前向窗口与匹配阈值
        let lookahead: Int
        let baseThreshold: Double
        let distancePenaltyWeight: Double
        switch sensitivity {
        case .steady:
            lookahead = 22
            baseThreshold = 0.64
            distancePenaltyWeight = 0.018
        case .balanced:
            lookahead = 28
            baseThreshold = 0.56
            distancePenaltyWeight = 0.012
        case .snappy:
            lookahead = 34
            baseThreshold = 0.50
            distancePenaltyWeight = 0.008
        }

        let probeLengths = [7, 5, 3, 2].filter { $0 <= spokenChars.count }
        let searchStart = max(0, currentCursor - 2)
        let searchEnd = min(normalizedChars.count, currentCursor + lookahead)
        guard searchStart < searchEnd else { return false }

        var bestEndPos: Int?
        var bestScore: Double = 0.0

        for probeLen in probeLengths {
            let probe = Array(spokenChars.suffix(probeLen))
            // 短探针（2~3字）只在紧贴当前游标的 10 字以内搜索，既秒响应又不乱跳
            let localSearchEnd = (probeLen <= 3)
                ? min(searchEnd, currentCursor + 10)
                : searchEnd
            guard searchStart < localSearchEnd else { continue }

            let minWindow = max(2, probeLen - 1)
            let maxWindow = min(localSearchEnd - searchStart, probeLen + 1)
            guard minWindow <= maxWindow else { continue }

            for start in searchStart..<(localSearchEnd - minWindow + 1) {
                for winLen in minWindow...maxWindow {
                    let end = start + winLen
                    if end > localSearchEnd { break }
                    if end <= currentCursor { continue }

                    let candidate = Array(normalizedChars[start..<end])
                    let similarity = Self.similarityScore(probe, candidate)

                    // 2 字探针要求完全一致（1.0），3 字探针要求 >= 0.67，长探针容忍同音误差
                    let threshold: Double
                    if probeLen == 2 {
                        threshold = 0.99
                    } else if probeLen == 3 {
                        threshold = 0.66
                    } else {
                        threshold = baseThreshold
                    }
                    guard similarity >= threshold else { continue }

                    let jumpDistance = Double(max(0, start - currentCursor))
                    let distancePenalty = jumpDistance * distancePenaltyWeight
                    let lengthBonus = Double(probeLen) * 0.02
                    let totalScore = similarity + lengthBonus - distancePenalty

                    if totalScore > bestScore {
                        bestScore = totalScore
                        bestEndPos = end
                    }
                }
            }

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

    /// 当前正在朗读的句段索引（提前 2 字触发预滚动，消除等整句读完才滚的延迟感）
    var activeSegmentIndex: Int {
        guard !segments.isEmpty else { return 0 }
        let leadCursor = currentCursor + 2
        for seg in segments {
            if leadCursor < seg.normalizedEnd {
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

    /// 将长文本按换行、逗号与句末标点拆成短句（约 8~16 字一行），让滚动更跟手
    private static func splitIntoSegments(_ raw: String) -> [String] {
        let rawLines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var result: [String] = []
        let strongPunctuation: Set<Character> = ["。", "！", "？", "；", ".", "!", "?", ";"]
        let softPunctuation: Set<Character> = ["，", "、", "：", ",", ":"]

        for line in rawLines {
            if line.count <= 14 {
                result.append(line)
                continue
            }

            var buffer = ""
            for ch in line {
                buffer.append(ch)
                let trimmedCount = buffer.trimmingCharacters(in: .whitespaces).count
                if strongPunctuation.contains(ch) && trimmedCount >= 4 {
                    result.append(buffer.trimmingCharacters(in: .whitespaces))
                    buffer = ""
                } else if softPunctuation.contains(ch) && trimmedCount >= 7 {
                    result.append(buffer.trimmingCharacters(in: .whitespaces))
                    buffer = ""
                } else if trimmedCount >= 16 {
                    result.append(buffer.trimmingCharacters(in: .whitespaces))
                    buffer = ""
                }
            }
            if !buffer.trimmingCharacters(in: .whitespaces).isEmpty {
                result.append(buffer.trimmingCharacters(in: .whitespaces))
            }
        }

        return result.isEmpty ? ["请点击左上角「台本」导入你的口播内容"] : result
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
