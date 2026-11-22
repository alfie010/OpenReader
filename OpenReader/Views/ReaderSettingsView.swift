import SwiftUI

struct ReaderSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @AppStorage(ReaderSettingsKeys.fontSize) private var fontSize: Double = 19
    @AppStorage(ReaderSettingsKeys.theme) private var themeRawValue: String = ReaderTheme.paper.rawValue
    @AppStorage(ReaderSettingsKeys.lineSpacing) private var lineSpacingRawValue: String = ReaderLineSpacing.normal.rawValue

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Text("阅读设置")
                    .font(.system(size: 23, weight: .medium, design: .serif))
                    .foregroundStyle(theme.inkColor)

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

            fontSizeSection

            lineSpacingSection

            themeSection

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 18)
        .frame(maxWidth: 480, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(theme.pageColor.ignoresSafeArea())
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
    }

    private var fontSizeSection: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("字号")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                Text("调整正文大小")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.secondaryInkColor)
            }

            Spacer()

            HStack(spacing: 0) {
                stepButton(systemName: "minus", label: "减小字号", enabled: fontSize > 15) {
                    fontSize = max(15, fontSize - 1)
                }

                Text("\(Int(fontSize.rounded()))")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkColor)
                    .frame(width: 46)

                stepButton(systemName: "plus", label: "增大字号", enabled: fontSize < 30) {
                    fontSize = min(30, fontSize + 1)
                }
            }
            .padding(3)
            .background(theme.inkColor.opacity(0.055), in: Capsule())
        }
    }

    private func stepButton(
        systemName: String,
        label: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(theme.inkColor)
                .frame(width: 34, height: 30)
                .background(theme.pageColor.opacity(0.86), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
    }

    private var lineSpacingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("行距")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.inkColor)

            HStack(spacing: 8) {
                ForEach(ReaderLineSpacing.allCases) { spacing in
                    Button {
                        lineSpacingRawValue = spacing.rawValue
                    } label: {
                        Text(spacing.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(
                                lineSpacingRawValue == spacing.rawValue
                                    ? theme.pageColor
                                    : theme.secondaryInkColor
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background {
                                Capsule()
                                    .fill(
                                        lineSpacingRawValue == spacing.rawValue
                                            ? theme.inkColor
                                            : theme.inkColor.opacity(0.055)
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(
                        lineSpacingRawValue == spacing.rawValue ? .isSelected : []
                    )
                }
            }
        }
    }

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("背景")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.inkColor)

            HStack(spacing: 10) {
                ForEach(ReaderTheme.allCases) { option in
                    Button {
                        themeRawValue = option.rawValue
                    } label: {
                        VStack(spacing: 7) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(option.pageColor)

                                Text("Aa")
                                    .font(.system(size: 18, weight: .medium, design: .serif))
                                    .foregroundStyle(option.inkColor)

                                if themeRawValue == option.rawValue {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(option.accentColor, lineWidth: 1.8)
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 17, height: 17)
                                        .background(option.accentColor, in: Circle())
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                        .padding(6)
                                }
                            }
                            .frame(height: 64)
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(option.inkColor.opacity(0.08), lineWidth: 0.7)
                            }

                            Text(option.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(
                                    themeRawValue == option.rawValue
                                        ? theme.inkColor
                                        : theme.secondaryInkColor
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.title)
                    .accessibilityAddTraits(
                        themeRawValue == option.rawValue ? .isSelected : []
                    )
                }
            }
        }
    }
}
