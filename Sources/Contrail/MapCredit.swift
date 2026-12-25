#if os(macOS)
import MapKit
import SwiftUI

/// Keeps Apple's map credit small and in a corner of the window. MapKit would otherwise set it just above whatever covers the map,
/// which is often the middle of the screen. It stays visible and its link still works, as Apple asks.
struct MapCredit: NSViewRepresentable {
    /// The bottom corner is covered in narrow windows, where the credit goes to the top right instead.
    let bottom: Bool
    func makeNSView(context: Context) -> Pin { Pin() }
    func updateNSView(_ v: Pin, context: Context) { v.bottom = bottom; v.place() }

    final class Pin: NSView {
        var bottom = true
        private static let scale: CGFloat = 0.78
        private weak var map: MKMapView?
        private var parts: [(view: NSView, size: NSSize)] = [], placing = false
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self); parts = []; map = nil
            if window != nil { look(20) }
        }
        /// The map is built a moment after this view.
        private func look(_ tries: Int) {
            func find(_ v: NSView) -> MKMapView? { v as? MKMapView ?? v.subviews.lazy.compactMap(find).first }
            func labels(_ v: NSView) -> [NSView] { v.subviews.flatMap { s in ["MKAppleLogoLabel", "MKAttributionLabel"].contains(String(describing: type(of: s))) ? [s] : labels(s) } }
            if let m = window?.contentView.flatMap(find) {
                let l = labels(m).sorted { $0.frame.minX < $1.frame.minX }
                if l.count == 2, l.allSatisfy({ $0.frame.width > 1 }) {
                    map = m; parts = l.map { ($0, $0.frame.size) }
                    for v in l + [m] { v.postsFrameChangedNotifications = true; NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.frameDidChangeNotification, object: v) }
                    return place()
                }
            }
            if tries > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in if self?.window != nil, self?.map == nil { self?.look(tries - 1) } } }
        }
        @objc private func moved() { place() }
        func place() {
            guard let map, !placing else { return }
            placing = true; defer { placing = false }
            let k = Self.scale, gap: CGFloat = 5, wide = parts.reduce(gap) { $0 + $1.size.width * k }
            var x = bottom ? 14 : map.bounds.width - wide - 14
            let middle = bottom ? map.bounds.height - 14 : 16
            for (v, size) in parts {
                guard let s = v.superview else { continue }
                let w = size.width * k, h = size.height * k, y = s.isFlipped ? middle - h / 2 : s.bounds.height - middle - h / 2
                let f = s.convert(NSRect(x: x, y: y, width: w, height: h), from: s === map ? s : map)
                let at = s === map ? NSRect(x: x, y: y, width: w, height: h) : f
                if v.frame != at { v.frame = at }
                if v.bounds.size != size { v.setBoundsSize(size) }
                x += w + gap
            }
        }
    }
}
#endif
