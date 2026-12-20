import SwiftUI

/// Tick the categories you want in a section. Only those are downloaded.
struct CategoryPickerView: View {
    let library: SectionLibrary
    /// Shown inside the tab before anything has been chosen
    var firstTime = false
    /// Shown as a sheet (Cancel button) rather than pushed from Settings
    var showCancel = false

    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []
    @State private var filter = ""
    @State private var ready = false
    @State private var note: String?

    private var shown: [Category] {
        let f = filter.trimmingCharacters(in: .whitespaces)
        return f.isEmpty ? library.allCategories
            : library.allCategories.filter { $0.name.localizedCaseInsensitiveContains(f) }
    }

    var body: some View {
        List {
            Section {
                if firstTime {
                    Text("Pick the \(library.kind.label) categories you want. Only these are downloaded, which keeps the app fast.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text("\(chosen.count) selected")
                    .bold()
                    .foregroundStyle(Color.xAccent)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        Button(filter.isEmpty ? "Select all" : "Select shown") {
                            chosen.formUnion(shown.map(\.id))
                        }
                        Button(filter.isEmpty ? "Clear all" : "Clear shown") {
                            chosen.subtract(shown.map(\.id))
                        }
                        if library.kind == .live {
                            Button("Select US") { selectUS() }
                        }
                    }
                    .buttonStyle(.bordered)
                }
                if let note {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
            }

            if let err = library.allCategoriesError, library.allCategories.isEmpty {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.xError)
                    Button("Try again") { Task { await load() } }
                }
            } else if !ready {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading categories…").foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(shown) { cat in
                        let on = chosen.contains(cat.id)
                        Button {
                            if on { chosen.remove(cat.id) } else { chosen.insert(cat.id) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(on ? Color.xAccent : Color.xDim)
                                Text(cat.name).foregroundStyle(.primary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .xScreenBackground()
        .searchable(text: $filter, prompt: "Filter categories")
        .navigationTitle("\(library.kind.label) categories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showCancel {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    library.saveSelection(chosen)
                    if !firstTime { dismiss() }
                }
                .bold()
                .disabled(chosen.isEmpty || !ready)
            }
        }
        .task { await load() }
    }

    private func load() async {
        await library.loadAllCategories()
        guard !ready, !library.allCategories.isEmpty else { return }
        chosen = library.selected.intersection(library.allCategories.map(\.id))
        // First time through Live TV: start with the US categories ticked (same as Android)
        if chosen.isEmpty && library.kind == .live {
            let us = Set(library.allCategories.filter { isUSCategory($0.name) }.map(\.id))
            if !us.isEmpty {
                chosen = us
                note = "The US categories are ticked to start with. Change them as you like."
            }
        }
        ready = true
    }

    private func selectUS() {
        let us = library.allCategories.filter { isUSCategory($0.name) }.map(\.id)
        chosen.formUnion(us)
        note = us.isEmpty ? "No US categories found." : "Selected \(us.count) US categories."
    }
}
