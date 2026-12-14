import OSLog
import SwiftUI
import UIKit

@MainActor
enum HarborOrientation {
    private static let diagnostics = Logger(subsystem: "site.harbor.ios", category: "orientation")
    private static let players = NSMapTable<UIWindowScene, NSUUID>.weakToStrongObjects()

    static func mask(isPhone: Bool, showingVideo: Bool) -> UIInterfaceOrientationMask {
        guard isPhone else { return .all }
        return showingVideo ? .landscape : .portrait
    }

    static func supported(for scene: UIWindowScene?) -> UIInterfaceOrientationMask {
        let idiom = scene?.traitCollection.userInterfaceIdiom ?? UIDevice.current.userInterfaceIdiom
        let hasPlayer = scene.flatMap { players.object(forKey: $0) } != nil
        return mask(isPhone: idiom == .phone, showingVideo: hasPlayer)
    }

    static func beginVideo(in scene: UIWindowScene, owner: UUID) {
        guard scene.traitCollection.userInterfaceIdiom == .phone else { return }
        let token = owner as NSUUID
        guard players.object(forKey: scene) != token else { return }
        players.setObject(token, forKey: scene)
        requestCurrentPolicy(in: scene)
    }

    static func endVideo(in scene: UIWindowScene, owner: UUID) {
        guard players.object(forKey: scene) == (owner as NSUUID) else { return }
        players.removeObject(forKey: scene)
        requestCurrentPolicy(in: scene)
    }

    static func requestCurrentPolicy(in scene: UIWindowScene) {
        guard scene.traitCollection.userInterfaceIdiom == .phone,
              scene.activationState == .foregroundActive else { return }
        let requested = supported(for: scene)
        Task { @MainActor [weak scene] in
            guard let scene, supported(for: scene) == requested else { return }
            apply(requested, to: scene)
        }
    }

    private static func apply(_ mask: UIInterfaceOrientationMask, to scene: UIWindowScene) {
        guard scene.activationState == .foregroundActive, supported(for: scene) == mask else { return }
        var transition: (any UIViewControllerTransitionCoordinator)?
        for window in scene.windows where window.isKeyWindow {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                transition = current.transitionCoordinator ?? transition
                controller = current.presentedViewController
            }
        }

        if let transition, transition.animate(alongsideTransition: nil, completion: { [weak scene] _ in
            Task { @MainActor in
                if let scene { updateGeometry(mask, in: scene) }
            }
        }) { return }
        updateGeometry(mask, in: scene)
    }

    private static func updateGeometry(_ mask: UIInterfaceOrientationMask, in scene: UIWindowScene) {
        guard scene.activationState == .foregroundActive, supported(for: scene) == mask else { return }
        let orientation = scene.interfaceOrientation
        if (mask == .portrait && orientation == .portrait) || (mask == .landscape && orientation.isLandscape) {
            return
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            diagnostics.info("Geometry request declined, code \((error as NSError).code, privacy: .public)")
        }
    }
}

struct HarborVideoOrientation: UIViewRepresentable {
    let active: Bool

    func makeUIView(context: Context) -> Attachment {
        let view = Attachment(frame: .zero)
        view.isUserInteractionEnabled = false
        view.wantsLandscape = active
        return view
    }

    func updateUIView(_ view: Attachment, context: Context) {
        view.wantsLandscape = active
    }

    static func dismantleUIView(_ view: Attachment, coordinator: ()) {
        view.wantsLandscape = false
    }

    final class Attachment: UIView {
        private let owner = UUID()
        private weak var registeredScene: UIWindowScene?
        var wantsLandscape = false {
            didSet { if wantsLandscape != oldValue { updateRegistration() } }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updateRegistration()
        }

        private func updateRegistration() {
            let scene = wantsLandscape ? window?.windowScene : nil
            guard scene !== registeredScene else { return }
            if let registeredScene { HarborOrientation.endVideo(in: registeredScene, owner: owner) }
            registeredScene = scene
            if let scene { HarborOrientation.beginVideo(in: scene, owner: owner) }
        }
    }
}
