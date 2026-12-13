import SwiftUI
import UIKit

struct PlayerHostView: UIViewRepresentable {
    let controller: VLCPlayerController

    final class RenderView: UIView {
        weak var controller: VLCPlayerController?
    }

    func makeUIView(context: Context) -> RenderView {
        let view = RenderView()
        view.backgroundColor = .black
        view.controller = controller
        controller.attach(drawable: view)
        return view
    }

    func updateUIView(_ uiView: RenderView, context: Context) {}

    static func dismantleUIView(_ uiView: RenderView, coordinator: ()) {
        uiView.controller?.detach(drawable: uiView)
    }
}
