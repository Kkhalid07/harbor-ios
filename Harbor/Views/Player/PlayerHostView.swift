import SwiftUI
import UIKit

struct PlayerHostView<Engine: PlaybackEngine>: UIViewRepresentable {
    let controller: Engine
    let onSurfaceAttached: () -> Void

    final class RenderView: UIView {
        weak var controller: Engine?
        var onSurfaceAttached: (() -> Void)?
        private var scheduled = false

        private func signalWhenReady() {
            guard !scheduled, onSurfaceAttached != nil, window != nil,
                  bounds.width > 0, bounds.height > 0 else { return }
            scheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scheduled = false
                guard self.window != nil, self.bounds.width > 0, self.bounds.height > 0 else { return }
                let attached = self.onSurfaceAttached
                self.onSurfaceAttached = nil
                attached?()
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            signalWhenReady()
            controller?.refreshSurfaceState()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            signalWhenReady()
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
        view.onSurfaceAttached = onSurfaceAttached
        controller.attach(drawable: view)
        return view
    }

    func updateUIView(_ uiView: RenderView, context: Context) {
        controller.refreshSurfaceState()
    }

    static func dismantleUIView(_ uiView: RenderView, coordinator: ()) {
        uiView.onSurfaceAttached = nil
        uiView.controller?.detach(drawable: uiView)
    }
}
