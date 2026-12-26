//
//  JsonApiClient+Decoding.swift
//  StudIpCore (JsonApi sub-module)
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Static helpers used by ``JsonApiClient`` – all `self`-free so they can
//  be called from the pagination closure without an actor-reentrancy
//  roundtrip. Split out into this extension to keep the actor body
//  itself under the file-length limit.
//
//  Sections:
//    - URL construction (`buildURL`)
//    - Document + resource decoding (`decodeDocument`, `decodeResource`)
//    - Body diagnostics + 4xx/5xx error parsing
//    - Date helpers (ISO 8601 with / without fractional seconds)
//    - `DecodingError` formatter (PII-safe)
//    - Write-body encoder + multipart helpers
//

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

extension JsonApiClient {
    // MARK: - URL construction

    /// Builds the final URL for a request. Static so the pagination closure
    /// does not need an actor-reentrancy roundtrip.
    static func buildURL(
        base: URL,
        path: String,
        filters: [String: String],
        includes: [String],
        pageSize: Int?,
        sort: String? = nil,
        fields: [String: [String]] = [:]
    ) throws -> URL {
        let target = base.appendingPathComponent(path)
        guard var components = URLComponents(url: target, resolvingAgainstBaseURL: true) else {
            throw JsonApiError(
                status: -1,
                code: "url_build",
                title: "Building the URL failed",
                detail: "URLComponents could not parse '\(path)'"
            )
        }

        var items: [URLQueryItem] = []
        for (key, value) in filters.sorted(by: { $0.key < $1.key }) {
            items.append(URLQueryItem(name: "filter[\(key)]", value: value))
        }
        if includes.isNotEmpty {
            items.append(URLQueryItem(
                name: "include",
                value: includes.joined(separator: ",")
            ))
        }
        if let sort {
            items.append(URLQueryItem(name: "sort", value: sort))
        }
        for (type, names) in fields.sorted(by: { $0.key < $1.key }) {
            items.append(URLQueryItem(name: "fields[\(type)]", value: names.joined(separator: ",")))
        }
        if let pageSize {
            // Stud.IP uses `page[limit]` (+ `page[offset]` for subsequent
            // pages via `links.next`), NOT the JSON:API-standard `page[size]`.
            // `users/me/events` rejects `page[size]` with
            // `400 Page parameter size is not allowed.`.
            items.append(URLQueryItem(name: "page[limit]", value: String(pageSize)))
        }
        components.queryItems = items.isEmpty ? nil : items
        // A literal `+` (ISO 8601 offsets) must travel as `%2B`; PHP reads a
        // bare plus in a query as a space and rejects the timestamp.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")

        guard let url = components.url else {
            throw JsonApiError(
                status: -1,
                code: "url_build",
                title: "Building the URL failed",
                detail: "URLComponents.url == nil"
            )
        }
        return url
    }

    // MARK: - Document + resource decoding

    static func decodeDocument<R: JsonApiResource>(
        _ resource: R.Type,
        from data: Data
    ) throws -> JsonApiDocument<R> {
        let raw: [String: Any]
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw JsonApiError(
                    status: -1,
                    code: "decode",
                    title: "Top-level JSON is not an object",
                    detail: self.bodyDiagnostic(data)
                )
            }
            raw = parsed
        } catch let error as JsonApiError {
            throw error
        } catch {
            throw JsonApiError(
                status: -1,
                code: "decode",
                title: "JSON not parsable",
                detail: "\(error.localizedDescription) – \(self.bodyDiagnostic(data))"
            )
        }

        let payload: JsonApiDocument<R>.Payload
        if let single = raw["data"] as? [String: Any] {
            payload = try .single(self.decodeResource(R.self, from: single))
        } else if let array = raw["data"] as? [[String: Any]] {
            payload = try .collection(array.map { try self.decodeResource(R.self, from: $0) })
        } else {
            throw JsonApiError(
                status: -1,
                code: "decode",
                title: "data field missing or of the wrong type"
            )
        }

        var links: JsonApiLinks?
        if let linksDict = raw["links"] as? [String: Any] {
            links = JsonApiLinks(
                selfLink: linksDict["self"] as? String,
                first: linksDict["first"] as? String,
                next: linksDict["next"] as? String,
                last: linksDict["last"] as? String,
                prev: linksDict["prev"] as? String
            )
        }

        // Top-level `included` (compound documents from `?include=…`).
        // Surfaced so callers can resolve
        // relationships (e.g. a course-membership's user → display name)
        // without an extra round-trip per related resource.
        var included: [AnyJsonApiResource] = []
        if let rawIncluded = raw["included"] as? [[String: Any]] {
            included = rawIncluded.compactMap { Self.decodeAnyResource(from: $0) }
        }

        let meta = (raw["meta"] as? [String: Any])?.mapValues { Self.jsonToAnyValue($0) }
        return JsonApiDocument(data: payload, included: included, links: links, meta: meta)
    }

    /// Loosely decodes any JSON:API resource object (used for `included`
    /// entries whose concrete Swift type the caller does not model). Keeps
    /// `type` + `id` + a best-effort attribute map.
    static func decodeAnyResource(from dict: [String: Any]) -> AnyJsonApiResource? {
        guard let type = dict["type"] as? String, let id = dict["id"] as? String else {
            return nil
        }
        let attrs = (dict["attributes"] as? [String: Any]) ?? [:]
        let meta = (dict["meta"] as? [String: Any])?.mapValues { Self.jsonToAnyValue($0) }
        // Surface relationships too, so callers resolving an `included`
        // resource (e.g. a reaction's `posting` / `user`) can read the linked
        // id without an extra round-trip.
        let rels = (dict["relationships"] as? [String: Any])?.mapValues { Self.jsonToAnyValue($0) }
        return AnyJsonApiResource(
            type: type,
            id: id,
            rawAttributes: attrs.mapValues { Self.jsonToAnyValue($0) },
            rawRelationships: rels,
            rawMeta: meta
        )
    }

    /// Maps a raw `JSONSerialization` value onto an ``AnyJsonApiValue``.
    /// `NSNumber` is disambiguated into boolean / integer / double via its
    /// underlying CoreFoundation type so booleans don't collapse to `1/0`.
    static func jsonToAnyValue(_ value: Any) -> AnyJsonApiValue {
        switch value {
        case let string as String:
            return .string(string)
        case let number as NSNumber:
            if Self.isBoolean(number) {
                return .boolean(number.boolValue)
            }
            let objCType = String(cString: number.objCType)
            if objCType == "d" || objCType == "f" {
                return .double(number.doubleValue)
            }
            return .integer(number.intValue)
        case is NSNull:
            return .null
        case let array as [Any]:
            return .array(array.map { Self.jsonToAnyValue($0) })
        case let object as [String: Any]:
            return .object(object.mapValues { Self.jsonToAnyValue($0) })
        default:
            return .null
        }
    }

    /// Whether `JSONSerialization` produced `number` from a JSON boolean.
    private static func isBoolean(_ number: NSNumber) -> Bool {
        #if canImport(Darwin)
            CFGetTypeID(number) == CFBooleanGetTypeID()
        #else
            ["c", "B"].contains(String(cString: number.objCType))
        #endif
    }

    static func decodeResource<R: JsonApiResource>(
        _ resource: R.Type,
        from dict: [String: Any]
    ) throws -> R {
        let flat = Self.flattenResourceDict(dict)
        let bytes = try Self.serializeFlat(flat)
        let decoder = Self.makeResourceDecoder()
        do {
            return try decoder.decode(R.self, from: bytes)
        } catch let error as DecodingError {
            throw Self.decoderError(for: R.self, error: error, flatKeys: flat.keys)
        } catch {
            throw JsonApiError(
                status: -1,
                code: "decode",
                title: "Decoding failed for resource '\(R.type)'",
                detail: error.localizedDescription
            )
        }
    }

    /// Flattens a JSON:API resource dict into the shape concrete `JsonApiResource`
    /// types decode from.
    ///
    /// JSON:API places `id` / `type` at the top level and `attributes` /
    /// `relationships` / `meta` as sub-objects. Resource types expect a flat
    /// dictionary, e.g.:
    ///
    ///     {"type":"course-events","id":"x",
    ///      "attributes":{"title":"…","start":"…"},
    ///      "relationships":{"owner":{"data":{"type":"courses","id":"c1"}}}}
    ///
    /// becomes
    ///
    ///     {"id":"x","title":"…","start":"…",
    ///      "owner-id":"c1","owner-type":"courses"}
    ///
    /// Conflict resolution: attributes win over relationship-derived keys
    /// (`<rel>-id`, `<rel>-type`) and meta-derived keys (`meta-<key>`).
    private static func flattenResourceDict(_ dict: [String: Any]) -> [String: Any] {
        var flat: [String: Any] = [:]
        if let id = dict["id"] {
            flat["id"] = id
        }
        if let attrs = dict["attributes"] as? [String: Any] {
            flat.merge(attrs) { _, new in new }
        }
        if let rels = dict["relationships"] as? [String: Any] {
            Self.mergeRelationships(rels, into: &flat)
            Self.mergeRelationshipLinkMeta(rels, into: &flat)
        }
        if let meta = dict["meta"] as? [String: Any] {
            Self.mergeMeta(meta, prefix: "meta-", into: &flat)
        }
        return flat
    }

    private static func mergeRelationships(_ rels: [String: Any], into flat: inout [String: Any]) {
        for (relName, relValue) in rels {
            guard
                let relDict = relValue as? [String: Any],
                let relData = relDict["data"] as? [String: Any]
            else { continue }
            let idKey = "\(relName)-id"
            let typeKey = "\(relName)-type"
            if let relId = relData["id"] as? String, flat[idKey] == nil {
                flat[idKey] = relId
            }
            if let relType = relData["type"] as? String, flat[typeKey] == nil {
                flat[typeKey] = relType
            }
        }
    }

    /// Meta carried on a relationship's `related` link (Stud.IP puts
    /// `unseen-comments` there) becomes `<rel>-meta-<key>`.
    private static func mergeRelationshipLinkMeta(_ rels: [String: Any], into flat: inout [String: Any]) {
        for (relName, relValue) in rels {
            guard
                let relDict = relValue as? [String: Any],
                let links = relDict["links"] as? [String: Any],
                let related = links["related"] as? [String: Any],
                let meta = related["meta"] as? [String: Any]
            else { continue }
            Self.mergeMeta(meta, prefix: "\(relName)-meta-", into: &flat)
        }
    }

    /// Adds `meta` under prefixed keys; a key already taken wins.
    private static func mergeMeta(_ meta: [String: Any], prefix: String, into flat: inout [String: Any]) {
        for (key, value) in meta where flat[prefix + key] == nil {
            flat[prefix + key] = value
        }
    }

    private static func serializeFlat(_ flat: [String: Any]) throws -> Data {
        do {
            return try JSONSerialization.data(withJSONObject: flat, options: [])
        } catch {
            throw JsonApiError(
                status: -1,
                code: "decode",
                title: "Re-serialisation failed",
                detail: error.localizedDescription
            )
        }
    }

    /// JSON decoder pre-configured for Stud.IP 6.2 resource payloads.
    ///
    /// Stud.IP 6.2 inconsistently serializes timestamps. Most schemas use
    /// `date('c', ...)` → ISO 8601 string (`2026-05-02T10:00:00+02:00`),
    /// some endpoints / test fixtures use Unix epoch numbers (e.g.
    /// `mkdate: 1714563600`). The dual-mode strategy accepts both – robust
    /// against any current or future Stud.IP-endpoint inconsistency.
    private static func makeResourceDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            try Self.decodeDualModeDate(from: decoder)
        }
        return decoder
    }

    /// Epoch seconds of the years 1 to 9999. A date outside, or one that is not
    /// finite, is a broken value: later conversions to `Int` would trap on it.
    private static let plausibleEpoch: ClosedRange<Double> = -62_135_596_800 ... 253_402_300_799

    private static func decodeDualModeDate(from decoder: Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        if let seconds = try? container.decode(Double.self) {
            return try Self.epochDate(seconds, in: container)
        }
        if let raw = try? container.decode(String.self) {
            if let parsed = Self.iso8601WithFractional.date(from: raw)
                ?? Self.iso8601NoFractional.date(from: raw) {
                return try Self.epochDate(parsed.timeIntervalSince1970, in: container)
            }
            if let seconds = Double(raw) {
                return try Self.epochDate(seconds, in: container)
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Date string '\(raw)' matches neither ISO 8601 nor a numeric epoch"
            )
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Date value is neither a number nor a string"
        )
    }

    private static func epochDate(_ seconds: Double, in container: SingleValueDecodingContainer) throws -> Date {
        guard self.plausibleEpoch.contains(seconds) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Date is not a plausible point in time"
            )
        }
        return Date(timeIntervalSince1970: seconds)
    }

    /// Build a rich `JsonApiError` from a `DecodingError`, with the available
    /// top-level keys appended on `keyNotFound` failures. PII-safe – only
    /// field names, never values, max 25 keys.
    private static func decoderError<R: JsonApiResource>(
        for resource: R.Type,
        error: DecodingError,
        flatKeys: Dictionary<String, Any>.Keys
    ) -> JsonApiError {
        var detail = Self.describe(decodingError: error)
        if case .keyNotFound = error {
            let keys = flatKeys.sorted().prefix(25).joined(separator: ",")
            detail += " availableKeys=[\(keys)]"
        }
        return JsonApiError(
            status: -1,
            code: "decode",
            title: "Decoding failed for resource '\(R.type)'",
            detail: detail
        )
    }

    // MARK: - Body diagnostics + error parsing

    /// Diagnostic helper: first ~200 bytes of the response body as a UTF-8
    /// string, plus body length. Attached to decoder error messages so the
    /// maintainer sees from the error log what Stud.IP actually returned
    /// (HTML fallback page vs. empty body vs. genuinely malformed JSON).
    /// Hard-truncated at 200 bytes – no PII leakage for large responses.
    private static func bodyDiagnostic(_ data: Data) -> String {
        let limit = 200
        let prefix = data.prefix(limit)
        let snippet = String(data: prefix, encoding: .utf8)
            ?? "<\(prefix.count)B not UTF-8>"
        let suffix = data.count > limit ? "…" : ""
        return "body[\(data.count)B]: \(snippet)\(suffix)"
    }

    static func parseError(status: Int, data: Data, retryAfter: TimeInterval? = nil) -> JsonApiError {
        guard
            data.isNotEmpty,
            let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let errors = raw["errors"] as? [[String: Any]],
            let first = errors.first
        else {
            return JsonApiError(
                status: status,
                code: nil,
                title: HTTPURLResponse.localizedString(forStatusCode: status),
                detail: nil,
                source: nil,
                retryAfter: retryAfter
            )
        }

        var source: [String: String]?
        if let src = first["source"] as? [String: Any] {
            source = src.compactMapValues { $0 as? String }
        }
        return JsonApiError(
            status: status,
            code: first["code"] as? String,
            title: first["title"] as? String,
            detail: first["detail"] as? String,
            source: source,
            retryAfter: retryAfter,
            reference: Self.errorReference(first["id"])
        )
    }

    /// The error reference from `errors[0].id`: the plugin writes a 10-char
    /// hex token there for an error of its own category. Anything else (a
    /// resource id, a differently shaped id, or none) is not a reference and
    /// is dropped, so the app only ever shows the operator a token it can
    /// actually find in the log.
    private static func errorReference(_ raw: Any?) -> String? {
        guard let value = raw as? String, value.count == 10,
              value.allSatisfy(\.isHexDigit)
        else { return nil }
        return value
    }

    /// Parses a `Retry-After` header value: either delay seconds (`"30"`)
    /// or an HTTP date. Returns the wait in seconds, never negative; `nil`
    /// when the header is absent or unparseable. Capped at
    /// ``maxRetryAfterSeconds``: the value travels on in the error, and a
    /// server-chosen `Int.max` must not reach any conversion that can trap.
    static func parseRetryAfter(_ value: String?, now: Date = Date()) -> TimeInterval? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespaces), trimmed.isNotEmpty else { return nil }
        if let seconds = Int(trimmed) { return min(TimeInterval(max(0, seconds)), self.maxRetryAfterSeconds) }
        guard let date = self.parseHttpDate(trimmed) else { return nil }
        return min(max(0, date.timeIntervalSince(now)), self.maxRetryAfterSeconds)
    }

    /// A date in an HTTP header, e.g. `Sat, 19 Sep 2026 10:00:00 GMT`.
    public static func parseHttpDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value)
    }

    /// One day – far beyond any wait the sync layer honours, small enough
    /// for every integer conversion.
    static let maxRetryAfterSeconds: TimeInterval = 86_400

    // MARK: - Date / decode-error helpers

    /// ISO 8601 with fractional seconds (`2024-05-04T12:34:56.789Z`).
    static let iso8601WithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// ISO 8601 without fractional seconds (`2024-05-04T12:34:56+02:00`),
    /// the default Stud.IP 6.2 emits via `date('c', ...)`.
    static let iso8601NoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Formats a `DecodingError` into a single PII-safe diagnostic line
    /// with the failure mode, the JSON coding path (= field name), and
    /// the type-mismatch specifics. No JSON values are interpolated –
    /// only field names and Swift type names.
    private static func describe(decodingError error: DecodingError) -> String {
        switch error {
        case let .typeMismatch(type, ctx):
            return "typeMismatch expected=\(type) at=\(Self.path(ctx.codingPath)) reason=\(ctx.debugDescription)"
        case let .valueNotFound(type, ctx):
            return "valueNotFound expected=\(type) at=\(Self.path(ctx.codingPath)) reason=\(ctx.debugDescription)"
        case let .keyNotFound(key, ctx):
            return "keyNotFound missing=\(key.stringValue) at=\(Self.path(ctx.codingPath))"
        case let .dataCorrupted(ctx):
            return "dataCorrupted at=\(Self.path(ctx.codingPath)) reason=\(ctx.debugDescription)"
        @unknown default:
            return "unknownDecodingError: \(error.localizedDescription)"
        }
    }

    private static func path(_ keys: [CodingKey]) -> String {
        keys.map { $0.stringValue.isEmpty ? "[\($0.intValue ?? -1)]" : $0.stringValue }
            .joined(separator: ".")
    }

    // MARK: - Write-body encoder + multipart helpers

    /// Serializes a ``JsonApiWriteBody`` into the wire format
    /// `{ "data": { type, [id], attributes, [relationships] } }`.
    /// The `id` is only included when `includeId` is set (PATCH).
    static func encodeWriteBody(
        _ body: JsonApiWriteBody,
        includeId: String?
    ) throws -> Data {
        var data: [String: Any] = ["type": body.type]
        if let includeId {
            data["id"] = includeId
        }
        if body.attributes.isNotEmpty {
            data["attributes"] = body.attributes.mapValues { $0.jsonObject }
        }
        if body.relationships.isNotEmpty {
            data["relationships"] = body.relationships.mapValues { $0.jsonObject }
        }
        let envelope: [String: Any] = ["data": data]
        do {
            return try JSONSerialization.data(withJSONObject: envelope, options: [])
        } catch {
            throw JsonApiError(
                status: -1,
                code: "encode",
                title: "Serialising the request body failed",
                detail: error.localizedDescription
            )
        }
    }

    /// Builds the multipart body for ``upload(_:multipart:at:)``. Produces
    /// exactly one part with the form field name `"file"` (Stud.IP
    /// convention) and closes with `--<boundary>--\r\n`.
    static func encodeMultipart(
        _ payload: MultipartUpload,
        boundary: String
    ) -> Data {
        let crlf = "\r\n"
        var data = Data()
        data.append(Data("--\(boundary)\(crlf)".utf8))
        // Double-quote the filename – RFC 7578 §4.2 – and escape a quote in
        // it the way browsers do; CRLF was already rejected upstream
        // (`upload(_:…)`).
        let filename = payload.filename.replacingOccurrences(of: "\"", with: "%22")
        data.append(Data(
            #"Content-Disposition: form-data; name="file"; filename="\#(filename)""#.utf8
        ))
        data.append(Data(crlf.utf8))
        data.append(Data("Content-Type: \(payload.mimeType)\(crlf)\(crlf)".utf8))
        data.append(payload.fileData)
        data.append(Data(crlf.utf8))
        data.append(Data("--\(boundary)--\(crlf)".utf8))
        return data
    }

    /// Percent-encoding for the `Slug` header (Stud.IP upload convention).
    /// Allow-list: URL-path-allowed (RFC 3986); every byte outside becomes
    /// `%HH`. This lands spaces, umlauts, and other special characters
    /// safely in the header without header mangling.
    static func slugEncode(_ filename: String) -> String {
        // `.urlPathAllowed` excludes CR/LF (already rejected earlier) and
        // converts `<space>` to `%20`. `addingPercentEncoding(...)` only
        // returns nil for non-convertible strings – impossible for UTF-8;
        // the `filename` fallback is safe (ASCII range only).
        filename.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? filename
    }
}
