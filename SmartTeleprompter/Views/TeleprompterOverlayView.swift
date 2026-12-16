import SwiftUI
import UIKit

/// 悬浮在拍摄画面顶部的智能提词框
/// 支持：AI 语音跟随自动滚动、双指捏合/快捷按钮调字号、自由拖拽位置、底部拖拽调高度、点击某句跳转
struct TeleprompterOverlayView: View {
    @ObservedObject var speechManager: SpeechFollowManager
    @ObservedObject var settings: TeleprompterSettings
    let isRecording: Bool

    @State private var boxOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var pinchBaseFontSize: Double?
    @State private var heightDragStart: Double?

    // 匀速滚动模式状态
    @State private var fixedScrollOffset: CGFloat = 0
    @State private var fixedScrollTimer: Timer?

    var body: some View {
        VStack(spacing: 0) {
            // 顶部微型工具栏（拖拽把手 + 字号快捷调节 + 进度）
            headerBar

            // 提词内容滚动区
            contentArea
                .frame(height: settings.boxHeight)

            // 底部高度调节把手
            resizeHandle
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(settings.backgroundOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .padding(.horizontal, 14)
        .offset(boxOffset)
        .gesture(pinchToResizeFontGesture)
        .onChange(of: isRecording) { recording in
            handleFixedScrollState(active: recording && settings.scrollMode == .fixedSpeed)
        }
        .onChange(of: settings.scrollModeRaw) { _ in
            handleFixedScrollState(active: isRecording && settings.scrollMode == .fixedSpeed)
        }
        .onDisappear {
            fixedScrollTimer?.invalidate()
        }
    }

    // MARK: - Subviews

    private var headerBar: some View {
        HStack(spacing: 10) {
            // 拖拽移动区域
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.65))

                Circle()
                    .fill(speechManager.isListening ? Color.green : Color.gray.opacity(0.6))
                    .frame(width: 7, height: 7)

                Text(settings.scrollMode == .voiceFollow ? (speechManager.isListening ? "语音跟随中" : "待机") : "匀速滚动")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.white.opacity(0.85))
            }
            .contentShape(Rectangle())
            .gesture(dragMoveGesture)

            Spacer()

            // 字号一键缩小 / 放大
            HStack(spacing: 6) {
                Button {
                    settings.clampFontSize(settings.fontSize - 2)
                } label: {
                    Text("A-")
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.16), in: Capsule())
                }

                Text("\(Int(settings.fontSize))")
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.white.opacity(0.75))
                    .frame(minWidth: 20)

                Button {
                    settings.clampFontSize(settings.fontSize + 2)
                } label: {
                    Text("A+")
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.16), in: Capsule())
                }
            }

            // 回到开头
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    speechManager.resetProgress()
                    fixedScrollOffset = 0
                }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .padding(5)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.06))
        .clipShape(
            RoundedCornerShape(radius: 16, corners: [.topLeft, .topRight])
        )
    }

    private var contentArea: some View {
        ZStack(alignment: .top) {
            if settings.scrollMode == .voiceFollow {
                voiceFollowScrollView
            } else {
                fixedSpeedScrollView
            }

            // 顶部轻微阅读焦点线（提示视线贴近镜头）
            LinearGradient(
                colors: [Color.yellow.opacity(0.14), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 18)
            .allowsHitTesting(false)
        }
        .scaleEffect(x: settings.isMirrored ? -1 : 1, y: 1)
    }

    private var voiceFollowScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: settings.lineSpacing + 6) {
                    ForEach(speechManager.segments) { segment in
                        segmentTextView(segment)
                            .id(segment.id)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    speechManager.jumpToSegment(segment.id)
                                }
                            }
                    }

                    // 底部留白，确保最后几句也能滚到顶部最佳视线区
                    Color.clear.frame(height: settings.boxHeight * 0.65)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
            }
            .onChange(of: speechManager.activeSegmentIndex) { newIndex in
                // 始终将「上一句」锚定在顶部第 1 行，让正在读的当前句稳稳停在视野第 2 行，绝不会被顶出屏幕
                let scrollTarget = max(0, newIndex - 1)
                withAnimation(.easeOut(duration: 0.38)) {
                    proxy.scrollTo(scrollTarget, anchor: .top)
                }
            }
        }
    }

    private var fixedSpeedScrollView: some View {
        GeometryReader { _ in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: settings.lineSpacing + 6) {
                    ForEach(speechManager.segments) { segment in
                        Text(segment.text)
                            .font(.system(size: settings.fontSize, weight: .semibold))
                            .foregroundColor(.white)
                            .lineSpacing(settings.lineSpacing)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(height: settings.boxHeight)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .offset(y: -fixedScrollOffset)
            }
            .clipped()
        }
    }

    /// 渲染单个句段：已读文字自动变暗，正在读与未读文字保持高亮清晰
    @ViewBuilder
    private func segmentTextView(_ segment: ScriptSegment) -> some View {
        let isActive = (segment.id == speechManager.activeSegmentIndex)
        let isPast = (segment.id < speechManager.activeSegmentIndex)
        let readCount = speechManager.readRawCharacterCount(in: segment)

        if isPast {
            Text(segment.text)
                .font(.system(size: settings.fontSize, weight: .medium))
                .foregroundColor(.white.opacity(0.38))
                .lineSpacing(settings.lineSpacing)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if isActive && readCount > 0 && readCount < segment.text.count {
            let splitIndex = segment.text.index(segment.text.startIndex, offsetBy: readCount)
            let readPart = String(segment.text[..<splitIndex])
            let unreadPart = String(segment.text[splitIndex...])

            (
                Text(readPart)
                    .foregroundColor(.white.opacity(0.42))
                +
                Text(unreadPart)
                    .foregroundColor(.yellow)
            )
            .font(.system(size: settings.fontSize, weight: .bold))
            .lineSpacing(settings.lineSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if isActive {
            Text(segment.text)
                .font(.system(size: settings.fontSize, weight: .bold))
                .foregroundColor(.yellow)
                .lineSpacing(settings.lineSpacing)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(segment.text)
                .font(.system(size: settings.fontSize, weight: .semibold))
                .foregroundColor(.white.opacity(0.92))
                .lineSpacing(settings.lineSpacing)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var resizeHandle: some View {
        HStack {
            Spacer()
            Capsule()
                .fill(Color.white.opacity(0.45))
                .frame(width: 42, height: 4)
            Spacer()
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    if heightDragStart == nil {
                        heightDragStart = settings.boxHeight
                    }
                    let base = heightDragStart ?? settings.boxHeight
                    let updated = base + value.translation.height
                    settings.boxHeight = min(max(updated, 120.0), 420.0)
                }
                .onEnded { _ in
                    heightDragStart = nil
                }
        )
    }

    // MARK: - Gestures & Timers

    private var dragMoveGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                boxOffset = CGSize(
                    width: dragStartOffset.width + value.translation.width,
                    height: dragStartOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                dragStartOffset = boxOffset
            }
    }

    private var pinchToResizeFontGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                if pinchBaseFontSize == nil {
                    pinchBaseFontSize = settings.fontSize
                }
                if let base = pinchBaseFontSize {
                    settings.clampFontSize(base * Double(scale))
                }
            }
            .onEnded { _ in
                pinchBaseFontSize = nil
            }
    }

    private func handleFixedScrollState(active: Bool) {
        fixedScrollTimer?.invalidate()
        fixedScrollTimer = nil
        guard active else { return }

        fixedScrollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { _ in
            fixedScrollOffset += CGFloat(settings.fixedScrollSpeed / 30.0)
        }
    }
}

/// 指定圆角工具形状
struct RoundedCornerShape: Shape {
    var radius: CGFloat
    var corners: UIRectCorner

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}
