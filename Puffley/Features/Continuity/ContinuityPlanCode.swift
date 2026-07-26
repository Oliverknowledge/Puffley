import Compression
import Foundation

/// The transport: a whole Continuity Plan carried *inside* the QR code.
///
/// `puffley://plan?v=1[&z=1]&d=<base64url>`. Nothing is fetched at scan time — there
/// is no server to be down, no token to expire, no link that keeps working after the
/// appointment, and nothing about the patient leaves the room. The code is the plan.
///
/// **Three compressions are accepted and the app is never told which by anything but
/// the bytes themselves:**
/// - `z=1` — RAW DEFLATE, no wrapper. This is what the clinician encoder emits above
///   its size threshold (`zlib.deflateRawSync`), and it is the *only* form that
///   needs the query flag, because raw DEFLATE has no magic number to sniff for.
/// - gzip — detected by its own magic bytes, accepted whether or not `z` is set.
/// - plain — base64url of the JSON, and what the DEBUG fixture emits.
///
/// Apple's `COMPRESSION_ZLIB` *is* raw DEFLATE, so both compressed forms end up in
/// the same `inflate` — gzip merely has a header to strip first.
public enum ContinuityPlanCode {

    public static let scheme = "puffley"
    public static let host = "plan"
    /// The transport version, distinct from the document's `schemaVersion`: this
    /// says how to get the bytes out, that says what the bytes mean.
    public static let wireVersion = "1"
    /// `z=1` means the payload was raw-deflated before base64url.
    public static let deflateFlag = "z"

    /// What the URL carried, separated from how to read it.
    struct Envelope: Equatable {
        let payload: String
        /// Raw DEFLATE with no gzip wrapper — signalled, never sniffed.
        let rawDeflated: Bool
    }

    /// A QR code holds ~3 KB of binary at the outer limit, so a code claiming much
    /// more than that never came from a QR. Refused before any decoding work.
    static let maximumPayloadCharacters = 16_384

    /// Decode anything a person might hand the app: the scanned URL, or the `d=`
    /// payload pasted on its own. In DEBUG, raw plan JSON is also accepted so the
    /// simulator path can be driven without a clinician tool present.
    public static func decode(_ raw: String) throws -> ContinuityPlan {
        let json = try json(from: try envelope(from: raw))
        // The encoder ships a key-compacted document to fit a QR. Expanding it here
        // rather than in the decoder means the schema decoder stays the single place
        // that validates, and both wire forms are held to identical rules.
        return try ContinuityPlanDecoder.decode(try ContinuityPlanWire.schemaJSON(from: json))
    }

    /// The plan JSON, undoing base64url and whichever compression was used.
    static func json(from envelope: Envelope) throws -> Data {
        guard envelope.payload.count <= maximumPayloadCharacters else {
            throw ContinuityPlanError.payloadTooLarge
        }
        guard let bytes = base64URLDecode(envelope.payload) else {
            throw ContinuityPlanError.undecodablePayload
        }
        if envelope.rawDeflated {
            // No header to strip: `z=1` is the whole signal, which is why it has to
            // be a query parameter rather than something sniffed out of the bytes.
            guard let inflated = inflate(bytes) else { throw ContinuityPlanError.undecodablePayload }
            return inflated
        }
        guard isGzipped(bytes) else { return bytes }
        guard let inflated = gunzip(bytes) else { throw ContinuityPlanError.undecodablePayload }
        return inflated
    }

    /// The `d=` payload, from whichever form the string arrived in.
    ///
    /// **Whitespace anywhere is discarded, not just at the ends.** The clinician
    /// screen shows the code as selectable text, and text copied out of a browser
    /// arrives soft-wrapped as often as not — a line break in the middle of a
    /// base64url run is a paste artefact, never part of the code. Neither a URL nor
    /// a base64url payload can legitimately contain a space, so removing them can
    /// only rescue a paste, never change what one means.
    static func envelope(from raw: String) throws -> Envelope {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ContinuityPlanError.notAPlanCode }

        #if DEBUG
        // A demo affordance, DEBUG-only: raw JSON pasted straight in, re-wrapped so
        // it takes exactly the same validation path as a scanned code. Whitespace is
        // left alone here — inside a JSON string it is content. Release builds accept
        // plan codes and nothing else.
        if trimmed.hasPrefix("{") {
            return Envelope(payload: base64URLEncode(Data(trimmed.utf8)), rawDeflated: false)
        }
        #endif

        let compact = String(trimmed.filter { !$0.isWhitespace })
        guard compact.contains("://") else {
            // A bare payload, pasted without the URL around it. Still has to survive
            // every check below, so this is convenience, not a second door. There is
            // no `z` flag to read, so only the self-describing forms are reachable
            // this way — a raw-deflated payload must arrive inside its URL.
            return Envelope(payload: compact, rawDeflated: false)
        }
        // It is a URL, so it has to be *the* URL. A link to somewhere else is a
        // different failure from an unreadable payload, and the person is told which.
        guard compact.lowercased().hasPrefix("\(scheme)://"),
              let components = URLComponents(string: compact),
              components.host?.lowercased() == host else {
            throw ContinuityPlanError.notAPlanCode
        }
        let items = components.queryItems ?? []
        // An absent `v` is treated as v1: the first clinician build shipped before
        // the parameter existed. A *present* one that disagrees is refused.
        if let version = items.first(where: { $0.name == "v" })?.value, version != wireVersion {
            throw ContinuityPlanError.unsupportedVersion(found: version)
        }
        guard let payload = items.first(where: { $0.name == "d" })?.value, !payload.isEmpty else {
            throw ContinuityPlanError.notAPlanCode
        }
        let rawDeflated = items.first(where: { $0.name == deflateFlag })?.value == "1"
        return Envelope(payload: payload, rawDeflated: rawDeflated)
    }

    /// The code for a plan JSON document — used by the DEBUG fixture and by previews
    /// so the paste path can be exercised with no clinician tool in the room.
    public static func makeCode(json: Data) -> String {
        "\(scheme)://\(host)?v=\(wireVersion)&d=\(base64URLEncode(json))"
    }

    // MARK: - base64url

    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Padding is optional in base64url, so it is restored before decoding.
    static func base64URLDecode(_ string: String) -> Data? {
        var s = string.replacingOccurrences(of: "-", with: "+")
                      .replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder > 0 { s += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: s)
    }

    // MARK: - gzip

    static func isGzipped(_ data: Data) -> Bool {
        data.count > 2 && data[data.startIndex] == 0x1f && data[data.startIndex + 1] == 0x8b
    }

    /// Strip the gzip wrapper and inflate the raw DEFLATE stream inside it. Apple's
    /// `COMPRESSION_ZLIB` *is* raw DEFLATE, so the header has to come off by hand.
    /// Returns `nil` on any malformation — a plan that will not inflate is refused,
    /// never half-read.
    static func gunzip(_ data: Data) -> Data? {
        guard let start = deflateStart(of: data) else { return nil }
        return inflate(data[start...])
    }

    /// Offset of the DEFLATE stream, after the fixed 10-byte header and whichever
    /// optional fields the FLG byte announces (RFC 1952 §2.3).
    private static func deflateStart(of data: Data) -> Data.Index? {
        let base = data.startIndex
        guard data.count > 10, data[base + 2] == 0x08 else { return nil }   // CM must be DEFLATE
        let flags = data[base + 3]
        var i = base + 10

        func advance(by n: Int) -> Bool {
            guard data.index(i, offsetBy: n, limitedBy: data.endIndex) != nil else { return false }
            i += n
            return true
        }
        if flags & 0b0000_0100 != 0 {                                       // FEXTRA
            guard i + 2 <= data.endIndex else { return nil }
            let length = Int(data[i]) | Int(data[i + 1]) << 8
            guard advance(by: 2 + length) else { return nil }
        }
        for bit in [UInt8(0b0000_1000), UInt8(0b0001_0000)] where flags & bit != 0 {   // FNAME, FCOMMENT
            guard let terminator = data[i...].firstIndex(of: 0) else { return nil }
            i = terminator + 1
        }
        if flags & 0b0000_0010 != 0, !advance(by: 2) { return nil }         // FHCRC
        return i < data.endIndex ? i : nil
    }

    private static func inflate(_ deflated: Data) -> Data? {
        let bufferSize = 32_768
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
                == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(stream) }

        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { destination.deallocate() }

        var output = Data()
        let completed = Data(deflated).withUnsafeBytes { raw -> Bool in
            guard let source = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            stream.pointee.src_ptr = source
            stream.pointee.src_size = raw.count
            var status = COMPRESSION_STATUS_OK
            repeat {
                stream.pointee.dst_ptr = destination
                stream.pointee.dst_size = bufferSize
                status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                guard status == COMPRESSION_STATUS_OK || status == COMPRESSION_STATUS_END else { return false }
                output.append(destination, count: bufferSize - stream.pointee.dst_size)
                // A compressed payload that expands past the document ceiling is
                // refused mid-flight rather than after it has been materialised.
                guard output.count <= ContinuityPlanDecoder.maximumJSONBytes else { return false }
            } while status == COMPRESSION_STATUS_OK
            return true
        }
        return completed ? output : nil
    }
}
