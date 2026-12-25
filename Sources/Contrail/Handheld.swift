import SwiftUI

/// What differs between a Mac on a desk and a phone in a hand.
enum Here {
    #if os(macOS)
    static let name = "this Mac", files = "Finder", floor: CGFloat = 13, handheld = false
    #else
    static let name = "this \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")"
    static let files = "the Files app"
    /// Keeps things that float at the bottom clear of the home bar.
    static let floor: CGFloat = 24
    static let handheld = true
    #endif
}

extension View {
    /// A sheet only as tall as what's in it.
    @ViewBuilder func fitted() -> some View {
        #if os(macOS)
        self
        #else
        modifier(Fitted())
        #endif
    }
    /// Checks before something is removed. On a phone it comes up in the middle, since iOS would pin the other kind to the top of the list.
    @ViewBuilder func asks<A: View>(_ title: String, _ shown: Binding<Bool>, note: String? = nil, @ViewBuilder _ actions: () -> A) -> some View {
        #if os(macOS)
        confirmationDialog(title, isPresented: shown, actions: actions) { if let note { Text(note) } }
        #else
        alert(title, isPresented: shown) { actions(); Button("Cancel", role: .cancel) {} } message: { if let note { Text(note) } }
        #endif
    }
    /// For flight numbers and codes: no capitals at the start, no guesses at words.
    @ViewBuilder func codes() -> some View {
        #if os(macOS)
        self
        #else
        textInputAutocapitalization(.never).keyboardType(.asciiCapable).submitLabel(.go)
        #endif
    }
    /// Slide a row left to delete it.
    @ViewBuilder func slides(_ id: UUID, delete: @escaping () -> Void) -> some View {
        #if os(macOS)
        self
        #else
        modifier(Slides(id: id, delete: delete))
        #endif
    }
    /// A small tap under the finger when something settles.
    @ViewBuilder func tick<T: Equatable>(_ value: T, strong: Bool = false) -> some View {
        #if os(macOS)
        self
        #else
        sensoryFeedback(strong ? .impact(weight: .medium, intensity: 0.7) : .selection, trigger: value)
        #endif
    }
}

#if os(iOS)
private struct Fitted: ViewModifier {
    @State private var tall: CGFloat = 420
    func body(content: Content) -> some View {
        ScrollView { content.padding(.top, 8).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 } }
            .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .presentationDetents([.height(tall)]).presentationDragIndicator(.visible).presentationBackground(Ink.panel).presentationCornerRadius(30)
    }
}

/// Lets a finger move the box from anywhere on it, not only by its handle. Below the top the box moves instead of the list inside;
/// at the top the list scrolls, and pulling down past its start brings the box back down.
struct BoxPan: UIGestureRecognizerRepresentable {
    let atTop: Bool
    let moved: (CGFloat) -> Void
    /// How far it went, and how far it would coast.
    let ended: (CGFloat, CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var list: UIScrollView?
        var moving = false, from: CGFloat = 0
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view); return abs(v.y) > abs(v.x) * 1.2
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
            guard let s = o.view as? UIScrollView, o === s.panGestureRecognizer else { return false }
            if s.contentSize.width <= s.bounds.width + 1 { list = s }
            return true
        }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let p = UIPanGestureRecognizer(); p.maximumNumberOfTouches = 1; p.delegate = context.coordinator; return p
    }
    func handleUIGestureRecognizerAction(_ p: UIPanGestureRecognizer, context: Context) {
        let c = context.coordinator, y = p.translation(in: nil).y, v = p.velocity(in: nil).y
        switch p.state {
        case .began: c.moving = false; if !atTop { grab(c, y) }
        case .changed:
            if !c.moving, atTop, v > 0, c.list.map({ $0.contentOffset.y <= -$0.adjustedContentInset.top + 0.5 }) ?? true { grab(c, y) }
            if c.moving { moved(y - c.from) }
        case .ended, .cancelled, .failed:
            if c.moving { ended(y - c.from, y - c.from + v * 0.22) }
            c.moving = false; c.list = nil
        default: break
        }
    }
    /// From here the box follows the finger, and the list under it lets go.
    private func grab(_ c: Coordinator, _ y: CGFloat) {
        c.moving = true; c.from = y
        if let s = c.list { let at = s.contentOffset; s.panGestureRecognizer.isEnabled = false; s.panGestureRecognizer.isEnabled = true; s.setContentOffset(CGPoint(x: at.x, y: max(at.y, -s.adjustedContentInset.top)), animated: false) }
    }
}

/// The row that's slid open. Only one is at a time.
@MainActor @Observable private final class SlidOpen { static let shared = SlidOpen(); var id: UUID? }

private struct Slides: ViewModifier {
    let id: UUID, delete: () -> Void
    @State private var by: CGFloat = 0
    private static let width: CGFloat = 84
    func body(content: Content) -> some View {
        let open = SlidOpen.shared.id == id, x = min(0, (open ? -Self.width : 0) + by)
        content.offset(x: x < -Self.width ? -Self.width + (x + Self.width) * 0.35 : x)
            .overlay { if open { Color.clear.contentShape(.rect).padding(.trailing, Self.width).onTapGesture { settle(false) } } }
            .background(alignment: .trailing) {
                if x < 0 {
                    Button { settle(false); delete() } label: {
                        VStack(spacing: 3) { Image(systemName: "trash.fill").font(.system(size: 15, weight: .semibold)); Text("Delete").font(.system(size: 11, weight: .semibold)) }.foregroundStyle(.white).frame(width: Self.width - 14).frame(maxHeight: .infinity)
                            .background(Ink.bad, in: .rect(cornerRadius: 14, style: .continuous)).padding(.vertical, 7).padding(.trailing, 8)
                    }.buttonStyle(Press()).opacity(min(1, -x / 50)).accessibilityHidden(true)
                }
            }
            .gesture(SidePan { by = $0 } ended: { settle((open ? -Self.width : 0) + $0 < -Self.width * 0.6) })
            .accessibilityAction(named: "Delete", delete)
    }
    private func settle(_ open: Bool) { withAnimation(.spring(duration: 0.32, bounce: 0.12)) { by = 0; if open { SlidOpen.shared.id = id } else if SlidOpen.shared.id == id { SlidOpen.shared.id = nil } } }
}
/// A sideways drag that leaves up-and-down ones to the list.
private struct SidePan: UIGestureRecognizerRepresentable {
    let moved: (CGFloat) -> Void, ended: (CGFloat) -> Void
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { guard let p = g as? UIPanGestureRecognizer else { return true }; let v = p.velocity(in: p.view); return abs(v.x) > abs(v.y) * 1.4 }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer { let p = UIPanGestureRecognizer(); p.maximumNumberOfTouches = 1; p.delegate = context.coordinator; return p }
    func handleUIGestureRecognizerAction(_ p: UIPanGestureRecognizer, context: Context) {
        let x = p.translation(in: nil).x
        switch p.state { case .changed: moved(x); case .ended, .cancelled, .failed: ended(x + p.velocity(in: nil).x * 0.15); default: break }
    }
}
#endif
