import SwiftUI

struct PDFAnnotationsSheetView: View {
    let bookTitle: String
    let annotations: [PDFAnnotationItem]
    let theme: ReaderTheme
    let onJump: (PDFAnnotationItem) -> Void
    let onEdit: (PDFAnnotationItem) -> Void
    let onDelete: (PDFAnnotationItem) -> Void
    var onOpenLinkedNote: ((PDFAnnotationItem) -> Void)? = nil
    var onClose: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var filter: Filter = .all

    private func closePanel() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    private enum Filter: String, CaseIterable, Identifiable {
        case all
        case notesOnly

        var id: String { rawValue }
    }

    private var noteCount: Int {
        annotations.filter(\.hasNote).count
    }

    private var filteredAnnotations: [PDFAnnotationItem] {
        switch filter {
        case .all: annotations
        case .notesOnly: annotations.filter(\.hasNote)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PDF 标注与笔记")
                        .font(.system(size: 22, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text(bookTitle)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    closePanel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 32, height: 32)
                        .liquidGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }

            if !annotations.isEmpty {
                HStack(spacing: 8) {
                    filterChip(title: "全部 (\(annotations.count))", target: .all)
                    filterChip(title: "含笔记 (\(noteCount))", target: .notesOnly)
                    Spacer()
                }
            }

            if filteredAnnotations.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredAnnotations) { item in
                            annotationRow(item)
                        }
                    }
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .readerPanelSurface(theme: theme, isSidebar: onClose != nil)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
    }

    private func filterChip(title: LocalizedStringKey, target: Filter) -> some View {
        let selected = (filter == target)
        return Button {
            filter = target
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(selected ? theme.pageColor : theme.secondaryInkColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    Capsule()
                        .fill(selected ? theme.inkColor : theme.inkColor.opacity(0.06))
                }
        }
        .buttonStyle(.plain)
    }

    private func annotationRow(_ item: PDFAnnotationItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                if onClose == nil {
                    dismiss()
                }
                onJump(item)
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(item.color.swatchColor)
                            .frame(width: 3.5)

                        Text(item.quote)
                            .font(.system(size: 14, design: .serif))
                            .foregroundStyle(theme.inkColor)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let note = item.note, !note.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "text.quote")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(item.color.swatchColor)
                                .padding(.top, 2)
                            Text(note)
                                .font(.system(size: 13))
                                .foregroundStyle(theme.inkColor.opacity(0.84))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            theme.inkColor.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Image(systemName: item.style.systemImage)
                        .font(.system(size: 10, weight: .semibold))
                    Text("第 \(item.pageIndex + 1) 页")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryInkColor)

                Text("·")
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.5))

                Text(item.updatedAt, style: .date)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.85))

                Spacer()

                if let onOpenLinkedNote {
                    Button {
                        onOpenLinkedNote(item)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: item.hasLinkedNotebook ? "pencil.and.outline" : "square.and.pencil")
                                .font(.system(size: 10.5, weight: .semibold))
                            if item.hasLinkedNotebook {
                                Text("手写笔记")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                        }
                        .foregroundStyle(item.hasLinkedNotebook ? theme.accentColor : theme.secondaryInkColor)
                        .padding(.horizontal, item.hasLinkedNotebook ? 7 : 6)
                        .frame(height: 24)
                        .background {
                            if item.hasLinkedNotebook {
                                Capsule().fill(theme.accentColor.opacity(0.12))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.hasLinkedNotebook ? "打开绑定手写笔记" : "绑定手写笔记")
                }

                Button {
                    onEdit(item)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 28, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("编辑笔记")

                Button(role: .destructive) {
                    onDelete(item)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.red.opacity(0.76))
                        .frame(width: 28, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除标注")
            }
        }
        .padding(14)
        .background(
            theme.inkColor.opacity(0.038),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: filter == .notesOnly ? "note.text" : "highlighter")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(theme.secondaryInkColor.opacity(0.75))

            Text(filter == .notesOnly ? "还没有写过笔记" : "还没有 PDF 标注")
                .font(.system(size: 16, weight: .medium, design: .serif))
                .foregroundStyle(theme.inkColor)

            Text("在 PDF 正文中长按文字即可划词高亮、下划线与记录笔记；点顶部画笔图标可进行手写批注。")
                .font(.system(size: 12.5))
                .foregroundStyle(theme.secondaryInkColor)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 40)
    }
}
