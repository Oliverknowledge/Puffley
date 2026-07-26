import Foundation

/// JSON serialisation for `ExportBundle` — ISO-8601 dates, pretty, sorted keys
/// (contract §3). The decode side exists so the round-trip contract (encode →
/// decode → `==` source) is testable without the filesystem.
public enum JSONExporter {
    /// Encodes one `ExportBundle` with `.iso8601` dates and stable, readable
    /// output (`[.prettyPrinted, .sortedKeys]`) — contract §3.
    public static func encode(_ bundle: ExportBundle) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(bundle)
    }

    /// Decodes data produced by `encode` back to an `ExportBundle`. Using the
    /// matching `.iso8601` strategy makes encode → decode round-trip `==` the
    /// source bundle (contract §3, the round-trip contract).
    public static func decode(_ data: Data) throws -> ExportBundle {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ExportBundle.self, from: data)
    }
}
