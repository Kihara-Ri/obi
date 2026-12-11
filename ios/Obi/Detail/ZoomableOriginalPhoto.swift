// 复用 UIScrollView 的直接操作缩放，对照 web/src/components/ui/Lightbox.tsx 与 lightboxZoom.ts。
import SwiftUI

struct ZoomableOriginalPhoto: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> PhotoScrollView { PhotoScrollView() }
    func updateUIView(_ view: PhotoScrollView, context: Context) { view.setImage(image) }
}

final class PhotoScrollView: UIScrollView, UIScrollViewDelegate {
    private let picture = UIImageView()
    private var fittedBounds = CGSize.zero

    init() {
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 4
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        panGestureRecognizer.isEnabled = false
        picture.contentMode = .scaleAspectFit
        addSubview(picture)
        isAccessibilityElement = true
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func setImage(_ image: UIImage) {
        guard picture.image !== image else { return }
        picture.image = image
        fittedBounds = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if fittedBounds != bounds.size, bounds.width > 0, bounds.height > 0 {
            fittedBounds = bounds.size
            setZoomScale(1, animated: false)
            picture.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }
        centerPhoto()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        panGestureRecognizer.isEnabled = zoomScale > minimumZoomScale + 0.01
        centerPhoto()
    }

    private func centerPhoto() {
        picture.center = CGPoint(x: max(bounds.width, contentSize.width) / 2,
                                 y: max(bounds.height, contentSize.height) / 2)
    }
}
