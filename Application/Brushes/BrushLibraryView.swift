import SwiftUI
import UniformTypeIdentifiers

public struct BrushLibraryView: View {
    @ObservedObject public var library: BrushLibraryModel
    public let mode: ActivePaintingTool

    @State private var selectedCategory: BrushCategory
    @State private var editingBrush: BrushDefinition?
    @State private var showingImporter = false
    @State private var showingNewSetAlert = false
    @State private var newSetName = ""
    @State private var importError: String?

    public init(library: BrushLibraryModel, mode: ActivePaintingTool = .brush) {
        self.library = library
        self.mode = mode
        switch mode {
        case .brush:
            _selectedCategory = State(initialValue: library.activeBrush.category)
        case .eraser:
            _selectedCategory = State(initialValue: .erasers)
        case .smudge:
            _selectedCategory = State(initialValue: .smudge)
        }
    }

    private var filteredBrushes: [BrushDefinition] {
        library.brushes.filter { brush in
            if !library.searchQuery.isEmpty {
                return brush.name.localizedCaseInsensitiveContains(library.searchQuery)
            }
            return brush.category == selectedCategory
        }
    }

    public var body: some View {
        HStack(spacing: 0) {
            // Left: 25 Categories + Custom Sets
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(BrushCategory.allCases) { category in
                            Button {
                                selectedCategory = category
                            } label: {
                                HStack {
                                    Text(category.rawValue)
                                        .font(.caption.weight(selectedCategory == category ? .semibold : .regular))
                                        .foregroundStyle(selectedCategory == category ? .white : StudioTheme.textSecondary)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(selectedCategory == category ? StudioTheme.accentBlue : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                }

                Divider().overlay(StudioTheme.borderSubtle)

                HStack(spacing: 8) {
                    Button {
                        showingNewSetAlert = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption)
                            .padding(6)
                    }
                    Button {
                        showingImporter = true
                    } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                            .font(.caption)
                    }
                }
                .padding(8)
            }
            .frame(width: 155)
            .background(StudioTheme.panelPrimary)

            Divider().overlay(StudioTheme.borderSubtle)

            // Right: Brush Presets
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(StudioTheme.textMuted)
                    TextField("Search brushes", text: $library.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.caption)
                }
                .padding(8)
                .background(StudioTheme.panelSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 10)
                .padding(.top, 10)

                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredBrushes) { brush in
                            let isSelected: Bool = {
                                switch mode {
                                case .brush: return library.selectedBrushID == brush.id
                                case .eraser: return library.selectedEraserID == brush.id
                                case .smudge: return library.selectedSmudgeID == brush.id
                                }
                            }()

                            HStack(spacing: 8) {
                                Button {
                                    library.toggleFavorite(brush.id)
                                } label: {
                                    Image(systemName: brush.isFavorite ? "star.fill" : "star")
                                        .font(.caption)
                                        .foregroundStyle(brush.isFavorite ? StudioTheme.accentAmber : StudioTheme.textMuted)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(brush.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(StudioTheme.textPrimary)
                                    Text("Spacing \(Int((brush.spacing * 100).rounded()))% • StreamLine \(Int((brush.streamline * 100).rounded()))% • Wet \(Int((brush.wetMixDilution * 100).rounded()))%")
                                        .font(.caption2)
                                        .foregroundStyle(StudioTheme.textSecondary)
                                }

                                Spacer()

                                Button {
                                    editingBrush = brush
                                } label: {
                                    Image(systemName: "slider.horizontal.3")
                                        .font(.caption)
                                        .padding(6)
                                        .background(StudioTheme.panelElevated)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .background(isSelected ? StudioTheme.accentBlue.opacity(0.22) : StudioTheme.panelSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9)
                                    .stroke(isSelected ? StudioTheme.accentBlue : StudioTheme.borderSubtle, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                switch mode {
                                case .brush: library.selectBrush(brush.id)
                                case .eraser: library.selectedEraserID = brush.id
                                case .smudge: library.selectedSmudgeID = brush.id
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            }
            .frame(width: 300)
            .background(StudioTheme.canvasBackdrop)
        }
        .frame(height: 460)
        .sheet(item: $editingBrush) { brush in
            BrushStudioView(
                brush: brush,
                onSave: { updated in library.updateBrush(updated) },
                onDuplicate: { _ = library.duplicateBrush(brush.id) },
                onReset: { library.resetBrush(brush.id) }
            )
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.data, .json],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                do {
                    if url.pathExtension.lowercased() == "abr" {
                        let imported = try BrushImportExportService.importABR(from: url)
                        library.importBrushes(imported)
                        selectedCategory = .custom
                    } else {
                        let data = try Data(contentsOf: url)
                        let imported = try BrushImportExportService.importNativeBrush(from: data)
                        library.importBrushes([imported])
                        selectedCategory = imported.category
                    }
                } catch {
                    importError = error.localizedDescription
                }
            }
        }
        .alert("New Brush Set", isPresented: $showingNewSetAlert) {
            TextField("Set Name", text: $newSetName)
            Button("Create") {
                library.createBrushSet(name: newSetName)
                newSetName = ""
            }
            Button("Cancel", role: .cancel) { newSetName = "" }
        }
        .alert("Brush Import Error", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }
}
