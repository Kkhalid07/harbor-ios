import SwiftUI
import UIKit

enum HarborTypography {
    static let preferenceKey = "harbor.appearance.fontPostScriptName"

    enum Role {
        case body, section, page, cinematic, control
    }

    static func usableName(_ name: String) -> String? {
        guard !name.isEmpty, let font = UIFont(name: name, size: 17) else { return nil }
        return font.fontName
    }

    static func font(for role: Role, name: String?) -> Font {
        let size: CGFloat
        let style: Font.TextStyle
        let fallback: Font
        switch role {
        case .body:
            (size, style, fallback) = (17, .body, .system(.body))
        case .section:
            (size, style, fallback) = (20, .title3, .system(.title3).weight(.bold))
        case .page:
            (size, style, fallback) = (34, .largeTitle, .system(.largeTitle).weight(.bold))
        case .cinematic:
            (size, style, fallback) = (34, .largeTitle, .system(.largeTitle, design: .serif).weight(.bold))
        case .control:
            (size, style, fallback) = (17, .body, .system(.body).weight(.medium))
        }
        guard let name else { return fallback }
        let selected = Font.custom(name, size: size, relativeTo: style)
        switch role {
        case .body: return selected
        case .control: return selected.weight(.medium)
        case .section, .page, .cinematic: return selected.weight(.bold)
        }
    }
}

private struct HarborFontNameKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    var harborFontName: String? {
        get { self[HarborFontNameKey.self] }
        set { self[HarborFontNameKey.self] = newValue }
    }
}

private struct HarborFont: ViewModifier {
    let role: HarborTypography.Role
    @Environment(\.harborFontName) private var name

    func body(content: Content) -> some View {
        content.font(HarborTypography.font(for: role, name: name))
    }
}

extension View {
    func harborFont(_ role: HarborTypography.Role) -> some View {
        modifier(HarborFont(role: role))
    }
}

struct HarborInstalledFontPicker: UIViewControllerRepresentable {
    let picked: (String?) -> Void

    func makeUIViewController(context: Context) -> UIFontPickerViewController {
        let configuration = UIFontPickerViewController.Configuration()
        let picker = UIFontPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIFontPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(picked: picked) }

    final class Coordinator: NSObject, UIFontPickerViewControllerDelegate {
        let picked: (String?) -> Void

        init(picked: @escaping (String?) -> Void) { self.picked = picked }

        func fontPickerViewControllerDidPickFont(_ controller: UIFontPickerViewController) {
            guard let descriptor = controller.selectedFontDescriptor else {
                picked(nil)
                return
            }
            let font = UIFont(descriptor: descriptor, size: 17)
            picked(HarborTypography.usableName(font.fontName))
        }

        func fontPickerViewControllerDidCancel(_ controller: UIFontPickerViewController) {
            picked(nil)
        }
    }
}