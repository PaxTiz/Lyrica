import Foundation

extension String {
    var comparisonKey: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    /// "Title (feat. X)" and "Title - Remastered 2011" both become "Title".
    var simplifiedTitle: String {
        let patterns = [
            #"\s*[\(\[][^\)\]]*(feat|ft\.|with|remaster|version|edit)[^\)\]]*[\)\]]"#,
            #"\s+-\s+.*(remaster|version|edit|mix).*$"#,
        ]
        let result = patterns.reduce(self) { title, pattern in
            title.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return result.isEmpty ? self : result
    }
}
