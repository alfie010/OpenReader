import SwiftUI

/// Multi-category picker sheet allowing a PDF or TXT book to belong to any number of categories.
struct BookCategoriesSheetView: View {
    let bookID: UUID
    let theme: ReaderTheme

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var newCategoryName = ""
    @State private var newCategoryColorHex: UInt32 = ReaderCategory.paletteHexes[0]

    private var book: ReaderBook? {
        library.books.first(where: { $0.id == bookID })
    }

    private var selectedCategoryIDs: Set<UUID> {
        Set(book?.categoryIDs ?? [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("设置分类")
                        .font(.system(size: 21, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)

                    if let book {
                        HStack(spacing: 6) {
                            Text(book.format.title)
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(theme.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.accentColor.opacity(0.12), in: Capsule())

                            Text(book.title)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text("完成")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(theme.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            // Quick create + immediately assign
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: newCategoryColorHex))

                    TextField("新建分类名称（创建后自动加入）…", text: $newCategoryName)
                        .font(.system(size: 13))
                        .foregroundStyle(theme.inkColor)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            createAndAssign()
                        }

                    if !newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("添加") {
                            createAndAssign()
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
                }

                HStack(spacing: 8) {
                    Text("标签颜色")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)

                    ForEach(ReaderCategory.paletteHexes, id: \.self) { hex in
                        Button {
                            newCategoryColorHex = hex
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 16, height: 16)
                                if newCategoryColorHex == hex {
                                    Circle()
                                        .strokeBorder(theme.inkColor, lineWidth: 1.6)
                                        .frame(width: 22, height: 22)
                                }
                            }
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Text("已选 \(selectedCategoryIDs.count) 个 · 可多选")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                }
            }

            if library.categories.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.6))
                    Text("还没有分类")
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("在上方输入分类名称，一本书可以同时加入多个分类。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInkColor)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 36)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(library.categories) { category in
                            let isSelected = selectedCategoryIDs.contains(category.id)
                            Button {
                                library.toggleCategory(category.id, for: bookID)
                            } label: {
                                HStack(spacing: 11) {
                                    Circle()
                                        .fill(Color(hex: category.colorHex))
                                        .frame(width: 10, height: 10)

                                    Text(category.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(theme.inkColor)
                                        .lineLimit(1)

                                    Text("\(library.bookCount(in: category.id))")
                                        .font(.system(size: 11, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.secondaryInkColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(theme.inkColor.opacity(0.055), in: Capsule())

                                    Spacer()

                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(
                                            isSelected ? theme.accentColor : theme.secondaryInkColor.opacity(0.42)
                                        )
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 11)
                                .background(
                                    isSelected
                                        ? theme.accentColor.opacity(0.09)
                                        : theme.inkColor.opacity(0.035),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            isSelected
                                                ? theme.accentColor.opacity(0.28)
                                                : theme.inkColor.opacity(0.07),
                                            lineWidth: 0.7
                                        )
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .frame(minWidth: 340, idealWidth: 440, maxWidth: 520, minHeight: 380, idealHeight: 480, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onAppear {
            let palette = ReaderCategory.paletteHexes
            newCategoryColorHex = palette[library.categories.count % palette.count]
        }
    }

    private func createAndAssign() {
        let trimmed = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let created = library.createCategory(name: trimmed, colorHex: newCategoryColorHex) {
            library.addCategory(created.id, to: bookID)
            newCategoryName = ""
            let palette = ReaderCategory.paletteHexes
            newCategoryColorHex = palette[library.categories.count % palette.count]
        }
    }
}

/// Library-wide category management sheet (create, rename, recolor, delete).
struct ManageCategoriesSheetView: View {
    let theme: ReaderTheme
    var onDeletedCategory: ((UUID) -> Void)? = nil

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var newName = ""
    @State private var newColorHex: UInt32 = ReaderCategory.paletteHexes[0]
    @State private var editingCategoryID: UUID?
    @State private var editName = ""
    @State private var editColorHex: UInt32 = ReaderCategory.paletteHexes[0]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("管理分类")
                        .font(.system(size: 21, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("PDF 与 TXT 可同时加入多个分类，删除分类不会删除文件。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInkColor)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 32, height: 32)
                        .background(theme.inkColor.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }

            // Create new category bar
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color(hex: newColorHex))
                        .frame(width: 10, height: 10)

                    TextField("输入新分类名，如：VLA 论文、科幻小说…", text: $newName)
                        .font(.system(size: 13))
                        .foregroundStyle(theme.inkColor)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            createCategory()
                        }

                    Button {
                        createCategory()
                    } label: {
                        Text("创建")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 26)
                            .background(theme.accentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
                }

                HStack(spacing: 8) {
                    Text("颜色")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)

                    ForEach(ReaderCategory.paletteHexes, id: \.self) { hex in
                        Button {
                            newColorHex = hex
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 16, height: 16)
                                if newColorHex == hex {
                                    Circle()
                                        .strokeBorder(theme.inkColor, lineWidth: 1.6)
                                        .frame(width: 22, height: 22)
                                }
                            }
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if library.categories.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.6))
                    Text("还没有分类")
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("创建分类后，可将 PDF 文献和 TXT 书籍归入一个或多个分类。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInkColor)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 32)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(library.categories) { category in
                            categoryRow(category)
                        }
                    }
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .frame(minWidth: 340, idealWidth: 460, maxWidth: 540, minHeight: 380, idealHeight: 500, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onAppear {
            let palette = ReaderCategory.paletteHexes
            newColorHex = palette[library.categories.count % palette.count]
        }
    }

    @ViewBuilder
    private func categoryRow(_ category: ReaderCategory) -> some View {
        if editingCategoryID == category.id {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color(hex: editColorHex))
                        .frame(width: 10, height: 10)

                    TextField("分类名称", text: $editName)
                        .font(.system(size: 13.5))
                        .foregroundStyle(theme.inkColor)
                        .textFieldStyle(.plain)
                        .onSubmit { saveEdit(category.id) }

                    Button("取消") {
                        editingCategoryID = nil
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryInkColor)
                    .buttonStyle(.plain)

                    Button("保存") {
                        saveEdit(category.id)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                    .buttonStyle(.plain)
                }

                HStack(spacing: 7) {
                    ForEach(ReaderCategory.paletteHexes, id: \.self) { hex in
                        Button {
                            editColorHex = hex
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 15, height: 15)
                                if editColorHex == hex {
                                    Circle()
                                        .strokeBorder(theme.inkColor, lineWidth: 1.5)
                                        .frame(width: 20, height: 20)
                                }
                            }
                            .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.accentColor.opacity(0.35), lineWidth: 0.8)
            }
        } else {
            HStack(spacing: 11) {
                Circle()
                    .fill(Color(hex: category.colorHex))
                    .frame(width: 10, height: 10)

                Text(category.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.inkColor)
                    .lineLimit(1)

                Text("\(library.bookCount(in: category.id)) 本")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryInkColor)

                Spacer()

                Button {
                    editingCategoryID = category.id
                    editName = category.name
                    editColorHex = category.colorHex
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("编辑分类")

                Button(role: .destructive) {
                    let id = category.id
                    library.deleteCategory(id)
                    onDeletedCategory?(id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.red.opacity(0.8))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除分类")
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(theme.inkColor.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.inkColor.opacity(0.07), lineWidth: 0.7)
            }
        }
    }

    private func createCategory() {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = library.createCategory(name: trimmed, colorHex: newColorHex)
        newName = ""
        let palette = ReaderCategory.paletteHexes
        newColorHex = palette[library.categories.count % palette.count]
    }

    private func saveEdit(_ id: UUID) {
        library.updateCategory(id, name: editName, colorHex: editColorHex)
        editingCategoryID = nil
    }
}
