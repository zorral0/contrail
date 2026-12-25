import SwiftUI

/// The app icon: an airliner climbing out of a clear sky, trailing its contrail.
struct AppIcon: View {
    /// Edge to edge, for iPhones, which cut the corners themselves.
    var full = false
    var body: some View { if full { art.scaleEffect(1024.0 / 824).frame(width: 1024, height: 1024).clipped() } else { art.clipShape(.rect(cornerRadius: 185, style: .continuous)).shadow(color: .black.opacity(0.3), radius: 18, y: 10).frame(width: 1024, height: 1024) } }
    private var art: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x0B4FB8), Color(hex: 0x2E8DF0), Color(hex: 0x9AD2FB)], startPoint: .top, endPoint: .bottom)
            ZStack {
                ForEach([-1.0, 1], id: \.self) { side in
                    UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16).fill(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 34, height: 620).offset(x: side * 112, y: 330)
                }
                if let i = Art.image("Icon") { i.resizable().aspectRatio(contentMode: .fit).frame(width: 640, height: 640).shadow(color: Color(hex: 0x06306E).opacity(0.45), radius: 22, x: 10, y: 26) }
            }.rotationEffect(.degrees(42)).offset(x: 70, y: -70)
        }.frame(width: 824, height: 824).clipped()
    }

    /// `Contrail --export-icon <png>` writes the icon and quits; run.sh uses it when it builds the app.
    @MainActor static func exportIfAsked() {
        #if os(macOS)
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--export-icon"), i + 1 < a.count else { return }
        let r = ImageRenderer(content: AppIcon(full: a.contains("--full")))
        guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { exit(1) }
        do { try png.write(to: URL(fileURLWithPath: a[i + 1])); exit(0) } catch { exit(1) }
        #endif
    }
}
