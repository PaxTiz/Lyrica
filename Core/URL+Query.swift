import Foundation

extension URL {
    init(string: String, query: [String: String]) {
        var components = URLComponents(string: string)!
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents keeps "+" as is, but servers read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        self = components.url!
    }
}
