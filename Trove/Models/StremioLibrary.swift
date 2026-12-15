import Foundation

/// One entry of a Stremio account's `libraryItem` datastore. Stremio keeps library membership
/// and watch progress in the same record: `temp` items are watched-but-not-saved, `removed`
/// items are tombstones, and `state` carries the resume point. Times are in milliseconds.
struct RemoteLibraryItem: Codable, Sendable {
    var id: String
    var name: String
    var type: String
    var poster: String?
    var posterShape: String?
    var removed: Bool
    var temp: Bool
    var ctime: Date?
    var mtime: Date?
    var state: State
    /// Top-level fields Stremio sends that Trove doesn't model (e.g. `behaviorHints`), carried through a
    /// push untouched so writing a record never strips them.
    var extras: [String: JSONValue] = [:]

    struct State: Codable, Sendable {
        var lastWatched: Date?
        var timeWatched: Int
        var timeOffset: Int
        var overallTimeWatched: Int
        var timesWatched: Int
        var flaggedWatched: Int
        var duration: Int
        var videoId: String?
        /// Stremio's bitfield of watched episodes. Trove can't build one, so it is passed through untouched.
        var watched: String?
        var noNotif: Bool
        /// State fields Trove doesn't model (e.g. `last_vid_released`), carried through a push untouched.
        var extras: [String: JSONValue] = [:]

        static let empty = State(lastWatched: nil, timeWatched: 0, timeOffset: 0, overallTimeWatched: 0, timesWatched: 0,
                                 flaggedWatched: 0, duration: 0, videoId: nil, watched: nil, noNotif: false)

        enum CodingKeys: String, CodingKey {
            case lastWatched, timeWatched, timeOffset, overallTimeWatched, timesWatched, flaggedWatched, duration
            case videoId = "video_id"
            case watched, noNotif
        }

        init(lastWatched: Date?, timeWatched: Int, timeOffset: Int, overallTimeWatched: Int, timesWatched: Int,
             flaggedWatched: Int, duration: Int, videoId: String?, watched: String?, noNotif: Bool) {
            self.lastWatched = lastWatched; self.timeWatched = timeWatched; self.timeOffset = timeOffset
            self.overallTimeWatched = overallTimeWatched; self.timesWatched = timesWatched
            self.flaggedWatched = flaggedWatched; self.duration = duration; self.videoId = videoId
            self.watched = watched; self.noNotif = noNotif
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            lastWatched = Self.date(c, .lastWatched)
            timeWatched = Self.number(c, .timeWatched)
            timeOffset = Self.number(c, .timeOffset)
            overallTimeWatched = Self.number(c, .overallTimeWatched)
            timesWatched = Self.number(c, .timesWatched)
            flaggedWatched = Self.number(c, .flaggedWatched)
            duration = Self.number(c, .duration)
            videoId = try? c.decodeIfPresent(String.self, forKey: .videoId)
            watched = try? c.decodeIfPresent(String.self, forKey: .watched)
            noNotif = (try? c.decodeIfPresent(Bool.self, forKey: .noNotif)) ?? false
            extras = RemoteLibraryItem.capturingExtras(from: decoder, known: Self.knownKeys)
        }

        /// Raw JSON keys this struct models; everything else is kept in `extras`.
        private static let knownKeys: Set<String> = ["lastWatched", "timeWatched", "timeOffset", "overallTimeWatched",
            "timesWatched", "flaggedWatched", "duration", "video_id", "watched", "noNotif"]

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(lastWatched.map(RemoteLibraryItem.format), forKey: .lastWatched)
            try c.encode(timeWatched, forKey: .timeWatched)
            try c.encode(timeOffset, forKey: .timeOffset)
            try c.encode(overallTimeWatched, forKey: .overallTimeWatched)
            try c.encode(timesWatched, forKey: .timesWatched)
            try c.encode(flaggedWatched, forKey: .flaggedWatched)
            try c.encode(duration, forKey: .duration)
            try c.encode(videoId, forKey: .videoId)
            try c.encode(watched, forKey: .watched)
            try c.encode(noNotif, forKey: .noNotif)
            RemoteLibraryItem.emitExtras(extras, to: encoder)
        }

        private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> Int {
            if let i = try? c.decodeIfPresent(Int.self, forKey: k) { return i }
            if let d = try? c.decodeIfPresent(Double.self, forKey: k) { return Int(d) }
            return 0
        }
        private static func date(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> Date? {
            (try? c.decodeIfPresent(String.self, forKey: k)).flatMap { $0 }.flatMap(RemoteLibraryItem.parse)
        }
    }

    enum CodingKeys: String, CodingKey {
        case id = "_id", name, type, poster, posterShape, removed, temp
        case ctime = "_ctime", mtime = "_mtime", state
    }

    init(id: String, name: String, type: String, poster: String?, removed: Bool, temp: Bool,
         ctime: Date?, mtime: Date?, state: State) {
        self.id = id; self.name = name; self.type = type; self.poster = poster; self.posterShape = "poster"
        self.removed = removed; self.temp = temp; self.ctime = ctime; self.mtime = mtime; self.state = state
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? "movie"
        poster = (try? c.decodeIfPresent(String.self, forKey: .poster)) ?? nil
        posterShape = (try? c.decodeIfPresent(String.self, forKey: .posterShape)) ?? nil
        removed = (try? c.decodeIfPresent(Bool.self, forKey: .removed)) ?? false
        temp = (try? c.decodeIfPresent(Bool.self, forKey: .temp)) ?? false
        ctime = (try? c.decodeIfPresent(String.self, forKey: .ctime)).flatMap { $0 }.flatMap(Self.parse)
        mtime = (try? c.decodeIfPresent(String.self, forKey: .mtime)).flatMap { $0 }.flatMap(Self.parse)
        state = (try? c.decodeIfPresent(State.self, forKey: .state)) ?? .empty
        extras = Self.capturingExtras(from: decoder, known: Self.knownKeys)
    }

    /// Raw JSON keys this struct models; everything else is kept in `extras`.
    private static let knownKeys: Set<String> = ["_id", "name", "type", "poster", "posterShape", "removed", "temp",
                                                 "_ctime", "_mtime", "state"]

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        try c.encode(poster, forKey: .poster)
        try c.encode(posterShape ?? "poster", forKey: .posterShape)
        try c.encode(removed, forKey: .removed)
        try c.encode(temp, forKey: .temp)
        try c.encode(ctime.map(Self.format), forKey: .ctime)
        try c.encode(mtime.map(Self.format), forKey: .mtime)
        try c.encode(state, forKey: .state)
        Self.emitExtras(extras, to: encoder)
    }

    /// Decodes every key not in `known` into a `JSONValue` map, so a push can re-send unmodeled fields verbatim.
    static func capturingExtras(from decoder: Decoder, known: Set<String>) -> [String: JSONValue] {
        guard let dyn = try? decoder.container(keyedBy: DynamicCodingKey.self) else { return [:] }
        var out: [String: JSONValue] = [:]
        for key in dyn.allKeys where !known.contains(key.stringValue) {
            if let v = try? dyn.decode(JSONValue.self, forKey: key) { out[key.stringValue] = v }
        }
        return out
    }

    /// Writes carried-through fields back into the same object alongside the modeled keys.
    static func emitExtras(_ extras: [String: JSONValue], to encoder: Encoder) {
        guard !extras.isEmpty else { return }
        var dyn = encoder.container(keyedBy: DynamicCodingKey.self)
        for (k, v) in extras { try? dyn.encode(v, forKey: DynamicCodingKey(k)) }
    }

    // ISO-8601 with milliseconds, as Stremio writes it; parsing also accepts the no-fraction form.
    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
    static func format(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }
}

private struct SyncEnvelope<R: Decodable>: Decodable {
    let result: R?
    let error: Failure?
    struct Failure: Decodable { let message: String }
}

extension StremioAPI {
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
    private struct PutBody: Encodable {
        let authKey: String
        let collection = "libraryItem"
        let changes: [RemoteLibraryItem]
    }
    private struct Ack: Decodable { let success: Bool? }

    /// POST /datastoreGet -- every library item (including tombstones and temp items) for the account.
    static func libraryItems(authKey: String) async throws -> [RemoteLibraryItem] {
        var request = URLRequest(url: base.appendingPathComponent("datastoreGet"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["authKey": authKey, "collection": "libraryItem", "ids": [String](), "all": true] as [String: Any])
        let (data, response) = try await URLSession.shared.data(for: request)
        try ensureOKResponse(response)
        return try decodeEnvelope([Lossy<RemoteLibraryItem>].self, data).compactMap(\.value)
    }

    /// POST /datastorePut -- upserts the given items.
    static func putLibraryItems(authKey: String, items: [RemoteLibraryItem]) async throws {
        var request = URLRequest(url: base.appendingPathComponent("datastorePut"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(PutBody(authKey: authKey, changes: items))
        let (data, response) = try await URLSession.shared.data(for: request)
        try ensureOKResponse(response)
        _ = try decodeEnvelope(Ack.self, data)
    }

    /// POST /getUser -- the signed-in account's profile (email is what we derive a display name from).
    static func user(authKey: String) async throws -> AccountUser {
        var request = URLRequest(url: base.appendingPathComponent("getUser"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["type": "GetUser", "authKey": authKey])
        let (data, response) = try await URLSession.shared.data(for: request)
        try ensureOKResponse(response)
        return try decodeEnvelope(AccountUser.self, data)
    }

    private static func ensureOKResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIClientError.server("Stremio API returned an error")
        }
    }

    private static func decodeEnvelope<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let env = try JSONDecoder().decode(SyncEnvelope<T>.self, from: data)
        if let e = env.error { throw APIClientError.server(e.message) }
        guard let r = env.result else { throw APIClientError.notReady }
        return r
    }
}
