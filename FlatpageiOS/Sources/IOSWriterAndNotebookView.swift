import FlatpageCore
import SwiftUI

public struct IOSWriterView: View {
    @ObservedObject var store: IOSLibraryStore
    @State private var selectedURL: URL?
    @State private var draftText: String = ""

    private var activeNote: IOSMarkdownNote? {
        if let u = selectedURL, let f = store.notes.first(where: { $0.url == u }) { return f }
        return store.notes.first
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if activeNote != nil {
                    TextEditor(text: $draftText)
                        .font(.system(size: 17, design: .serif))
                        .scrollContentBackground(.hidden)
                        .padding(16)
                        .background(Color(red: 0.955, green: 0.942, blue: 0.91))
                        .onChange(of: draftText) { _, newValue in
                            if var note = activeNote {
                                note.body = newValue
                                store.saveNote(note)
                            }
                        }
                }
            }
            .navigationTitle(activeNote?.title ?? "Notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu("Notes") {
                        ForEach(store.notes) { n in
                            Button(n.title) {
                                selectedURL = n.url
                                draftText = n.body
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        let created = store.createNote(title: "Note \(store.notes.count + 1)")
                        selectedURL = created.url
                        draftText = created.body
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .onAppear {
                if let n = activeNote {
                    selectedURL = n.url
                    draftText = n.body
                }
            }
        }
    }
}

public struct IOSNotebookView: View {
    @ObservedObject var store: IOSLibraryStore
    @State private var activeStroke: [InkPoint] = []
    @State private var template: PaperPageTemplate = .dotGrid

    private var notebook: InkNotebook {
        store.notebooks.first ?? InkNotebook(title: "Pocket Sketchbook", template: .dotGrid)
    }

    public var body: some View {
        NavigationStack {
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.958, green: 0.945, blue: 0.912)))
                if template == .dotGrid {
                    var y: CGFloat = 24
                    while y < size.height {
                        var x: CGFloat = 24
                        while x < size.width {
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(.black.opacity(0.2)))
                            x += 22
                        }
                        y += 22
                    }
                } else if template == .lined {
                    var y: CGFloat = 40
                    while y < size.height {
                        var line = Path()
                        line.move(to: CGPoint(x: 20, y: y))
                        line.addLine(to: CGPoint(x: size.width - 20, y: y))
                        ctx.stroke(line, with: .color(.black.opacity(0.12)), lineWidth: 0.75)
                        y += 28
                    }
                }

                for stroke in notebook.strokes {
                    drawPoints(stroke.points, in: &ctx)
                }
                if !activeStroke.isEmpty {
                    drawPoints(activeStroke, in: &ctx)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        activeStroke.append(InkPoint(x: val.location.x, y: val.location.y, pressure: 0.6))
                    }
                    .onEnded { _ in
                        var updated = notebook
                        updated.template = template
                        updated.strokes.append(InkStroke(nib: "fountain", width: 2.2, opacity: 0.92, points: activeStroke))
                        activeStroke = []
                        store.saveNotebook(updated)
                    }
            )
            .navigationTitle("Ink Notebook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Picker("Template", selection: $template) {
                        ForEach(PaperPageTemplate.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Button("Undo") {
                        var updated = notebook
                        _ = updated.strokes.popLast()
                        store.saveNotebook(updated)
                    }
                    Button("Clear") {
                        var updated = notebook
                        updated.strokes.removeAll()
                        store.saveNotebook(updated)
                    }
                }
            }
        }
    }

    private func drawPoints(_ pts: [InkPoint], in ctx: inout GraphicsContext) {
        guard pts.count > 1 else { return }
        var p = Path()
        p.move(to: CGPoint(x: pts[0].x, y: pts[0].y))
        for pt in pts.dropFirst() {
            p.addLine(to: CGPoint(x: pt.x, y: pt.y))
        }
        ctx.stroke(p, with: .color(.black.opacity(0.88)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
    }
}
