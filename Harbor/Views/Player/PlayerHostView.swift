import SwiftUI
import UIKit

struct PlayerHostView: UIViewRepresentable {
    let controller: VLCPlayerController

    final class RenderView: UIView {
        weak var controller: VLCPlayerController?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            controller?.refreshSurfaceState()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            controller?.refreshSurfaceState()
        }

        override func didAddSubview(_ subview: UIView) {
            super.didAddSubview(subview)
            controller?.refreshSurfaceState()
        }
    }

    func makeUIView(context: Context) -> RenderView {
        let view = RenderView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.controller = controller
        controller.attach(drawable: view)
        return view
    }

    func updateUIView(_ uiView: RenderView, context: Context) {
        controller.refreshSurfaceState()
    }

    static func dismantleUIView(_ uiView: RenderView, coordinator: ()) {
        uiView.controller?.detach(drawable: uiView)
    }
}
