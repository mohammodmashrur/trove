import Foundation

/// Mirrors the Stremio addon manifest.json schema.
/// https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/api/responses/manifest.md
struct AddonManifest: Codable, Hashable, Sendable {
    struct ResourceEntry: Codable, Hashable, Sendable {
        let name: String
        let types: [String]?
        let idPrefixes: [String]?

        init(from decoder: Decoder) throws {
            if let container = try? decoder.singleValueContainer(),
               let string = try? container.decode(String.self) {
                name = string
                types = nil
                idPrefixes = nil
                return
            }
            let keyed = try decoder.container(keyedBy: CodingKeys.self)
            name = try keyed.decode(String.self, forKey: .name)
            types = try keyed.decodeIfPresent([String].self, forKey: .types)
            idPrefixes = try keyed.decodeIfPresent([String].self, forKey: .idPrefixes)
        }

        enum CodingKeys: String, CodingKey { case name, types, idPrefixes }
    }

    struct CatalogExtra: Codable, Hashable, Sendable {
        let name: String
        let isRequired: Bool?
        let options: [String]?
        let optionsLimit: Int?
    }

    struct Catalog: Codable, Hashable, Identifiable, Sendable {
        let type: String
        let id: String
        let name: String
        let extra: [CatalogExtra]?

        var identity: String { "\(type)/\(id)" }

        enum CodingKeys: String, CodingKey { case type, id, name, extra }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = try container.decode(String.self, forKey: .type)
            id = try container.decode(String.self, forKey: .id)
            // The SDK's OWN documented manifest example omits `name` on a
            // catalog entry, even though the docs call it required -- don't
            // let that reject the whole addon.
            name = try container.decodeIfPresent(String.self, forKey: .name) ?? id.capitalized
            extra = try container.decodeIfPresent(LossyArray<CatalogExtra>.self, forKey: .extra)?.wrappedValue
        }
    }

    struct BehaviorHints: Codable, Hashable, Sendable {
        let adult: Bool?
        let p2p: Bool?
        let configurable: Bool?
        let configurationRequired: Bool?
    }

    let id: String
    let version: String
    let name: String
    let description: String?
    let logo: String?
    let background: String?
    let contactEmail: String?
    let resources: [ResourceEntry]
    let types: [String]
    let catalogs: [Catalog]
    let idPrefixes: [String]?
    let behaviorHints: BehaviorHints?

    enum CodingKeys: String, CodingKey {
        case id, version, name, description, logo, background, contactEmail
        case resources, types, catalogs, idPrefixes, behaviorHints
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        version = try container.decodeIfPresent(String.self, forKey: .version) ?? "0.0.0"
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? id
        description = try container.decodeIfPresent(String.self, forKey: .description)
        logo = try container.decodeIfPresent(String.self, forKey: .logo)
        background = try container.decodeIfPresent(String.self, forKey: .background)
        contactEmail = try container.decodeIfPresent(String.self, forKey: .contactEmail)
        resources = try container.decodeIfPresent(LossyArray<ResourceEntry>.self, forKey: .resources)?.wrappedValue ?? []
        types = try container.decodeIfPresent([String].self, forKey: .types) ?? []
        catalogs = try container.decodeIfPresent(LossyArray<Catalog>.self, forKey: .catalogs)?.wrappedValue ?? []
        idPrefixes = try container.decodeIfPresent([String].self, forKey: .idPrefixes)
        behaviorHints = try container.decodeIfPresent(BehaviorHints.self, forKey: .behaviorHints)
    }

    func supports(resource: String, type: String) -> Bool {
        resources.contains { entry in
            guard entry.name == resource else { return false }
            if let restricted = entry.types { return restricted.contains(type) }
            return types.contains(type)
        }
    }

    /// Whether this addon should be asked for `resource` on this `type`/`id`,
    /// honoring per-resource idPrefixes (falling back to the manifest-level
    /// ones) -- e.g. a Cinemeta-only meta addon shouldn't be queried for a
    /// non-`tt` id just because it also declares the `movie` type.
    func handles(resource: String, type: String, id: String) -> Bool {
        for entry in resources where entry.name == resource {
            let entryTypes = entry.types ?? types
            guard entryTypes.contains(type) else { continue }
            let prefixes = entry.idPrefixes ?? idPrefixes
            guard let prefixes, !prefixes.isEmpty else { return true }
            if prefixes.contains(where: { id.hasPrefix($0) }) { return true }
        }
        return false
    }
}
