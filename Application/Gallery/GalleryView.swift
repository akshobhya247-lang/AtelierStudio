import SwiftUI
import UIKit
import UniformTypeIdentifiers

public struct GalleryView: View {
    @ObservedObject public var viewModel: GalleryViewModel
    public let onOpenDocument: (ArtworkDocument, GalleryProjectEntry) -> Void
    public let onOpenSettings: () -> Void

    @State private var showingNewCanvasSheet = false
    @State private var showingNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var renamingEntry: GalleryProjectEntry?
    @State private var renameText = ""
    @State private var inspectingEntry: GalleryProjectEntry?
    @State private var previewingEntry: GalleryProjectEntry?
    @State private var showingImporter = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 20)
    ]

    public init(
        viewModel: GalleryViewModel,
        onOpenDocument: @escaping (ArtworkDocument, GalleryProjectEntry) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onOpenDocument = onOpenDocument
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let candidate = viewModel.recoveryCandidate {
                    recoveryBanner(for: candidate)
                }

                galleryHeaderBar

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !viewModel.currentFolderBreadcrumb.isEmpty && !viewModel.showingTrash {
                            breadcrumbBar
                        }

                        if viewModel.visibleFolders.isEmpty && viewModel.visibleStacks.isEmpty && viewModel.visibleProjects.isEmpty {
                            emptyStateView
                        } else if viewModel.layoutMode == .grid {
                            gridContent
                        } else {
                            listContent
                        }
                    }
                    .padding(24)
                }
            }
            .background(StudioTheme.canvasBackdrop.ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(isPresented: $showingNewCanvasSheet) {
                CanvasCreationSheet(
                    capabilityBudget: viewModel.capabilityBudget,
                    customPresets: viewModel.customPresets,
                    defaultColorProfile: .displayP3,
                    onCreate: { title, spec in
                        if let (doc, entry) = viewModel.createArtwork(title: title, spec: spec) {
                            onOpenDocument(doc, entry)
                        }
                    },
                    onSavePreset: { name, spec in
                        viewModel.saveCustomPreset(name: name, spec: spec)
                    }
                )
            }
            .sheet(item: $inspectingEntry) { entry in
                metadataSheet(for: entry)
            }
            .fullScreenCover(item: $previewingEntry) { entry in
                fullScreenPreview(for: entry)
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.png, .jpeg, .tiff, .image],
                allowsMultipleSelection: false
            ) { result in
                if case let .success(urls) = result, let first = urls.first,
                   let (doc, entry) = viewModel.importImage(from: first) {
                    onOpenDocument(doc, entry)
                }
            }
            .alert("New Folder", isPresented: $showingNewFolderAlert) {
                TextField("Folder Name", text: $newFolderName)
                Button("Create") {
                    viewModel.createFolder(name: newFolderName)
                    newFolderName = ""
                }
                Button("Cancel", role: .cancel) { newFolderName = "" }
            }
            .alert("Rename Artwork", isPresented: Binding(
                get: { renamingEntry != nil },
                set: { if !$0 { renamingEntry = nil } }
            )) {
                TextField("Artwork Title", text: $renameText)
                Button("Save") {
                    if let entry = renamingEntry {
                        viewModel.renameProject(id: entry.id, newTitle: renameText)
                    }
                    renamingEntry = nil
                }
                Button("Cancel", role: .cancel) { renamingEntry = nil }
            }
            .alert("Studio Notice", isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
    }

    // MARK: - Top Studio Header

    private var galleryHeaderBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.showingTrash ? "Recently Deleted" : "AtelierStudio")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(StudioTheme.textPrimary)
                Text("\(viewModel.visibleProjects.count) artworks")
                    .font(.caption)
                    .foregroundStyle(StudioTheme.textSecondary)
            }

            Spacer()

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(StudioTheme.textSecondary)
                TextField("Search artworks", text: $viewModel.searchQuery)
                    .textFieldStyle(.plain)
                    .foregroundStyle(StudioTheme.textPrimary)
                    .frame(width: 190)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(StudioTheme.panelPrimary)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Menu {
                Picker("Sort By", selection: $viewModel.sortOption) {
                    ForEach(GallerySortOption.allCases) { opt in
                        Text(opt.rawValue).tag(opt)
                    }
                }
                Picker("Layout", selection: $viewModel.layoutMode) {
                    Label("Grid", systemImage: "square.grid.2x2").tag(GalleryLayoutMode.grid)
                    Label("List", systemImage: "list.bullet").tag(GalleryLayoutMode.list)
                }
            } label: {
                Label("View", systemImage: "line.3.horizontal.decrease.circle")
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(StudioTheme.panelPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            Button {
                viewModel.isSelectionMode.toggle()
                if !viewModel.isSelectionMode {
                    viewModel.selectedProjectIDs.removeAll()
                }
            } label: {
                Text(viewModel.isSelectionMode ? "Done" : "Select")
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(viewModel.isSelectionMode ? StudioTheme.accentBlue : StudioTheme.panelPrimary)
                    .foregroundStyle(StudioTheme.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            if viewModel.isSelectionMode && viewModel.selectedProjectIDs.count >= 2 {
                Button("Stack") {
                    viewModel.createStackFromSelection()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(StudioTheme.panelElevated)
                .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            Button {
                viewModel.showingTrash.toggle()
            } label: {
                Label("Trash (\(viewModel.trashCount))", systemImage: "trash")
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(viewModel.showingTrash ? StudioTheme.dangerRed.opacity(0.25) : StudioTheme.panelPrimary)
                    .foregroundStyle(StudioTheme.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            Button {
                showingNewFolderAlert = true
            } label: {
                Image(systemName: "folder.badge.plus")
                    .padding(9)
                    .background(StudioTheme.panelPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("New Folder")

            Button {
                showingImporter = true
            } label: {
                Label("Import", systemImage: "square.and.arrow.down")
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(StudioTheme.panelPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            Button {
                showingNewCanvasSheet = true
            } label: {
                Label("New Canvas", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(StudioTheme.accentBlue)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .padding(9)
                    .background(StudioTheme.panelPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("Studio Settings")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(StudioTheme.panelPrimary.opacity(0.85))
        .overlay(alignment: .bottom) {
            Divider().overlay(StudioTheme.borderSubtle)
        }
    }

    private func recoveryBanner(for entry: GalleryProjectEntry) -> some View {
        HStack {
            Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                .foregroundStyle(StudioTheme.accentAmber)
            Text("Interrupted session detected for \"\(entry.title)\". Recover latest autosave?")
                .font(.subheadline)
                .foregroundStyle(StudioTheme.textPrimary)
            Spacer()
            Button("Recover") {
                if let doc = viewModel.openDocument(entry: entry) {
                    viewModel.recoveryCandidate = nil
                    onOpenDocument(doc, entry)
                }
            }
            .buttonStyle(.borderedProminent)
            Button("Dismiss") {
                viewModel.dismissRecoveryBanner()
            }
            .foregroundStyle(StudioTheme.textSecondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(StudioTheme.accentAmber.opacity(0.14))
    }

    private var breadcrumbBar: some View {
        HStack(spacing: 8) {
            Button("Gallery") {
                viewModel.currentFolderID = nil
                viewModel.activeStackID = nil
            }
            .foregroundStyle(StudioTheme.accentBlue)

            ForEach(viewModel.currentFolderBreadcrumb) { folder in
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(StudioTheme.textMuted)
                Button(folder.name) {
                    viewModel.currentFolderID = folder.id
                }
                .foregroundStyle(StudioTheme.textPrimary)
            }
        }
        .font(.subheadline.weight(.medium))
    }

    // MARK: - Grid & List Content

    private var gridContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !viewModel.visibleFolders.isEmpty {
                Text("Folders")
                    .font(.headline)
                    .foregroundStyle(StudioTheme.textSecondary)
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(viewModel.visibleFolders) { folder in
                        Button {
                            viewModel.currentFolderID = folder.id
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "folder.fill")
                                    .font(.title2)
                                    .foregroundStyle(StudioTheme.accentAmber)
                                Text(folder.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(StudioTheme.textPrimary)
                                Spacer()
                            }
                            .padding(14)
                            .background(StudioTheme.panelPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(StudioTheme.borderSubtle))
                        }
                        .dropDestination(for: String.self) { items, _ in
                            for idString in items {
                                if let uuid = UUID(uuidString: idString) {
                                    viewModel.moveProject(uuid, toFolder: folder.id)
                                }
                            }
                            return true
                        }
                    }
                }
            }

            if !viewModel.visibleStacks.isEmpty {
                Text("Stacks")
                    .font(.headline)
                    .foregroundStyle(StudioTheme.textSecondary)
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(viewModel.visibleStacks) { stack in
                        Button {
                            viewModel.activeStackID = stack.id
                        } label: {
                            HStack {
                                Image(systemName: "square.stack.3d.up.fill")
                                    .foregroundStyle(StudioTheme.accentBlue)
                                Text(stack.name)
                                    .foregroundStyle(StudioTheme.textPrimary)
                                Spacer()
                            }
                            .padding(14)
                            .background(StudioTheme.panelPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
            }

            if viewModel.activeStackID != nil {
                Button("← Back from Stack") {
                    viewModel.activeStackID = nil
                }
                .foregroundStyle(StudioTheme.accentBlue)
            }

            LazyVGrid(columns: gridColumns, spacing: 20) {
                ForEach(viewModel.visibleProjects) { entry in
                    projectCard(entry)
                }
            }
        }
    }

    private func projectCard(_ entry: GalleryProjectEntry) -> some View {
        let isSelected = viewModel.selectedProjectIDs.contains(entry.id)
        return VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                thumbnailView(for: entry)
                    .frame(height: 170)
                    .frame(maxWidth: .infinity)
                    .background(StudioTheme.panelSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                if viewModel.isSelectionMode {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? StudioTheme.accentBlue : .white)
                        .padding(10)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(StudioTheme.textPrimary)
                    .lineLimit(1)
                Text(entry.dimensionsText)
                    .font(.caption)
                    .foregroundStyle(StudioTheme.textSecondary)
            }
        }
        .padding(12)
        .background(StudioTheme.panelPrimary)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isSelected ? StudioTheme.accentBlue : StudioTheme.borderSubtle, lineWidth: isSelected ? 2 : 1)
        )
        .onTapGesture {
            if viewModel.isSelectionMode {
                if isSelected {
                    viewModel.selectedProjectIDs.remove(entry.id)
                } else {
                    viewModel.selectedProjectIDs.insert(entry.id)
                }
            } else if !entry.isInTrash {
                if let doc = viewModel.openDocument(entry: entry) {
                    onOpenDocument(doc, entry)
                }
            }
        }
        .draggable(entry.id.uuidString)
        .contextMenu {
            if entry.isInTrash {
                Button("Recover Artwork") {
                    viewModel.restoreProjectFromTrash(id: entry.id)
                }
                Button("Delete Permanently", role: .destructive) {
                    viewModel.permanentlyDeleteProject(id: entry.id)
                }
            } else {
                Button("Open") {
                    if let doc = viewModel.openDocument(entry: entry) {
                        onOpenDocument(doc, entry)
                    }
                }
                Button("Full-Screen Preview") {
                    previewingEntry = entry
                }
                Button("Metadata") {
                    inspectingEntry = entry
                }
                Button("Rename") {
                    renameText = entry.title
                    renamingEntry = entry
                }
                Button("Duplicate") {
                    viewModel.duplicateProject(id: entry.id)
                }
                Button("Move to Trash", role: .destructive) {
                    viewModel.moveProjectToTrash(id: entry.id)
                }
            }
        }
    }

    private var listContent: some View {
        VStack(spacing: 8) {
            ForEach(viewModel.visibleProjects) { entry in
                HStack(spacing: 14) {
                    thumbnailView(for: entry)
                        .frame(width: 64, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(StudioTheme.textPrimary)
                        Text("\(entry.dimensionsText) • \(entry.colorProfile.shortName) • \(entry.layerCount) layers")
                            .font(.caption)
                            .foregroundStyle(StudioTheme.textSecondary)
                    }

                    Spacer()

                    Text(entry.modifiedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(StudioTheme.textMuted)
                }
                .padding(12)
                .background(StudioTheme.panelPrimary)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .onTapGesture {
                    if !entry.isInTrash, let doc = viewModel.openDocument(entry: entry) {
                        onOpenDocument(doc, entry)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func thumbnailView(for entry: GalleryProjectEntry) -> some View {
        let thumbURL = viewModel.storageService.thumbnailURL(for: entry)
        if let uiImage = UIImage(contentsOfFile: thumbURL.path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
        } else {
            ZStack {
                StudioTheme.panelSecondary
                Image(systemName: "paintbrush.pointed")
                    .font(.title)
                    .foregroundStyle(StudioTheme.textMuted)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: viewModel.showingTrash ? "trash.slash" : "scribble.variable")
                .font(.system(size: 48))
                .foregroundStyle(StudioTheme.textMuted)
            Text(viewModel.showingTrash ? "Trash is empty" : "Create your first canvas")
                .font(.title3.weight(.semibold))
                .foregroundStyle(StudioTheme.textPrimary)
            if !viewModel.showingTrash {
                Button("Create New Canvas") {
                    showingNewCanvasSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    private func metadataSheet(for entry: GalleryProjectEntry) -> some View {
        NavigationStack {
            List {
                LabeledContent("Title", value: entry.title)
                LabeledContent("Dimensions", value: "\(entry.widthPx) × \(entry.heightPx) px")
                LabeledContent("DPI", value: "\(entry.dpi)")
                LabeledContent("Colour Profile", value: entry.colorProfile.rawValue)
                LabeledContent("Bit Depth", value: entry.bitDepth.label)
                LabeledContent("Layers", value: "\(entry.layerCount)")
                LabeledContent("Created", value: entry.createdAt.formatted())
                LabeledContent("Last Modified", value: entry.modifiedAt.formatted())
            }
            .navigationTitle("Artwork Metadata")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { inspectingEntry = nil }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func fullScreenPreview(for entry: GalleryProjectEntry) -> some View {
        ZStack(alignment: .topTrailing) {
            StudioTheme.canvasBackdrop.ignoresSafeArea()
            thumbnailView(for: entry)
                .padding(32)
            Button {
                previewingEntry = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white)
                    .padding(24)
            }
        }
    }
}
