import AppKit
import FlatpageCore
import SwiftUI

/// Native AppKit freehand ink canvas supporting mouse, trackpad, and pressure-sensitive pen tablets.
private final class InkDrawingNSView: NSView {
    var template: PaperPageTemplate = .dotGrid { didSet { needsDisplay = true } }
    var strokes: [InkStroke] = [] { didSet { needsDisplay = true } }
    var activeNib: String = "fountain"
    var activeWidth: Double = 2.4
    var isEraser: Bool = false
    var onStrokesCommitted: (([InkStroke]) -> Void)?

    private var currentStroke: InkStroke?

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if isEraser {
            eraseNear(point: p)
            return
        }
        let pressure = event.pressure > 0 ? Double(event.pressure) : 0.6
        let opacity: Double = activeNib == "highlighter" ? 0.22 : (activeNib == "pencil" ? 0.68 : 0.92)
        let width: Double = activeNib == "highlighter" ? 14.0 : activeWidth
        currentStroke = InkStroke(
            nib: activeNib,
            width: width,
            opacity: opacity,
            points: [InkPoint(x: p.x, y: p.y, pressure: pressure)]
        )
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if isEraser {
            eraseNear(point: p)
            return
        }
        let pressure = event.pressure > 0 ? Double(event.pressure) : 0.6
        currentStroke?.points.append(InkPoint(x: p.x, y: p.y, pressure: pressure))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let stroke = currentStroke, !stroke.points.isEmpty {
            strokes.append(stroke)
            currentStroke = nil
            onStrokesCommitted?(strokes)
            needsDisplay = true
        }
    }

    private func eraseNear(point: NSPoint) {
        let before = strokes.count
        strokes.removeAll { stroke in
            stroke.points.contains { hypot($0.x - point.x, $0.y - point.y) < 16 }
        }
        if strokes.count != before {
            onStrokesCommitted?(strokes)
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Warm archival paper stock
        ctx.setFillColor(NSColor(calibratedRed: 0.96, green: 0.948, blue: 0.916, alpha: 1.0).cgColor)
        ctx.fill(bounds)

        drawTemplate(in: ctx)

        for stroke in strokes {
            drawStroke(stroke, in: ctx)
        }
        if let active = currentStroke {
            drawStroke(active, in: ctx)
        }
    }

    private func drawTemplate(in ctx: CGContext) {
        ctx.saveGState()
        switch template {
        case .blank:
            break
        case .lined:
            ctx.setStrokeColor(NSColor(white: 0.15, alpha: 0.11).cgColor)
            ctx.setLineWidth(0.75)
            var y: CGFloat = 44
            while y < bounds.height {
                ctx.move(to: CGPoint(x: 32, y: y))
                ctx.addLine(to: CGPoint(x: bounds.width - 32, y: y))
                y += 30
            }
            ctx.strokePath()
        case .dotGrid:
            ctx.setFillColor(NSColor(white: 0.18, alpha: 0.22).cgColor)
            var y: CGFloat = 28
            while y < bounds.height - 20 {
                var x: CGFloat = 28
                while x < bounds.width - 20 {
                    ctx.fillEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
                    x += 24
                }
                y += 24
            }
        case .marginNotes:
            ctx.setStrokeColor(NSColor(white: 0.18, alpha: 0.14).cgColor)
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: 180, y: 24))
            ctx.addLine(to: CGPoint(x: 180, y: bounds.height - 24))
            ctx.strokePath()
            ctx.setLineWidth(0.6)
            var y: CGFloat = 48
            while y < bounds.height {
                ctx.move(to: CGPoint(x: 24, y: y))
                ctx.addLine(to: CGPoint(x: bounds.width - 24, y: y))
                y += 30
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawStroke(_ stroke: InkStroke, in ctx: CGContext) {
        guard !stroke.points.isEmpty else { return }
        ctx.saveGState()
        let inkColor = stroke.nib == "highlighter"
            ? NSColor(calibratedRed: 0.72, green: 0.65, blue: 0.42, alpha: stroke.opacity)
            : NSColor(white: 0.11, alpha: stroke.opacity)
        ctx.setStrokeColor(inkColor.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if stroke.points.count == 1 {
            let pt = stroke.points[0]
            let r = CGFloat(stroke.width) * 0.5
            ctx.setFillColor(inkColor.cgColor)
            ctx.fillEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
            ctx.restoreGState()
            return
        }

        for i in 1..<stroke.points.count {
            let prev = stroke.points[i - 1]
            let cur = stroke.points[i]
            let pressureScale = stroke.nib == "fountain" ? (0.55 + cur.pressure * 0.9) : 1.0
            ctx.setLineWidth(max(0.8, CGFloat(stroke.width * pressureScale)))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: prev.x, y: prev.y))
            ctx.addLine(to: CGPoint(x: cur.x, y: cur.y))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    func exportPNG(to url: URL) {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return }
        cacheDisplay(in: bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

private struct InkCanvasRepresentable: NSViewRepresentable {
    let template: PaperPageTemplate
    let strokes: [InkStroke]
    let activeNib: String
    let activeWidth: Double
    let isEraser: Bool
    let onCommit: ([InkStroke]) -> Void

    func makeNSView(context: Context) -> InkDrawingNSView {
        let v = InkDrawingNSView()
        v.onStrokesCommitted = onCommit
        return v
    }

    func updateNSView(_ nsView: InkDrawingNSView, context: Context) {
        nsView.template = template
        if nsView.strokes != strokes {
            nsView.strokes = strokes
        }
        nsView.activeNib = activeNib
        nsView.activeWidth = activeWidth
        nsView.isEraser = isEraser
        nsView.onStrokesCommitted = onCommit
    }
}

/// Freehand Ink Notebook app (handwriting & sketching with pen tablet, trackpad, or mouse).
public struct PaperNotebookView: View {
    @ObservedObject var store: LibraryAndNotesStore
    @State private var selectedNotebookID: UUID?
    @State private var activeNib: String = "fountain"
    @State private var activeWidth: Double = 2.4
    @State private var isEraser: Bool = false
    @State private var redoStack: [InkStroke] = []

    private var paperBG: Color { Color(red: 0.955, green: 0.942, blue: 0.910) }
    private var ink: Color { Color(white: 0.13) }
    private var mutedInk: Color { Color(white: 0.45) }

    private var activeNotebook: InkNotebook? {
        if let id = selectedNotebookID, let found = store.notebooks.first(where: { $0.id == id }) {
            return found
        }
        return store.notebooks.first
    }

    public init(store: LibraryAndNotesStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().overlay(Color.black.opacity(0.08))

            if let nb = activeNotebook {
                InkCanvasRepresentable(
                    template: nb.template,
                    strokes: nb.strokes,
                    activeNib: activeNib,
                    activeWidth: activeWidth,
                    isEraser: isEraser
                ) { updatedStrokes in
                    var copy = nb
                    copy.strokes = updatedStrokes
                    redoStack.removeAll()
                    store.saveNotebook(copy)
                }
            }
        }
        .background(paperBG)
        .onAppear {
            if selectedNotebookID == nil {
                selectedNotebookID = store.notebooks.first?.id
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Menu {
                ForEach(store.notebooks) { nb in
                    Button(nb.title) { selectedNotebookID = nb.id }
                }
                Divider()
                Button("+ New Notebook") {
                    let nb = store.createNotebook(title: "Notebook \(store.notebooks.count + 1)")
                    selectedNotebookID = nb.id
                }
            } label: {
                Text(activeNotebook?.title ?? "Notebook")
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                    .foregroundStyle(ink)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Divider().frame(height: 16)

            ForEach(["fountain", "fineliner", "pencil", "highlighter"], id: \.self) { nib in
                Button {
                    activeNib = nib
                    isEraser = false
                } label: {
                    Text(nib.capitalized)
                        .font(.system(size: 11.5, weight: (!isEraser && activeNib == nib) ? .semibold : .regular))
                        .foregroundStyle((!isEraser && activeNib == nib) ? paperBG : ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill((!isEraser && activeNib == nib) ? ink : Color.clear))
                }
                .buttonStyle(.plain)
            }

            Button {
                isEraser.toggle()
            } label: {
                Text("Eraser")
                    .font(.system(size: 11.5, weight: isEraser ? .semibold : .regular))
                    .foregroundStyle(isEraser ? paperBG : ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5).fill(isEraser ? ink : Color.clear))
            }
            .buttonStyle(.plain)

            Spacer()

            if let nb = activeNotebook {
                Picker("", selection: Binding(
                    get: { nb.template },
                    set: { newT in
                        var copy = nb
                        copy.template = newT
                        store.saveNotebook(copy)
                    }
                )) {
                    ForEach(PaperPageTemplate.allCases, id: \.self) { t in
                        Text(t.displayName).tag(t)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 96)

                Button("Undo") {
                    guard var copy = activeNotebook, let last = copy.strokes.popLast() else { return }
                    redoStack.append(last)
                    store.saveNotebook(copy)
                }
                .font(.system(size: 11.5))
                .foregroundStyle(ink)
                .buttonStyle(.plain)

                Button("Redo") {
                    guard var copy = activeNotebook, let last = redoStack.popLast() else { return }
                    copy.strokes.append(last)
                    store.saveNotebook(copy)
                }
                .font(.system(size: 11.5))
                .foregroundStyle(ink)
                .buttonStyle(.plain)

                Button("Clear") {
                    var copy = nb
                    copy.strokes.removeAll()
                    redoStack.removeAll()
                    store.saveNotebook(copy)
                }
                .font(.system(size: 11.5))
                .foregroundStyle(mutedInk)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
