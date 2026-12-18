import Foundation

/// Typo-tolerant fuzzy search combining prefix, word-boundary, pinyin, subsequence, and Damerau-Levenshtein matching.
struct FuzzySearch {
    private struct Name {
        let text: String, characters: [Character], words: [Substring], initials: String
        init(_ text: String) {
            self.text = text; characters = Array(text)
            words = text.split { !$0.isLetter && !$0.isNumber }
            initials = String(words.compactMap(\.first))
        }
    }

    private struct Entry {
        let app: AppItem, names: [Name], pinyin: Name?, joinedPinyin: String?, bundleID: Name?
    }

    private let entries: [Entry]

    init(apps: [AppItem]) {
        entries = apps.map { app in
            var seen = Set<String>()
            let names = [app.displayTitle, app.name].map { $0.lowercased() }.filter { !$0.isEmpty && seen.insert($0).inserted }.map(Name.init)
            let title = app.displayTitle
            let pinyin = (title.range(of: #"\p{Han}"#, options: .regularExpression) == nil ? nil :
                title.applyingTransform(.mandarinToLatin, reverse: false)?.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)).map(Name.init)
            return Entry(app: app, names: names, pinyin: pinyin, joinedPinyin: pinyin?.words.joined(), bundleID: app.bundleIdentifier.map { Name($0.lowercased()) })
        }
    }

    func search(query rawQuery: String) -> [AppItem] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return entries.map(\.app) }
        let chars = Array(query), canPinyin = query.utf8.allSatisfy { (97...122).contains($0) || $0 == 32 }, isBundle = query.contains(".")
        var results: [(app: AppItem, score: Int)] = []
        results.reserveCapacity(entries.count)

        for e in entries {
            var best = 0
            for n in e.names {
                best = max(best, Self.score(query, chars, n))
                if best == 1000 { break }
            }
            if canPinyin, best < 570, let p = e.pinyin {
                if p.text.hasPrefix(query) || e.joinedPinyin?.hasPrefix(query) == true || (chars.count >= 2 && p.initials.hasPrefix(query)) { best = 570 }
                else if p.words.contains(where: { $0.hasPrefix(query) }) { best = max(560, best) }
            }
            if let bid = e.bundleID {
                if isBundle { best = max(best, Self.score(query, chars, bid)) }
                else if chars.count >= 2, let last = bid.words.last, last.hasPrefix(query) { best = max(best, 550) }
            }
            if best > 0 { results.append((e.app, best)) }
        }
        if chars.count <= 3 && results.contains(where: { $0.score >= 560 }) { results.removeAll { $0.score < 560 } }
        results.sort { $0.score != $1.score ? $0.score > $1.score : $0.app.displayTitle.localizedCaseInsensitiveCompare($1.app.displayTitle) == .orderedAscending }
        return results.map(\.app)
    }

    private static func score(_ query: String, _ chars: [Character], _ name: Name) -> Int {
        let t = name.text, c = chars.count
        if t == query { return 1000 }
        if t.hasPrefix(query) { return 850 - min(name.characters.count - c, 50) }
        for (i, w) in name.words.enumerated() {
            if w == query { return 800 - i * 5 }
            if w.hasPrefix(query) { return 720 - i * 5 }
        }
        if t.contains(query) { return 600 }
        if name.words.count >= 2 && c >= 2 && name.initials.hasPrefix(query) { return 580 }
        if let s = subsequenceScore(chars, name.characters) { return s }
        let limit = c <= 2 ? 0 : (c <= 4 ? 1 : (c <= 8 ? 2 : 3))
        guard limit > 0 else { return 0 }
        var best = editDistance(chars, name.characters[...], limit: limit)
        for w in name.words where abs(w.count - c) < best { best = min(best, editDistance(chars, Array(w)[...], limit: best - 1)) }
        if name.characters.count > c && best > 1 { best = min(best, editDistance(chars, name.characters.prefix(c + 1), limit: best - 1)) }
        return best <= limit ? 420 - best * 100 : 0
    }

    private static func subsequenceScore(_ q: [Character], _ t: [Character]) -> Int? {
        guard q.count <= t.count else { return nil }
        var qi = 0, run = 0, bonus = 0
        for ti in 0..<t.count {
            if qi < q.count && t[ti] == q[qi] {
                qi += 1; run += 1; bonus += run * 6
                if ti == 0 || t[ti - 1] == " " || t[ti - 1] == "-" { bonus += 15 }
            } else { run = 0 }
        }
        return qi == q.count ? 450 + min(bonus, 100) + max(0, 50 - (t.count - q.count)) : nil
    }

    private static func editDistance(_ q: [Character], _ t: ArraySlice<Character>, limit: Int) -> Int {
        let out = limit + 1, len = t.count
        guard abs(q.count - len) <= limit else { return out }
        guard len > 0 else { return q.count }
        var prev2 = Array(repeating: out, count: len + 1), prev = Array(0...len), cur = prev2
        let s = t.startIndex
        for i in 1...q.count {
            let lo = max(1, i - limit), hi = min(len, i + limit)
            cur[lo - 1] = lo == 1 ? i : out
            if hi < len { cur[hi + 1] = out }
            for j in lo...hi {
                let cost = q[i - 1] == t[s + j - 1] ? 0 : 1
                var v = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                if i > 1 && j > 1 && q[i - 1] == t[s + j - 2] && q[i - 2] == t[s + j - 1] { v = min(v, prev2[j - 2] + cost) }
                cur[j] = v
            }
            swap(&prev2, &prev); swap(&prev, &cur)
        }
        return min(prev[len], out)
    }
}
