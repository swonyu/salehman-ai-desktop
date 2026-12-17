import Foundation

// MARK: - Journal CSV export

enum StockSageJournalCSV {
    nonisolated static let header =
        "symbol,side,entry,stop,target,shares,openedAt,exitPrice,closedAt,realizedR,note"

    nonisolated static func csv(_ trades: [TradeRecord]) -> String {
        let iso = ISO8601DateFormatter()
        var rows = [header]
        for t in trades {
            var f: [String] = []
            f.append(t.symbol)
            f.append(t.side.rawValue)
            f.append(String(t.entry))
            f.append(String(t.stop))
            f.append(t.target.map { String($0) } ?? "")
            f.append(String(t.shares))
            f.append(iso.string(from: t.openedAt))
            f.append(t.exitPrice.map { String($0) } ?? "")
            f.append(t.closedAt.map { iso.string(from: $0) } ?? "")
            f.append(t.realizedR.map { String($0) } ?? "")
            f.append(t.note ?? "")
            rows.append(f.map(escape).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    nonisolated static func escape(_ field: String) -> String {
        guard field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r")
        else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
