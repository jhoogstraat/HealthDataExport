//
//  MetricSourceModels.swift
//  ExportHealthData
//

import Foundation
import HealthKit

struct MetricSourceID: Codable, Hashable {
    let bundleIdentifier: String
    let sourceName: String

    var stableID: String {
        "\(bundleIdentifier)|\(sourceName)"
    }

    var displayName: String {
        "\(sourceName) (\(bundleIdentifier))"
    }
}

struct MetricSourceVariantID: Codable, Hashable {
    let baseSource: MetricSourceID
    let productType: String?
    let deviceLocalIdentifier: String?

    var stableID: String {
        "\(baseSource.stableID)|product:\(productType ?? "")|device:\(deviceLocalIdentifier ?? "")"
    }

    var displayName: String {
        let product = productType?.isEmpty == false ? productType! : "Unknown Product"
        let device = deviceLocalIdentifier?.isEmpty == false ? deviceLocalIdentifier! : "Unknown Device"
        return "\(product) / \(device)"
    }
}

enum MetricSourceCandidateKind: String, Codable, Hashable {
    case source
    case variant
}

enum MetricSourceCandidateID: Codable, Hashable {
    case source(MetricSourceID)
    case variant(MetricSourceVariantID)

    private enum CodingKeys: String, CodingKey {
        case kind
        case source
        case variant
    }

    var baseSource: MetricSourceID {
        switch self {
        case .source(let source):
            return source
        case .variant(let variant):
            return variant.baseSource
        }
    }

    var stableID: String {
        switch self {
        case .source(let source):
            return "source:\(source.stableID)"
        case .variant(let variant):
            return "variant:\(variant.stableID)"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(MetricSourceCandidateKind.self, forKey: .kind)
        switch kind {
        case .source:
            self = .source(try container.decode(MetricSourceID.self, forKey: .source))
        case .variant:
            self = .variant(try container.decode(MetricSourceVariantID.self, forKey: .variant))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .source(let source):
            try container.encode(MetricSourceCandidateKind.source, forKey: .kind)
            try container.encode(source, forKey: .source)
        case .variant(let variant):
            try container.encode(MetricSourceCandidateKind.variant, forKey: .kind)
            try container.encode(variant, forKey: .variant)
        }
    }
}

struct MetricSourceCandidate: Identifiable, Hashable, Codable {
    let id: MetricSourceCandidateID
    let displayName: String
    let baseSource: MetricSourceID
    let variant: MetricSourceVariantID?
    let kind: MetricSourceCandidateKind
    let hkSource: HKSource?

    private enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case baseSource
        case variant
        case kind
    }

    init(
        id: MetricSourceCandidateID,
        displayName: String,
        baseSource: MetricSourceID,
        variant: MetricSourceVariantID?,
        kind: MetricSourceCandidateKind,
        hkSource: HKSource? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.baseSource = baseSource
        self.variant = variant
        self.kind = kind
        self.hkSource = hkSource
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(MetricSourceCandidateID.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        baseSource = try container.decode(MetricSourceID.self, forKey: .baseSource)
        variant = try container.decodeIfPresent(MetricSourceVariantID.self, forKey: .variant)
        kind = try container.decode(MetricSourceCandidateKind.self, forKey: .kind)
        hkSource = nil
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(baseSource, forKey: .baseSource)
        try container.encodeIfPresent(variant, forKey: .variant)
        try container.encode(kind, forKey: .kind)
    }

    static func == (lhs: MetricSourceCandidate, rhs: MetricSourceCandidate) -> Bool {
        lhs.id == rhs.id &&
        lhs.displayName == rhs.displayName &&
        lhs.baseSource == rhs.baseSource &&
        lhs.variant == rhs.variant &&
        lhs.kind == rhs.kind
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(displayName)
        hasher.combine(baseSource)
        hasher.combine(variant)
        hasher.combine(kind)
    }
}

enum MetricSourceSelection: Codable, Hashable {
    case all
    case selected(Set<MetricSourceCandidateID>)

    private enum CodingKeys: String, CodingKey {
        case mode
        case selected
    }

    private enum Mode: String, Codable {
        case all
        case selected
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try container.decode(Mode.self, forKey: .mode)
        switch mode {
        case .all:
            self = .all
        case .selected:
            self = .selected(try container.decode(Set<MetricSourceCandidateID>.self, forKey: .selected))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .all:
            try container.encode(Mode.all, forKey: .mode)
        case .selected(let selected):
            try container.encode(Mode.selected, forKey: .mode)
            try container.encode(selected, forKey: .selected)
        }
    }

    var selectedIDs: Set<MetricSourceCandidateID> {
        switch self {
        case .all:
            return []
        case .selected(let ids):
            return ids
        }
    }
}
