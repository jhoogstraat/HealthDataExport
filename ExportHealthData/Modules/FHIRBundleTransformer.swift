//
//  FHIRBundleTransformer.swift
//  ExportHealthData
//

import Foundation
import HealthKit
#if canImport(HealthKitOnFHIR)
import HealthKitOnFHIR
#endif

private enum FHIRBundleTransformerError: Error {
    case invalidResourceEncoding
    case invalidBundleEncoding
    case converterUnavailable
}

protocol HealthKitFHIRResourceConverting {
    func convert(sample: HKSample) throws -> [String: Any]
}

final class HealthKitOnFHIRResourceConverter: HealthKitFHIRResourceConverting {
    func convert(sample: HKSample) throws -> [String: Any] {
#if canImport(HealthKitOnFHIR)
        let resourceProxy = try sample.resource()
        let data = try JSONEncoder().encode(resourceProxy)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FHIRBundleTransformerError.invalidResourceEncoding
        }

        return object
#else
        _ = sample
        throw FHIRBundleTransformerError.converterUnavailable
#endif
    }
}

struct FHIRBundleTransformationResult {
    let json: String
    let resourceCount: Int
    let skippedForFHIR: [SkippedMetricReason]
}

final class FHIRBundleTransformer {
    private let converter: HealthKitFHIRResourceConverting

    init(converter: HealthKitFHIRResourceConverting = HealthKitOnFHIRResourceConverter()) {
        self.converter = converter
    }

    func transform(records: [ExportSampleRecord]) throws -> FHIRBundleTransformationResult {
        var resources: [[String: Any]] = []
        var skipCounter: [String: Int] = [:]

        for record in records {
            do {
                let resource = try converter.convert(sample: record.rawSample)
                resources.append(resource)
            } catch {
                skipCounter[record.metricID, default: 0] += 1
            }
        }

        let skipped = skipCounter.map {
            SkippedMetricReason(metricID: $0.key, reason: "fhir_conversion_failed", count: $0.value)
        }.sorted { $0.metricID < $1.metricID }

        let bundle: [String: Any] = [
            "resourceType": "Bundle",
            "type": "collection",
            "entry": resources.map { ["resource": $0] }
        ]

        let data = try JSONSerialization.data(withJSONObject: bundle, options: [.sortedKeys])
        guard let json = String(data: data, encoding: .utf8) else {
            throw FHIRBundleTransformerError.invalidBundleEncoding
        }

        return FHIRBundleTransformationResult(
            json: json,
            resourceCount: resources.count,
            skippedForFHIR: skipped
        )
    }
}
