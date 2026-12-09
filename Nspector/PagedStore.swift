import Foundation
import Observation

@MainActor @Observable
final class PagedStore<Element: Decodable & Identifiable> {
    var items: [Element] = []
    var error: String?
    var isLoading = false
    var page = 0
    var lastPage = 1
    var total = 0
    private var generation = UUID()

    func load(api: APIClient, path: String, query: [URLQueryItem] = [], reset: Bool = true, onError: (Error) -> Void) async {
        guard reset || !isLoading else { return }
        if reset { generation = UUID(); items = []; page = 0; total = 0 }
        let requestGeneration = generation
        isLoading = true
        error = nil
        defer { if generation == requestGeneration { isLoading = false } }
        do {
            let response: PagedResponse<Element> = try await api.request(path, query: query + [URLQueryItem(name: "page", value: String(reset ? 1 : page + 1))])
            try Task.checkCancellation()
            guard generation == requestGeneration else { return }
            items = reset ? response.data : items + response.data
            page = response.meta.currentPage
            lastPage = response.meta.lastPage
            total = response.meta.total
        } catch {
            guard requestGeneration == generation, !Task.isCancelled else { return }
            self.error = error.localizedDescription
            onError(error)
        }
    }
}
