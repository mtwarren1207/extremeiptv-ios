import SwiftUI

/// The first screen of a section: Favorites, Recently watched and your categories, with search.
struct CategoryHomeView: View {
    let library: SectionLibrary
    let onOpen: (Item, [Item]) -> Void

    @State private var query = ""
    @State private var editMode: EditMode = .inactive
    @State private var renaming: Category?
    @State private var renameText = ""
    @State private var showPicker = false

    var body: some View {
        Group {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                home
            } else {
                SearchResultsView(library: library, query: query, onOpen: onOpen)
            }
        }
        .searchable(text: $query, prompt: "Search \(library.kind.label)")
        .navigationTitle(library.kind.label)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if editMode.isEditing {
                    Button("Done") { withAnimation { editMode = .inactive } }.bold()
                } else if library.refreshing {
                    ProgressView()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showPicker = true } label: {
                        Label("Choose categories", systemImage: "checklist")
                    }
                    Button { withAnimation { editMode = .active } } label: {
                        Label("Reorder categories", systemImage: "arrow.up.arrow.down")
                    }
                    Button { Task { await library.refresh() } } label: {
                        Label("Update list", systemImage: "arrow.clockwise")
                    }
                    .disabled(library.refreshing)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
        .sheet(isPresented: $showPicker) {
            NavigationStack {
                CategoryPickerView(library: library, firstTime: false, showCancel: true)
            }
        }
        .alert("Rename category",
               isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let c = renaming { library.rename(c, to: renameText) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Original name: \(renaming?.name ?? "")\nLeave it empty to go back to the original name.")
        }
    }

    private var home: some View {
        List {
            if let err = library.loadError {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.xError)
                }
            }

            Section {
                NavigationLink(value: BrowseRoute.list(.favorites)) {
                    SpecialRow(title: "Favorites", icon: "star.fill", color: .xGold,
                               count: library.count(for: .favorites))
                }
                if library.kind.hasRecent {
                    NavigationLink(value: BrowseRoute.list(.recents)) {
                        SpecialRow(title: "Recently watched", icon: "clock.arrow.circlepath", color: .xViolet,
                                   count: library.count(for: .recents))
                    }
                }
            }

            Section {
                if library.categories.isEmpty && library.refreshing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Downloading your lists…").foregroundStyle(.secondary)
                    }
                }
                ForEach(library.categories) { cat in
                    NavigationLink(value: BrowseRoute.list(.category(cat))) {
                        HStack {
                            Text(library.displayName(cat))
                            Spacer()
                            Text("\(library.count(for: .category(cat)))")
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button { startRename(cat) } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        .tint(.xFill)
                    }
                    .contextMenu {
                        Button { startRename(cat) } label: { Label("Rename", systemImage: "pencil") }
                        if library.hasCustomName(cat) {
                            Button { library.rename(cat, to: "") } label: {
                                Label("Use original name", systemImage: "arrow.uturn.backward")
                            }
                        }
                        Button { withAnimation { editMode = .active } } label: {
                            Label("Reorder categories", systemImage: "arrow.up.arrow.down")
                        }
                    }
                }
                .onMove { library.moveCategories(from: $0, to: $1) }
            } header: {
                Text("Your categories")
            } footer: {
                footer
            }
        }
        .environment(\.editMode, $editMode)
        .refreshable { await library.refresh() }
        .xScreenBackground()
    }

    @ViewBuilder
    private var footer: some View {
        if editMode.isEditing {
            Text("Drag the handles to put your categories in your own order.")
        } else if library.refreshing {
            Text("Updating…")
        } else if let date = library.lastRefresh {
            Text("Updated \(date.formatted(.relative(presentation: .named))). Pull down to update now. Swipe a category to rename it.")
        }
    }

    private func startRename(_ c: Category) {
        renameText = library.displayName(c)
        renaming = c
    }
}

/// The Favorites / Recently watched rows
private struct SpecialRow: View {
    let title: String
    let icon: String
    let color: Color
    let count: Int

    var body: some View {
        HStack {
            Label {
                Text(title)
            } icon: {
                Image(systemName: icon).foregroundStyle(color)
            }
            Spacer()
            Text("\(count)")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
