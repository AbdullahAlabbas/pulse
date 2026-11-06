import Foundation

/// Anthropic API list prices, used to estimate what Claude Code usage would cost at API rates.
enum ClaudePricing {
    /// US dollars per million tokens.
    struct Rate {
        let input: Double
        let output: Double
        let cacheRead: Double
    }

    /// Longest prefixes first, so `claude-opus-5-5` doesn't match `claude-opus-5`.
    /// Models missing here are counted in tokens but left out of cost totals rather than guessed.
    private static let rates: [(prefix: String, rate: Rate)] = [
        ("claude-fable-5-1", Rate(input: 10, output: 50, cacheRead: 0.25)),
        ("claude-mythos-5-1", Rate(input: 10, output: 50, cacheRead: 0.25)),
        ("claude-opus-5-5", Rate(input: 4, output: 20, cacheRead: 0.20)),
        ("claude-opus-4-8", Rate(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-opus-4-7", Rate(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-opus-4-6", Rate(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-sonnet-4-6", Rate(input: 3, output: 15, cacheRead: 0.30)),
        ("claude-haiku-4-5", Rate(input: 1, output: 5, cacheRead: 0.10)),
        ("claude-fable-5", Rate(input: 10, output: 50, cacheRead: 1.0)),
        ("claude-mythos-5", Rate(input: 10, output: 50, cacheRead: 1.0)),
        ("claude-opus-5", Rate(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-sonnet-5", Rate(input: 2, output: 10, cacheRead: 0.20)),
    ]

    static func rate(for model: String) -> Rate? {
        rates.first { model.hasPrefix($0.prefix) }?.rate
    }

    /// Cost of one response's `usage` block. Cache writes cost 1.25× input for the 5-minute cache and 2× for the
    /// 1-hour cache; fast mode costs 2× standard.
    static func cost(model: String, usage: [String: Any]) -> Double? {
        guard let rate = rate(for: model) else { return nil }
        func tokens(_ key: String, in dict: [String: Any] = usage) -> Double { (dict[key] as? NSNumber)?.doubleValue ?? 0 }

        var writeCost: Double
        if let creation = usage["cache_creation"] as? [String: Any] {
            writeCost = tokens("ephemeral_5m_input_tokens", in: creation) * 1.25 + tokens("ephemeral_1h_input_tokens", in: creation) * 2
        } else {
            writeCost = tokens("cache_creation_input_tokens") * 1.25
        }
        writeCost *= rate.input

        var total = tokens("input_tokens") * rate.input + tokens("output_tokens") * rate.output
            + tokens("cache_read_input_tokens") * rate.cacheRead + writeCost
        if usage["speed"] as? String == "fast" { total *= 2 }
        return total / 1_000_000
    }

    static func totalTokens(_ usage: [String: Any]) -> Int {
        ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
            .reduce(0) { $0 + ((usage[$1] as? NSNumber)?.intValue ?? 0) }
    }
}

struct DailyCost: Identifiable, Equatable {
    let day: Date
    var cost: Double
    var tokens: Int
    var id: Date { day }
}

struct ModelCost: Identifiable, Equatable {
    let model: String
    var cost: Double
    var tokens: Int
    var isPriced: Bool
    var id: String { model }
}

struct ClaudeCostSummary: Equatable {
    /// One entry per day for the last 30 days, oldest first, including days with no usage.
    var days: [DailyCost]
    /// Models used in the last 30 days, most expensive first.
    var models: [ModelCost]

    var today: DailyCost { days.last ?? DailyCost(day: Date(), cost: 0, tokens: 0) }
    var totalCost: Double { days.reduce(0) { $0 + $1.cost } }
    var totalTokens: Int { days.reduce(0) { $0 + $1.tokens } }
    /// The model with the highest cost, and its share of the total.
    var topModel: (name: String, share: Double)? {
        guard let top = models.first(where: \.isPriced), totalCost > 0 else { return nil }
        return (top.model, top.cost / totalCost)
    }
}

/// Totals Claude Code's local session logs (`~/.claude/projects/**/*.jsonl`) by day and model.
/// Results are cached per file, so only logs that changed since the last scan are read again.
actor ClaudeCostScanner {
    static let dayCount = 30

    private struct Bucket: Codable {
        var cost = 0.0
        var tokens = 0
        var isPriced = true
    }

    private struct FileRecord: Codable {
        var size: Int64
        var modified: Double
        /// Keyed by "yyyy-MM-dd<TAB>model".
        var buckets: [String: Bucket]
    }

    private var records: [String: FileRecord] = [:]
    private var didLoadCache = false
    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private var cacheURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Pulse")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("claude-cost-cache.json")
    }

    private var logRoots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".claude/projects"), home.appendingPathComponent(".config/claude/projects")]
    }

    func scan() -> ClaudeCostSummary {
        if !didLoadCache {
            didLoadCache = true
            if let data = try? Data(contentsOf: cacheURL) {
                records = (try? JSONDecoder().decode([String: FileRecord].self, from: data)) ?? [:]
            }
        }

        // A file untouched for longer than the reporting period can't contain anything inside it.
        let oldest = Date().addingTimeInterval(-Double(Self.dayCount + 1) * 86_400)
        var present = Set<String>()
        for root in logRoots {
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { continue }
            for case let url as URL in files where url.pathExtension == "jsonl" {
                guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                      let modified = values.contentModificationDate, modified >= oldest else { continue }
                let size = Int64(values.fileSize ?? 0)
                present.insert(url.path)
                if let record = records[url.path], record.size == size, record.modified == modified.timeIntervalSince1970 { continue }
                records[url.path] = FileRecord(size: size, modified: modified.timeIntervalSince1970, buckets: parse(url))
            }
        }
        records = records.filter { present.contains($0.key) }
        if let data = try? JSONEncoder().encode(records) { try? data.write(to: cacheURL, options: .atomic) }
        return summarize()
    }

    private func parse(_ url: URL) -> [String: Bucket] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [:] }
        var buckets: [String: Bucket] = [:]
        var seen = Set<String>()
        let marker = Data("\"usage\"".utf8)

        var start = data.startIndex
        while start < data.endIndex {
            let end = data[start...].firstIndex(of: 0x0A) ?? data.endIndex
            defer { start = end < data.endIndex ? end + 1 : data.endIndex }
            let line = data[start..<end]
            guard line.range(of: marker) != nil,
                  let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  entry["type"] as? String == "assistant",
                  let message = entry["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any],
                  let model = message["model"] as? String, model.hasPrefix("claude"),
                  let timestamp = (entry["timestamp"] as? String).flatMap(ClaudeUsageAPI.parseDate) else { continue }

            // Claude Code writes one line per content block, each repeating the same usage.
            let id = "\(message["id"] as? String ?? "")|\(entry["requestId"] as? String ?? "")"
            guard seen.insert(id).inserted else { continue }

            let key = dayFormatter.string(from: timestamp) + "\t" + model
            var bucket = buckets[key] ?? Bucket()
            bucket.tokens += ClaudePricing.totalTokens(usage)
            if let cost = ClaudePricing.cost(model: model, usage: usage) { bucket.cost += cost } else { bucket.isPriced = false }
            buckets[key] = bucket
        }
        return buckets
    }

    private func summarize() -> ClaudeCostSummary {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dates = (0..<Self.dayCount).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        var days = dates.map { DailyCost(day: $0, cost: 0, tokens: 0) }
        let index = Dictionary(uniqueKeysWithValues: dates.enumerated().map { (dayFormatter.string(from: $1), $0) })
        var models: [String: ModelCost] = [:]

        for record in records.values {
            for (key, bucket) in record.buckets {
                let parts = key.split(separator: "\t", maxSplits: 1).map(String.init)
                guard parts.count == 2, let i = index[parts[0]] else { continue }
                days[i].cost += bucket.cost
                days[i].tokens += bucket.tokens
                var model = models[parts[1]] ?? ModelCost(model: parts[1], cost: 0, tokens: 0, isPriced: true)
                model.cost += bucket.cost
                model.tokens += bucket.tokens
                model.isPriced = model.isPriced && bucket.isPriced
                models[parts[1]] = model
            }
        }
        return ClaudeCostSummary(days: days, models: models.values.sorted { $0.cost > $1.cost })
    }
}
