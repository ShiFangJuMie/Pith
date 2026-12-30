import AppKit
import SwiftUI

struct ComparisonSubject: Identifiable, Equatable {
    let id: String
    let title: String
    let format: String
    let beforeURL: URL?
    let afterURL: URL
    let originalSize: UInt64
    let newSize: UInt64
    let savedBytes: UInt64
    let savedPercent: Double
    let durationMs: UInt64
    let canRestore: Bool
    let revision: Int
}

/// Full-stage Pixelcut / Squoosh style draggable Before vs After split-curtain comparison theater.
struct ComparisonTheaterView: View {
    let subject: ComparisonSubject
    let onClose: () -> Void
    let onCopyImage: (URL) -> Void
    let onReveal: (URL) -> Void
    let onRestore: () -> Void

    @State private var splitRatio: CGFloat = 0.5
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureBaseZoom: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var dragStartPan: CGSize = .zero
    @State private var isDraggingSplit: Bool = false
    @State private var beforeImage: NSImage?
    @State private var afterImage: NSImage?
    @State private var hasDistinctBeforeImage: Bool = false
    @State private var techMeta = ImageTechnicalMetadata()

    var body: some View {
        VStack(spacing: 0) {
            topHeaderBar

            ZStack {
                comparisonStage
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: "\(subject.afterURL.path)#\(subject.revision)") {
            loadComparisonAssets()
        }
        .onExitCommand(perform: onClose)
    }

    private func loadComparisonAssets() {
        afterImage = NSImage(contentsOf: subject.afterURL)
        if let bURL = subject.beforeURL,
           bURL.path != subject.afterURL.path,
           FileManager.default.fileExists(atPath: bURL.path),
           let loadedBefore = NSImage(contentsOf: bURL) {
            beforeImage = loadedBefore
            hasDistinctBeforeImage = true
        } else {
            beforeImage = nil
            hasDistinctBeforeImage = false
        }
        techMeta = ImageTechnicalMetadata.inspect(url: subject.afterURL)
        splitRatio = 0.5
        zoomScale = 1.0
        gestureBaseZoom = 1.0
        panOffset = .zero
        dragStartPan = .zero
    }

    // MARK: - Header Bar

    private var topHeaderBar: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                    Text(L10n.tr("inspector.back_to_list"))
                        .font(.system(size: 13, weight: .medium))
                }
            }
            .buttonStyle(.glass)
            .keyboardShortcut(.cancelAction)

            VStack(alignment: .leading, spacing: 1) {
                Text(subject.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 6) {
                    Text(
                        techMeta.isWideGamutP3
                            ? techMeta.dimensionsText
                            : "\(techMeta.dimensionsText) · \(techMeta.profileDisplay)"
                    )
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                    if techMeta.isWideGamutP3 {
                        Text("Display P3")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color(nsColor: .systemGreen))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color(nsColor: .systemGreen).opacity(0.15)))
                            .fixedSize()
                    }
                }
            }

            Spacer()

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text("\(PithFormatters.bytes(subject.originalSize)) → \(PithFormatters.bytes(subject.newSize))")
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)

                    if subject.savedBytes > 0 {
                        Text("-\(PithFormatters.percent(subject.savedPercent))")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color(nsColor: .systemGreen))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.primary.opacity(0.05)))
                .fixedSize()

                if subject.canRestore {
                    Button(action: onRestore) {
                        Label(L10n.tr("action.restore_original"), systemImage: "arrow.uturn.backward")
                            .fixedSize()
                    }
                    .buttonStyle(.glass)
                }

                Button {
                    onReveal(subject.afterURL)
                } label: {
                    Label(L10n.tr("action.finder"), systemImage: "folder")
                        .fixedSize()
                }
                .buttonStyle(.glass)

                Button {
                    onCopyImage(subject.afterURL)
                } label: {
                    Label(L10n.tr("action.copy_image"), systemImage: "doc.on.doc")
                        .fixedSize()
                }
                .buttonStyle(.glassProminent)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: - Pixelcut-Style Split-Curtain Canvas

    private var comparisonStage: some View {
        GeometryReader { geo in
            let stageSize = geo.size
            let splitX = max(2, min(stageSize.width - 2, stageSize.width * splitRatio))
            let interp: Image.Interpolation = zoomScale >= 3.5 ? .none : .high

            ZStack {
                // Interactive Canvas Layer (receives scrub/pan/pinch gestures without stealing zoom button clicks)
                ZStack {
                    StageCheckerboardBackdrop()

                    if let afterImage {
                        // Right / Full Base Layer: Compressed ("压缩后")
                        Image(nsImage: afterImage)
                            .resizable()
                            .interpolation(interp)
                            .scaledToFit()
                            .scaleEffect(zoomScale)
                            .offset(panOffset)
                            .frame(width: stageSize.width, height: stageSize.height)
                            .clipped()

                        // Left Masked Curtain Layer: Original ("压缩前") — only rendered when original image is available
                        if hasDistinctBeforeImage, let beforeImage {
                            Image(nsImage: beforeImage)
                                .resizable()
                                .interpolation(interp)
                                .scaledToFit()
                                .scaleEffect(zoomScale)
                                .offset(panOffset)
                                .frame(width: stageSize.width, height: stageSize.height)
                                .clipped()
                                .mask(alignment: .leading) {
                                    Rectangle()
                                        .frame(width: splitX, height: stageSize.height)
                                }
                        }
                    } else {
                        ProgressView()
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named("ComparisonStage"))
                        .onChanged { val in
                            if hasDistinctBeforeImage && zoomScale <= 1.01 {
                                isDraggingSplit = true
                                splitRatio = max(0.01, min(0.99, val.location.x / max(1, stageSize.width)))
                            } else if zoomScale > 1.01 {
                                panOffset = CGSize(
                                    width: dragStartPan.width + val.translation.width,
                                    height: dragStartPan.height + val.translation.height
                                )
                            }
                        }
                        .onEnded { _ in
                            isDraggingSplit = false
                            dragStartPan = panOffset
                        }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { factor in
                            let next = max(1.0, min(8.0, gestureBaseZoom * factor))
                            zoomScale = next
                            if next <= 1.01 {
                                panOffset = .zero
                                dragStartPan = .zero
                            }
                        }
                        .onEnded { _ in
                            gestureBaseZoom = zoomScale
                        }
                )

                // Draggable Vertical Divider Line + Circular Opposing-Arrows Handle (when distinct original is available)
                if afterImage != nil && hasDistinctBeforeImage {
                    ZStack {
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 2, height: stageSize.height)
                            .shadow(color: .black.opacity(0.38), radius: 4, x: 0, y: 0)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 38, height: 38)
                            .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 2)
                            .overlay(
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.left")
                                    Image(systemName: "chevron.right")
                                }
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.black.opacity(0.82))
                            )
                            .scaleEffect(isDraggingSplit ? 1.08 : 1.0)
                            .animation(.spring(response: 0.2, dampingFraction: 0.75), value: isDraggingSplit)
                    }
                    .frame(width: 48, height: stageSize.height)
                    .contentShape(Rectangle())
                    .position(x: splitX, y: stageSize.height * 0.5)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("ComparisonStage"))
                            .onChanged { val in
                                isDraggingSplit = true
                                splitRatio = max(0.01, min(0.99, val.location.x / max(1, stageSize.width)))
                            }
                            .onEnded { _ in
                                isDraggingSplit = false
                            }
                    )
                }

                // Floating Corner Badges ("压缩前" vs "压缩后") & Bottom Zoom Pill Bar (above canvas gesture layer)
                VStack {
                    HStack {
                        if hasDistinctBeforeImage {
                            ComparisonCornerBadge(
                                title: L10n.tr("inspector.before"),
                                detail: PithFormatters.bytes(subject.originalSize),
                                accentGreen: false
                            )
                            .opacity(splitRatio > 0.12 ? 1.0 : 0.25)
                        } else {
                            ComparisonCornerBadge(
                                title: L10n.tr("inspector.original_missing_title"),
                                detail: L10n.tr("inspector.original_missing_detail"),
                                accentGreen: false
                            )
                        }

                        Spacer()

                        ComparisonCornerBadge(
                            title: L10n.tr("inspector.after"),
                            detail: subject.savedBytes > 0
                                ? "\(PithFormatters.bytes(subject.newSize)) (-\(PithFormatters.percent(subject.savedPercent)))"
                                : PithFormatters.bytes(subject.newSize),
                            accentGreen: subject.savedBytes > 0
                        )
                        .opacity(!hasDistinctBeforeImage || splitRatio < 0.88 ? 1.0 : 0.25)
                    }
                    .padding(14)
                    .allowsHitTesting(false)

                    Spacer()

                    zoomControlBar
                        .padding(.bottom, 14)
                }
            }
            .coordinateSpace(name: "ComparisonStage")
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
        )
    }

    private var zoomControlBar: some View {
        let hintText: String = {
            if !hasDistinctBeforeImage {
                return zoomScale > 1.01 ? L10n.tr("inspector.hint_pan_only") : L10n.tr("inspector.hint_zoom_only")
            }
            return zoomScale > 1.01 ? L10n.tr("inspector.hint_pan_and_split") : L10n.tr("inspector.hint_drag_split")
        }()

        return HStack(spacing: 6) {
            Text(hintText)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 8)
                .padding(.trailing, 4)

            ForEach([(1.0, "1×"), (2.0, "2×"), (4.0, "4×")], id: \.0) { scale, label in
                let isSelected = abs(zoomScale - scale) < 0.15
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        zoomScale = scale
                        gestureBaseZoom = scale
                        if scale == 1.0 {
                            panOffset = .zero
                            dragStartPan = .zero
                        }
                    }
                } label: {
                    Text(label)
                        .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                        )
                }
                .buttonStyle(.plain)
            }

            if zoomScale > 1.01 || panOffset != .zero {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        zoomScale = 1.0
                        gestureBaseZoom = 1.0
                        panOffset = .zero
                        dragStartPan = .zero
                        splitRatio = 0.5
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .help(L10n.tr("inspector.reset_zoom.help"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
    }
}

private struct ComparisonCornerBadge: View {
    let title: String
    let detail: String
    let accentGreen: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.white)

            Text(detail)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(accentGreen ? Color(red: 0.35, green: 0.96, blue: 0.62) : Color.white.opacity(0.85))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.68))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
        )
    }
}

private struct StageCheckerboardBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 14
            let light = Color.primary.opacity(0.025)
            let dark = Color.primary.opacity(0.065)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(light))

            let cols = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            var path = Path()
            for r in 0..<rows {
                for c in 0..<cols where (r + c).isMultiple(of: 2) {
                    path.addRect(CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell))
                }
            }
            ctx.fill(path, with: .color(dark))
        }
    }
}
