import FlatpageCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

private struct IOSPDFKitView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = UIColor(red: 0.95, green: 0.94, blue: 0.90, alpha: 1.0)
        v.document = PDFDocument(url: url)
        return v
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}

public struct IOSReaderView: View {
    @ObservedObject var store: IOSLibraryStore
    @State private var showFileImporter = false
    @State private var showURLSheet = false
    @State private var urlInput = ""
    @State private var urlError: String?
    @State private var isFetchingURL = false

    public var body: some View {
        NavigationStack {
            List {
                Section("Books, Markdown & Saved Articles") {
                    ForEach(store.libraryItems) { item in
                        NavigationLink {
                            IOSDocumentDetailView(store: store, item: item)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.system(.headline, design: .serif))
                                Text("\(item.author.isEmpty ? "Local" : item.author) · \(item.kind.rawValue.uppercased())")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if !store.highlights.isEmpty {
                    Section("Recent Highlights") {
                        ForEach(store.highlights.prefix(6)) { h in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("“\(h.quote)”").font(.system(.subheadline, design: .serif))
                                if !h.marginNote.isEmpty {
                                    Text(h.marginNote).font(.caption).foregroundStyle(.secondary).italic()
                                }
                                Text(h.itemTitle).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Overcast Library")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showURLSheet = true } label: { Image(systemName: "link.badge.plus") }
                    Button { showFileImporter = true } label: { Image(systemName: "plus") }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.pdf, .plainText, UTType(filenameExtension: "md") ?? .plainText, UTType(filenameExtension: "epub") ?? .data],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    for u in urls { store.importFile(from: u) }
                }
            }
            .sheet(isPresented: $showURLSheet) {
                NavigationStack {
                    Form {
                        TextField("https://example.com/article", text: $urlInput)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                        if let urlError {
                            Text(urlError).font(.caption).foregroundStyle(.secondary)
                        }
                        Button(isFetchingURL ? "Cleaning Article…" : "Save Clean Article") {
                            Task {
                                isFetchingURL = true
                                urlError = nil
                                do {
                                    _ = try await store.fetchAndSaveArticle(urlString: urlInput)
                                    urlInput = ""
                                    showURLSheet = false
                                } catch {
                                    urlError = error.localizedDescription
                                }
                                isFetchingURL = false
                            }
                        }
                        .disabled(isFetchingURL || urlInput.isEmpty)
                    }
                    .navigationTitle("Save Web Article")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showURLSheet = false }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
    }
}

private struct IOSDocumentDetailView: View {
    @ObservedObject var store: IOSLibraryStore
    let item: FlatpageLibraryItem
    @State private var fontSize: Double = 18
    @State private var showAddHighlight = false
    @State private var quoteDraft = ""
    @State private var noteDraft = ""

    var body: some View {
        Group {
            if item.kind == .pdf {
                IOSPDFKitView(url: URL(fileURLWithPath: item.filePath))
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(store.readText(for: item))
                            .font(.system(size: fontSize, design: .serif))
                            .lineSpacing(fontSize * 0.42)
                            .textSelection(.enabled)
                    }
                    .padding(22)
                }
            }
        }
        .background(Color(red: 0.955, green: 0.942, blue: 0.91))
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("A−") { fontSize = max(13, fontSize - 1) }
                Button("A+") { fontSize = min(28, fontSize + 1) }
                Button { showAddHighlight = true } label: { Image(systemName: "highlighter") }
            }
        }
        .sheet(isPresented: $showAddHighlight) {
            NavigationStack {
                Form {
                    Section("Passage") { TextEditor(text: $quoteDraft).frame(height: 100) }
                    Section("Margin Note") { TextField("Optional note", text: $noteDraft) }
                }
                .navigationTitle("Add Highlight")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showAddHighlight = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            store.addHighlight(item: item, quote: quoteDraft, note: noteDraft)
                            quoteDraft = ""
                            noteDraft = ""
                            showAddHighlight = false
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }
}
