import SwiftUI

// One open source app, resolved by tools/update-catalog.sh from the project's own releases.
struct TSStoreApp: Decodable, Identifiable {
    let name: String
    let category: String
    let symbol: String
    let summary: String
    let version: String
    let size: Int64
    let url: URL
    let homepage: URL

    var id: String { name }

    // The catalog comes over the network: only the project's own release downloads are accepted.
    var isTrusted: Bool {
        url.scheme == "https" && url.host == "github.com"
            && url.path.lowercased().hasPrefix(homepage.path.lowercased() + "/releases/download/")
    }
}

private struct TSStoreCatalog: Decodable {
    let version: Int
    let apps: [TSStoreApp]

    static func decode(_ data: Data) -> [TSStoreApp]? {
        guard let catalog = try? JSONDecoder().decode(TSStoreCatalog.self, from: data), catalog.version == 1 else { return nil }
        let apps = catalog.apps.filter(\.isTrusted)
        return apps.isEmpty ? nil : apps
    }
}

@MainActor
final class TSStoreModel: ObservableObject {
    @Published private(set) var apps: [TSStoreApp] = []
    @Published private(set) var isOffline = false

    private static let remote = URL(string: "https://raw.githubusercontent.com/Alotananah2/OneInstaller/main/TrollStoreLite/Resources/catalog.json")!

    init() {
        // The copy inside the app, so the list is never blank without a network.
        if let url = Bundle.main.url(forResource: "catalog", withExtension: "json"), let data = try? Data(contentsOf: url) {
            apps = TSStoreCatalog.decode(data) ?? []
        }
    }

    func refresh() async {
        var request = URLRequest(url: Self.remote, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 20
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let latest = TSStoreCatalog.decode(data) else {
            if !Task.isCancelled { isOffline = true }
            return
        }
        apps = latest
        isOffline = false
    }
}

struct TSStoreView: View {
    // The Apps tab owns the install confirmation sheet, so it must be on screen when the download ends.
    let showApps: () -> Void
    @StateObject private var model = TSStoreModel()
    @State private var query = ""

    private var sections: [(category: String, apps: [TSStoreApp])] {
        let shown = query.isEmpty ? model.apps : model.apps.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.summary.localizedCaseInsensitiveContains(query)
        }
        return Dictionary(grouping: shown, by: \.category)
            .map { (category: $0.key, apps: $0.value) }
            .sorted { $0.category < $1.category }
    }

    var body: some View {
        List {
            if model.isOffline {
                Label("Couldn't update the list. Showing the last one saved in the app.", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(sections, id: \.category) { section in
                Section(section.category) {
                    ForEach(section.apps) { app in
                        TSStoreRow(app: app) { install(app) }
                    }
                }
            }
            if !sections.isEmpty {
                Section {} footer: {
                    Text("Every app is downloaded from its developer's own GitHub releases. Not all of them have been tested on OneiOS.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if sections.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("No Apps", systemImage: "bag", description: Text("Pull down to load the list."))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .navigationTitle("Store")
        .searchable(text: $query, prompt: "Search the store")
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
    }

    private func install(_ app: TSStoreApp) {
        showApps()
        TSInstallationController.handleAppInstall(fromRemoteURL: app.url, completion: nil)
    }
}

private struct TSStoreRow: View {
    let app: TSStoreApp
    let install: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: app.symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 52, height: 52)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.headline)
                Text(app.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(app.version) • \(app.size.formatted(.byteCount(style: .file)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Get", action: install)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .fontWeight(.semibold)
                .accessibilityLabel("Get \(app.name)")
        }
        .padding(.vertical, 4)
        .contextMenu {
            Link(destination: app.homepage) { Label("Project Page", systemImage: "safari") }
        }
    }
}
