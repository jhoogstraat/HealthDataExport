//
//  HealthKitSourceVariantDiscoveryEngine.swift
//  ExportHealthData
//

import Foundation
import HealthKit

private enum HealthSourceVariantDiscoveryError: Error {
    case unsupportedObjectType
    case sourceNotFound
}

final class HealthKitSourceVariantDiscoveryEngine: HealthSourceVariantDiscoveryProtocol {
    private let sourceDiscovery: HealthSourceDiscoveryProtocol

    init(sourceDiscovery: HealthSourceDiscoveryProtocol = HealthKitSourceDiscoveryEngine()) {
        self.sourceDiscovery = sourceDiscovery
    }

    func fetchVariants(
        for metric: HealthMetricDefinition,
        source: MetricSourceID,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[MetricSourceCandidate], Error>) -> Void
    ) {
        guard let sampleType = metric.objectType as? HKSampleType else {
            completion(.failure(HealthSourceVariantDiscoveryError.unsupportedObjectType))
            return
        }

        sourceDiscovery.fetchSources(for: metric, healthStore: healthStore) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let candidates):
                guard let hkSource = candidates.first(where: { candidate in
                    if case .source(let sourceID) = candidate.id {
                        return sourceID == source
                    }
                    return false
                })?.hkSource else {
                    completion(.failure(HealthSourceVariantDiscoveryError.sourceNotFound))
                    return
                }

                self.fetchVariantsForSource(
                    sampleType: sampleType,
                    sourceID: source,
                    hkSource: hkSource,
                    healthStore: healthStore,
                    completion: completion
                )
            }
        }
    }

    private func fetchVariantsForSource(
        sampleType: HKSampleType,
        sourceID: MetricSourceID,
        hkSource: HKSource,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[MetricSourceCandidate], Error>) -> Void
    ) {
        let sourcePredicate = HKQuery.predicateForObjects(from: Set([hkSource]))
        let query = HKSampleQuery(
            sampleType: sampleType,
            predicate: sourcePredicate,
            limit: HKObjectQueryNoLimit,
            sortDescriptors: nil
        ) { _, samples, error in
            if let error {
                completion(.failure(error))
                return
            }

            let variants = Set((samples ?? []).map { sample in
                MetricSourceVariantID(
                    baseSource: sourceID,
                    productType: sample.sourceRevision.productType,
                    deviceLocalIdentifier: sample.device?.localIdentifier
                )
            })

            let candidates = variants
                .sorted { $0.stableID < $1.stableID }
                .map { variant in
                    MetricSourceCandidate(
                        id: .variant(variant),
                        displayName: variant.displayName,
                        baseSource: sourceID,
                        variant: variant,
                        kind: .variant,
                        hkSource: hkSource
                    )
                }
            completion(.success(candidates))
        }

        healthStore.execute(query)
    }
}
