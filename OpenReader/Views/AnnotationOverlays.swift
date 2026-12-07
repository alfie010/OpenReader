import SwiftUI

struct AnnotationActionBar: View {
    let theme: ReaderTheme
    let activeColor: AnnotationColor
    let activeStyle: AnnotationStyle
    let isExisting: Bool
    let existingNote: String?
    let onSelectColor: (AnnotationColor) -> Void
    let onToggleStyle: (AnnotationStyle) -> Void
    let onEditNote: () -> Void
    var hasLinkedNote: Bool = false
    var onBindNote: (() -> Void)? = nil
    var onTranslate: (() -> Void)? = nil
    var onAskAI: (() -> Void)? = nil
    let onCopy: () -> Void
    let onDelete: (() -> Void)?

    private var hasNote: Bool {
        guard let existingNote else { return false }
        return !existingNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    HStack(spacing: 7) {
                        ForEach(AnnotationColor.allCases) { color in
                            Button {
                                onSelectColor(color)
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(color.swatchColor)
                                        .frame(width: 20, height: 20)

                                    if activeColor == color {
                                        Circle()
                                            .strokeBorder(theme.inkColor, lineWidth: 1.8)
                                            .frame(width: 25, height: 25)
                                    }
                                }
                                .frame(width: 26, height: 26)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.title)
                        }
                    }

                    divider

                    HStack(spacing: 2) {
                        toolbarButton(
                            systemName: activeStyle == .highlight ? "underline" : "highlighter",
                            label: activeStyle == .highlight ? L10n.tr("切换为下划线") : L10n.tr("切换为高亮"),
                            isActive: isExisting
                        ) {
                            onToggleStyle(activeStyle == .highlight ? .underline : .highlight)
                        }

                        toolbarButton(
                            systemName: hasNote ? "note.text.badge.plus" : "note.text",
                            label: hasNote ? L10n.tr("编辑笔记") : L10n.tr("写笔记"),
                            isActive: hasNote
                        ) {
                            onEditNote()
                        }

                        if let onBindNote {
                            toolbarButton(
                                systemName: hasLinkedNote ? "pencil.and.outline" : "square.and.pencil",
                                label: hasLinkedNote ? L10n.tr("打开绑定手写笔记") : L10n.tr("绑定手写笔记"),
                                isActive: hasLinkedNote,
                                action: onBindNote
                            )
                        }

                        if let onTranslate {
                            toolbarButton(
                                systemName: "translate",
                                label: L10n.tr("翻译为中文"),
                                isActive: false,
                                action: onTranslate
                            )
                        }

                        if let onAskAI {
                            toolbarButton(
                                systemName: "sparkles",
                                label: L10n.tr("AI 提问"),
                                isActive: true,
                                action: onAskAI
                            )
                        }

                        toolbarButton(
                            systemName: "doc.on.doc",
                            label: L10n.tr("复制"),
                            isActive: false
                        ) {
                            onCopy()
                        }

                        if let onDelete {
                            toolbarButton(
                                systemName: "trash",
                                label: L10n.tr("删除标注"),
                                isActive: false,
                                isDestructive: true,
                                action: onDelete
                            )
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24))

                if let note = existingNote, !note.isEmpty {
                    Button(action: onEditNote) {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: "text.quote")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(activeColor.swatchColor)
                                .padding(.top, 2)

                            Text(note)
                                .font(.system(size: 12.5))
                                .foregroundStyle(theme.inkColor.opacity(0.92))
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)

                            Spacer(minLength: 4)

                            Image(systemName: "pencil")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.secondaryInkColor)
                                .padding(.top, 2)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .frame(maxWidth: 310, alignment: .leading)
                        .liquidGlassCard(cornerRadius: 14, tint: theme.pageColor.opacity(0.32), interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.inkColor.opacity(0.12))
            .frame(width: 0.8, height: 18)
    }

    private func toolbarButton(
        systemName: String,
        label: String,
        isActive: Bool,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(
                    isDestructive
                        ? Color.red.opacity(0.86)
                        : (isActive ? theme.accentColor : theme.inkColor)
                )
                .frame(width: 32, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct SelectionHandleView: View {
    enum Edge {
        case start
        case end
    }

    let edge: Edge
    let lineHeight: CGFloat
    let color: Color

    var body: some View {
        VStack(spacing: 0) {
            if edge == .start {
                Circle()
                    .fill(color)
                    .frame(width: 11, height: 11)
                    .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1)
            }

            Rectangle()
                .fill(color)
                .frame(width: 2.2, height: max(12, lineHeight + 2))

            if edge == .end {
                Circle()
                    .fill(color)
                    .frame(width: 11, height: 11)
                    .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1)
            }
        }
        .frame(width: 36, height: max(36, lineHeight + 24))
        .contentShape(Rectangle())
    }
}

struct AnnotationNoteEditorView: View {
    let quote: String
    let theme: ReaderTheme
    @State private var noteText: String
    @State private var selectedColor: AnnotationColor
    @State private var selectedStyle: AnnotationStyle
    let canDelete: Bool
    let onSave: (String, AnnotationColor, AnnotationStyle) -> Void
    let onDelete: (() -> Void)?
    let onClose: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isEditorFocused: Bool

    private func closePanel() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    init(
        quote: String,
        initialNote: String?,
        initialColor: AnnotationColor,
        initialStyle: AnnotationStyle,
        theme: ReaderTheme,
        canDelete: Bool,
        onSave: @escaping (String, AnnotationColor, AnnotationStyle) -> Void,
        onDelete: (() -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.quote = quote
        self.theme = theme
        self.canDelete = canDelete
        self.onSave = onSave
        self.onDelete = onDelete
        self.onClose = onClose
        _noteText = State(initialValue: initialNote ?? "")
        _selectedColor = State(initialValue: initialColor)
        _selectedStyle = State(initialValue: initialStyle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("笔记与标注")
                    .font(.system(size: 21, weight: .medium, design: .serif))
                    .foregroundStyle(theme.inkColor)

                Spacer()

                Button("取消") {
                    closePanel()
                }
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(theme.secondaryInkColor)
                .buttonStyle(.plain)

                Button {
                    onSave(noteText, selectedColor, selectedStyle)
                    closePanel()
                } label: {
                    Text("保存")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(theme.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
            }

            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(selectedColor.swatchColor)
                    .frame(width: 3.5)

                Text(quote)
                    .font(.system(size: 14, design: .serif))
                    .foregroundStyle(theme.inkColor.opacity(0.86))
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    ForEach(AnnotationColor.allCases) { color in
                        Button {
                            selectedColor = color
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(color.swatchColor)
                                    .frame(width: 22, height: 22)
                                if selectedColor == color {
                                    Circle()
                                        .strokeBorder(theme.inkColor, lineWidth: 1.8)
                                        .frame(width: 28, height: 28)
                                }
                            }
                            .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.title)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    ForEach(AnnotationStyle.allCases) { style in
                        Button {
                            selectedStyle = style
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: style.systemImage)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(style.title)
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(
                                selectedStyle == style ? theme.pageColor : theme.secondaryInkColor
                            )
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background {
                                Capsule()
                                    .fill(
                                        selectedStyle == style
                                            ? theme.inkColor
                                            : theme.inkColor.opacity(0.06)
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $noteText)
                    .font(.system(size: 14.5))
                    .foregroundStyle(theme.inkColor)
                    .scrollContentBackground(.hidden)
                    .focused($isEditorFocused)
                    .padding(10)

                if noteText.isEmpty {
                    Text("写下这一段的想法或批注…")
                        .font(.system(size: 14.5))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.7))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 18)
                        .allowsHitTesting(false)
                }
            }
            .frame(minHeight: 130, maxHeight: 220)
            .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.inkColor.opacity(0.09), lineWidth: 0.7)
            }

            if canDelete, let onDelete {
                Button(role: .destructive) {
                    onDelete()
                    closePanel()
                } label: {
                    Label("删除这条标注", systemImage: "trash")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.red.opacity(0.86))
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .readerPanelSurface(theme: theme, isSidebar: onClose != nil)
        .adaptiveDockedKeyboardAvoidance()
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onAppear {
            isEditorFocused = true
        }
    }
}

// MARK: - Floating Chinese Translation Card (PDF & TXT Selection)

struct SelectionTranslationState: Identifiable, Equatable {
    enum Target: Equatable {
        case text(range: TextRange, existingAnnotationID: UUID?)
        case pdf(pageIndex: Int, rects: [NormalizedRect], existingAnnotationID: UUID?)
    }

    let id = UUID()
    let target: Target
    let sourceText: String
    let existingNote: String?
    var translatedText: String?
    var providerName: String?
    var isLoading: Bool = true
    var errorMessage: String?
    var didSaveAsAnnotation: Bool = false
}

struct TranslationFloatingCard: View {
    let state: SelectionTranslationState
    let theme: ReaderTheme
    let onRetry: () -> Void
    let onCopy: (String) -> Void
    let onSaveAsAnnotation: (String) -> Void
    let onDismiss: () -> Void

    @State private var isSourceExpanded = false
    @State private var dragOffset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Draggable header bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "translate")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.pageColor)
                        .frame(width: 22, height: 22)
                        .background(theme.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                    Text("中文翻译")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor)

                    if let provider = state.providerName, !provider.isEmpty {
                        Text(provider)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.secondaryInkColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.inkColor.opacity(0.06), in: Capsule())
                    }
                }

                Spacer(minLength: 4)

                if let translated = state.translatedText, !translated.isEmpty {
                    Button {
                        onCopy(translated)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)
                            .frame(width: 28, height: 28)
                            .background(theme.inkColor.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("复制译文")

                    Button {
                        onSaveAsAnnotation(translated)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: state.didSaveAsAnnotation ? "checkmark" : "highlighter")
                                .font(.system(size: 10, weight: .semibold))
                            Text(state.didSaveAsAnnotation ? "已标注" : "存为标注")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(state.didSaveAsAnnotation ? theme.accentColor : theme.pageColor)
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(
                            state.didSaveAsAnnotation ? theme.accentColor.opacity(0.14) : theme.accentColor,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(state.didSaveAsAnnotation)
                }

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 26, height: 26)
                        .background(theme.inkColor.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭翻译浮窗")
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { value in
                        dragOffset = value.translation
                    }
                    .onEnded { value in
                        committedOffset.width += value.translation.width
                        committedOffset.height += value.translation.height
                        dragOffset = .zero
                    }
            )

            // Compact collapsible original quote
            Button {
                withAnimation(.snappy(duration: 0.18)) {
                    isSourceExpanded.toggle()
                }
            } label: {
                HStack(alignment: .top, spacing: 7) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(theme.accentColor.opacity(0.65))
                        .frame(width: 2.5)

                    Text(state.sourceText)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(isSourceExpanded ? nil : 2)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(theme.inkColor.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)

            // Translated result / loading / error
            if state.isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在免费翻译为中文…")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInkColor)
                    Spacer()
                }
                .padding(.vertical, 8)
            } else if let error = state.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.red.opacity(0.85))
                    Text(error)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.inkColor)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("重试", action: onRetry)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                        .buttonStyle(.plain)
                }
                .padding(10)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if let translated = state.translatedText {
                ViewThatFits(in: .vertical) {
                    Text(translated)
                        .font(.system(size: 14.5))
                        .foregroundStyle(theme.inkColor)
                        .lineSpacing(4.5)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    ScrollView {
                        Text(translated)
                            .font(.system(size: 14.5))
                            .foregroundStyle(theme.inkColor)
                            .lineSpacing(4.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 210)
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: 460)
        .liquidGlassCard(cornerRadius: 20, tint: theme.pageColor.opacity(0.42))
        .offset(
            x: committedOffset.width + dragOffset.width,
            y: committedOffset.height + dragOffset.height
        )
    }
}
