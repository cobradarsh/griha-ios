import SwiftUI
import VisionKit

/// Full-screen flow: camera (live edge detection) or photos (edges found, corners adjustable) -> bill details.
struct ScanFlowView: View {
    let request: ScanRequest
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    enum Step {
        case camera
        case crop([UIImage], Int, [UIImage])
        case editor([UIImage])
    }
    @State private var step: Step

    init(request: ScanRequest) {
        self.request = request
        switch request.source {
        case .camera: _step = State(initialValue: .camera)
        case .photos(let imgs): _step = State(initialValue: imgs.isEmpty ? .editor([]) : .crop(imgs, 0, []))
        case .images(let imgs): _step = State(initialValue: .editor(imgs))
        case .manual: _step = State(initialValue: .editor([]))
        }
    }

    var body: some View {
        Group {
            switch step {
            case .camera:
                if VNDocumentCameraViewController.isSupported {
                    DocumentCamera(onScan: { pages in step = .editor(pages) }, onCancel: { dismiss() })
                        .ignoresSafeArea()
                } else {
                    NoCamera(onClose: { dismiss() })
                }
            case .crop(let imgs, let i, let done):
                EdgeCropView(image: imgs[i], index: i, count: imgs.count,
                             onUse: { page in
                                 let pages = done + [page]
                                 step = i + 1 < imgs.count ? .crop(imgs, i + 1, pages) : .editor(pages)
                             },
                             onCancel: { dismiss() })
                    .id(i)
            case .editor(let pages):
                BillEditorView(mode: .new(pages: pages, preset: request.preset, lockCategory: request.lockCategory),
                               onClose: { dismiss() })
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct NoCamera: View {
    let onClose: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Glyph(symbol: "camera.fill", size: 72)
            Text("No camera here").font(Theme.num(22, .bold)).foregroundStyle(Theme.text)
            Text("Pick the bill from Photos instead: Griha finds its edges there too.")
                .multilineTextAlignment(.center).foregroundStyle(Theme.dim)
            Spacer()
            GoldButton(title: "Close", action: onClose)
        }
        .padding(24)
        .background(Theme.bg.ignoresSafeArea())
    }
}

/// Apple's document camera: finds the page edges live, captures when steady, returns flattened pages.
struct DocumentCamera: UIViewControllerRepresentable {
    var onScan: ([UIImage]) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentCamera
        init(_ p: DocumentCamera) { parent = p }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            var pages: [UIImage] = []
            for i in 0..<scan.pageCount { pages.append(ImageTools.normalized(scan.imageOfPage(at: i), maxSide: 2600)) }
            parent.onScan(pages)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.onCancel() }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.onCancel()
        }
    }
}

/// A photo with the bill's edges found automatically; drag any corner (with a magnifier) to correct it.
struct EdgeCropView: View {
    let index: Int
    let count: Int
    var onUse: (UIImage) -> Void
    var onCancel: () -> Void

    @State private var image: UIImage
    @State private var quad: Quad
    @State private var detecting = true
    @State private var found = false
    @State private var filter: ScanFilter = .clean
    @State private var active: Int? = nil
    @State private var working = false

    init(image: UIImage, index: Int, count: Int, onUse: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
        self.index = index
        self.count = count
        self.onUse = onUse
        self.onCancel = onCancel
        _image = State(initialValue: image)
        _quad = State(initialValue: Quad.full(image.size, inset: 0.08))
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button("Cancel", action: onCancel).foregroundStyle(Theme.gold)
                Spacer()
                Text(count > 1 ? "Page \(index + 1) of \(count)" : "Adjust the edges")
                    .font(Theme.num(16)).foregroundStyle(Theme.text)
                Spacer()
                Button { rotate() } label: { Image(systemName: "rotate.right") }.foregroundStyle(Theme.gold)
            }
            .padding(.horizontal, 20)

            GeometryReader { geo in
                canvas(geo.size)
            }
            .padding(.horizontal, 14)

            status

            HStack(spacing: 8) {
                ForEach(ScanFilter.allCases) { f in
                    Chip(label: f.title, selected: filter == f) { filter = f }
                }
                Spacer()
                Button { Task { await detect() } } label: {
                    Image(systemName: "viewfinder").font(.system(size: 17, weight: .semibold))
                        .frame(width: 40, height: 40).background(Circle().fill(Theme.raised))
                }
                .foregroundStyle(Theme.gold)
                Button { quad = Quad.full(image.size) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40).background(Circle().fill(Theme.raised))
                }
                .foregroundStyle(Theme.gold)
            }
            .padding(.horizontal, 20)

            GoldButton(title: index + 1 < count ? "Use page, next" : "Use this page", symbol: "checkmark", busy: working) { use() }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
        .padding(.top, 12)
        .background(Theme.bg.ignoresSafeArea())
        .task { await detect() }
    }

    private var status: some View {
        HStack(spacing: 8) {
            if detecting {
                ProgressView().tint(Theme.gold)
                Text("Finding the edges…")
            } else if found {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                Text("Edges found. Drag a corner to adjust.")
            } else {
                Image(systemName: "hand.draw.fill").foregroundStyle(Theme.amber)
                Text("No clear edges. Drag the corners onto the bill.")
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(Theme.dim)
    }

    private func fit(_ size: CGSize, in box: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let s = min(box.width / size.width, box.height / size.height)
        let w = size.width * s, h = size.height * s
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }

    @ViewBuilder
    private func canvas(_ box: CGSize) -> some View {
        let r = fit(image.size, in: box)
        let s = image.size.width > 0 ? r.width / image.size.width : 1
        let pts = quad.points.map { CGPoint(x: r.minX + $0.x * s, y: r.minY + $0.y * s) }
        ZStack(alignment: .topLeading) {
            Image(uiImage: image)
                .resizable()
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX, y: r.minY)
            QuadShape(points: pts).fill(Theme.gold.opacity(0.13))
            QuadShape(points: pts).stroke(Theme.gold, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .fill(Theme.gold.opacity(active == i ? 0.45 : 0.2))
                    .overlay(Circle().stroke(Theme.gold, lineWidth: 2.5))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle().inset(by: -14))
                    .position(pts[i])
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("crop"))
                            .onChanged { v in
                                active = i
                                let x = min(max(0, (v.location.x - r.minX) / s), image.size.width)
                                let y = min(max(0, (v.location.y - r.minY) / s), image.size.height)
                                quad[i] = CGPoint(x: x, y: y)
                            }
                            .onEnded { _ in active = nil }
                    )
            }
            if let i = active {
                loupe(at: quad[i], scale: s, view: pts[i], box: box)
            }
        }
        .frame(width: box.width, height: box.height)
        .coordinateSpace(name: "crop")
    }

    private func loupe(at p: CGPoint, scale s: CGFloat, view v: CGPoint, box: CGSize) -> some View {
        let d: CGFloat = 116
        let z = s * 2.6
        return ZStack {
            Image(uiImage: image)
                .resizable()
                .frame(width: image.size.width * z, height: image.size.height * z)
                .offset(x: d / 2 - p.x * z, y: d / 2 - p.y * z)
                .frame(width: d, height: d, alignment: .topLeading)
                .clipped()
            Rectangle().fill(Theme.gold).frame(width: 1, height: 22)
            Rectangle().fill(Theme.gold).frame(width: 22, height: 1)
        }
        .frame(width: d, height: d)
        .background(Color.black)
        .clipShape(Circle())
        .overlay(Circle().stroke(Theme.gold, lineWidth: 2))
        .position(x: v.x < box.width / 2 ? box.width - d / 2 - 6 : d / 2 + 6, y: d / 2 + 6)
        .allowsHitTesting(false)
    }

    private func detect() async {
        detecting = true
        let img = image
        let result = await Task.detached(priority: .userInitiated) { EdgeDetector.detect(img) }.value
        if let r = result {
            quad = r.quad
            found = true
        } else {
            found = false
            quad = Quad.full(img.size, inset: 0.08)
        }
        detecting = false
    }

    private func rotate() {
        image = ImageTools.rotated(image)
        Task { await detect() }
    }

    private func use() {
        working = true
        let img = image, q = quad, f = filter
        Task {
            let page = await Task.detached(priority: .userInitiated) { EdgeDetector.crop(img, quad: q, filter: f) }.value
            working = false
            onUse(page)
        }
    }
}

struct QuadShape: Shape {
    var points: [CGPoint]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard points.count == 4 else { return p }
        p.move(to: points[0])
        for pt in points.dropFirst() { p.addLine(to: pt) }
        p.closeSubpath()
        return p
    }
}
