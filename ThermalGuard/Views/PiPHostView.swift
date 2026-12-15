import AVFoundation
import SwiftUI
import UIKit

final class SampleBufferContainerView: UIView {
    weak var displayLayer: AVSampleBufferDisplayLayer?

    override func layoutSubviews() {
        super.layoutSubviews()
        displayLayer?.frame = bounds
    }
}

struct PiPHostView: UIViewRepresentable {
    @ObservedObject var pipService: PiPOverlayService

    func makeUIView(context: Context) -> SampleBufferContainerView {
        let view = SampleBufferContainerView()
        view.backgroundColor = .clear
        let layer = pipService.displayLayer
        if layer.superlayer !== view.layer {
            layer.removeFromSuperlayer()
            view.layer.addSublayer(layer)
        }
        view.displayLayer = layer
        layer.frame = view.bounds
        pipService.setupPiPIfNeeded()
        return view
    }

    func updateUIView(_ uiView: SampleBufferContainerView, context: Context) {
        let layer = pipService.displayLayer
        if layer.superlayer !== uiView.layer {
            layer.removeFromSuperlayer()
            uiView.layer.addSublayer(layer)
        }
        uiView.displayLayer = layer
        layer.frame = uiView.bounds
    }
}
