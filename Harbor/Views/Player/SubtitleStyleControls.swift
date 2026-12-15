import SwiftUI

struct SubtitleStyleControls: View {
    @Binding var style: SubtitleStyle

    var body: some View {
        Picker(HarborLocalization.text("Subtitle background color"), selection: $style.background) {
            ForEach(SubtitleStyle.SurfaceColor.allCases, id: \.self) { color in
                Text(HarborLocalization.text(color.rawValue)).tag(color)
            }
        }
        VStack(alignment: .leading) {
            Text(HarborLocalization.text("Subtitle background opacity"))
            Slider(value: $style.backgroundOpacity, in: 0...1, step: 0.05)
                .accessibilityLabel(HarborLocalization.text("Subtitle background opacity"))
        }
        Toggle(HarborLocalization.text("Bold subtitles"), isOn: $style.bold)
        Toggle(HarborLocalization.text("Subtitle outline"), isOn: $style.outlineEnabled)
        if style.outlineEnabled {
            Stepper(HarborLocalization.text("Outline thickness %@",
                                            style.outlineThickness), value: $style.outlineThickness, in: 0...12)
            Picker(HarborLocalization.text("Subtitle outline color"), selection: $style.outline) {
                ForEach(SubtitleStyle.SurfaceColor.allCases, id: \.self) { color in
                    Text(HarborLocalization.text(color.rawValue)).tag(color)
                }
            }
        }
        Toggle(HarborLocalization.text("Subtitle shadow"), isOn: $style.shadowEnabled)
    }
}

struct SubtitleStylePreview: View {
    let scale: Double
    let position: Double
    let textColor: SubtitleTextColor
    let style: SubtitleStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(HarborLocalization.text("Subtitle preview")).font(.caption).foregroundStyle(.secondary)
            Text(HarborLocalization.text("Harbor subtitle sample"))
                .font(.system(size: 17 * scale / 100, weight: style.bold ? .bold : .regular))
                .foregroundStyle(textColor == .white ? Color.white : .yellow)
                .multilineTextAlignment(.center)
                .shadow(color: style.outlineEnabled ? color(style.outline) : .clear, radius: CGFloat(style.outlineThickness) / 4)
                .shadow(color: style.shadowEnabled ? .black : .clear, radius: 3, x: 1, y: 2)
                .padding(4)
                .background(color(style.background).opacity(style.backgroundOpacity))
                .padding(.bottom, position / 12)
                .frame(maxWidth: .infinity, minHeight: 90, alignment: .bottom)
                .padding(8)
                .background(Color(white: 0.22), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            Text(HarborLocalization.text("Preview is approximate. Styled ASS and SSA subtitles can retain their own appearance."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func color(_ value: SubtitleStyle.SurfaceColor) -> Color {
        value == .black ? .black : .white
    }
}
