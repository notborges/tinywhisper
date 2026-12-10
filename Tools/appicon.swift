// Draws the app icon and writes Resources/AppIcon.icns: `make icon`.
// A paper squircle on the macOS icon grid with the notch hanging from its top edge, recording.
import AppKit
import SwiftUI

struct NotchShape: Shape {
    func path(in r: CGRect) -> Path {
        let R = r.height * 0.42, e = r.height * 0.16
        var p = Path()
        p.move(to: CGPoint(x: r.minX - e, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + e), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - R))
        p.addQuadCurve(to: CGPoint(x: r.minX + R, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - R, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - R), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + e))
        p.addQuadCurve(to: CGPoint(x: r.maxX + e, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct Icon: View {
    var body: some View {
        let body: CGFloat = 824
        let squircle = RoundedRectangle(cornerRadius: body * 0.2237, style: .continuous)
        ZStack(alignment: .top) {
            squircle.fill(LinearGradient(colors: [Color(white: 0.975), Color(white: 0.86)], startPoint: .top, endPoint: .bottom))
            ZStack {
                NotchShape().fill(Color(white: 0.035))
                HStack(spacing: 30) {
                    Circle().fill(Color(red: 1, green: 0.27, blue: 0.23)).frame(width: 46, height: 46).padding(.trailing, 14)
                    ForEach([0.35, 0.8, 0.55, 1.0, 0.45], id: \.self) { h in
                        Capsule().fill(.white).frame(width: 30, height: 150 * h)
                    }
                }
            }
            .frame(width: 600, height: 280)
        }
        .frame(width: body, height: body)
        .clipShape(squircle)
        .overlay(squircle.strokeBorder(.white.opacity(0.5), lineWidth: 2))
        .shadow(color: .black.opacity(0.3), radius: 18, y: 12)
        .frame(width: 1024, height: 1024)
    }
}

MainActor.assumeIsolated {
    let set = URL(fileURLWithPath: CommandLine.arguments[1])
    try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
        let r = ImageRenderer(content: Icon().scaleEffect(CGFloat(points * scale) / 1024).frame(width: CGFloat(points * scale), height: CGFloat(points * scale)))
        r.scale = 1
        guard let cg = r.cgImage else { fatalError("render failed") }
        let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try! png.write(to: set.appendingPathComponent(name))
    }
}
