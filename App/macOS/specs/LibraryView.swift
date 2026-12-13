import SwiftUI

struct LibraryView: View {
    private enum Destination: Hashable { case library }
    @State private var selection: Destination? = .library

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label("Library", systemImage: "books.vertical")
                    .tag(Destination.library)
                    .accessibilityIdentifier("library.sidebar")
            }
            .navigationTitle("specs")
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
            .accessibilityLabel("Sidebar")
        } detail: {
            ContentUnavailableView {
                Label("Your library is empty", systemImage: "books.vertical")
            } description: {
                Text("This early version of specs does not support adding materials yet.\nFolder creation and document import are still in development.")
                .foregroundStyle(.primary)
            }
            .accessibilityIdentifier("library.empty")
            .navigationTitle("Library")
        }
        .frame(minWidth: 640, minHeight: 420)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Library workspace")
    }
}
