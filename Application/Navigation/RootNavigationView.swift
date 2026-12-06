import SwiftUI

public struct ActiveDocumentSession: Identifiable {
    public let id: UUID
    public let document: ArtworkDocument
    public let entry: GalleryProjectEntry

    public init(document: ArtworkDocument, entry: GalleryProjectEntry) {
        self.id = document.id
        self.document = document
        self.entry = entry
    }
}

public struct RootNavigationView: View {
    @StateObject private var preferences = StudioPreferences()
    @StateObject private var galleryViewModel = GalleryViewModel()
    @State private var activeSession: ActiveDocumentSession?
    @State private var showSettings = false
    @State private var metalContext: MetalContext?
    @State private var metalInitError: String?

    public init() {}

    public var body: some View {
        Group {
            if let session = activeSession, let metalContext {
                CanvasWorkspaceView(
                    document: session.document,
                    projectEntry: session.entry,
                    preferences: preferences,
                    storageService: galleryViewModel.storageService,
                    metalContext: metalContext
                ) { savedDoc in
                    galleryViewModel.updateEntryAfterSave(document: savedDoc)
                    activeSession = nil
                }
            } else {
                GalleryView(
                    viewModel: galleryViewModel,
                    onOpenDocument: { doc, entry in
                        if metalContext == nil {
                            initializeMetal()
                        }
                        if metalContext != nil {
                            activeSession = ActiveDocumentSession(document: doc, entry: entry)
                        }
                    },
                    onOpenSettings: {
                        showSettings = true
                    }
                )
            }
        }
        .preferredColorScheme(preferences.settings.useLightAppearance ? .light : .dark)
        .sheet(isPresented: $showSettings) {
            SettingsView(preferences: preferences)
        }
        .alert("Metal Initialization Error", isPresented: Binding(
            get: { metalInitError != nil },
            set: { if !$0 { metalInitError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(metalInitError ?? "")
        }
        .onAppear {
            if metalContext == nil {
                initializeMetal()
            }
        }
    }

    private func initializeMetal() {
        do {
            metalContext = try MetalContext()
        } catch {
            metalInitError = error.localizedDescription
        }
    }
}
