//
//  HealthKitSourceDiscoveryEngine.swift
//  ExportHealthData
//

import Foundation
import HealthKit

private enum HealthSourceDiscoveryError: Error {
    case unsupportedObjectType
}

final class HealthKitSourceDiscoveryEngine: HealthSourceDiscoveryProtocol {
    func fetchSources(
        for metric: HealthMetricDefinition,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[MetricSourceCandidate], Error>) -> Void
    ) {
        guard let sampleType = metric.objectType as? HKSampleType else {
            completion(.failure(HealthSourceDiscoveryError.unsupportedObjectType))
            return
        }

        if #available(iOS 15.4, *),
           let rawStore = healthStore.underlyingStore {
            let predicate = HKSamplePredicate.sample(type: sampleType)
            let descriptor = HKSourceQueryDescriptor(predicate: predicate)
            Task {
                do {
                    let sources = try await descriptor.result(for: rawStore)
                    completion(.success(Self.makeCandidates(from: sources)))
                } catch {
                    self.fetchWithLegacyQuery(sampleType: sampleType, healthStore: healthStore, completion: completion)
                }
            }
            return
        }

        fetchWithLegacyQuery(sampleType: sampleType, healthStore: healthStore, completion: completion)
    }

    private func fetchWithLegacyQuery(
        sampleType: HKSampleType,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[MetricSourceCandidate], Error>) -> Void
    ) {
        let query = HKSourceQuery(sampleType: sampleType, samplePredicate: nil) { _, sources, error in
            if let error {
                completion(.failure(error))
                return
            }

            completion(.success(Self.makeCandidates(from: Array(sources ?? []))))
        }

        healthStore.execute(query)
    }

    private static func makeCandidates(from sources: [HKSource]) -> [MetricSourceCandidate] {
        sources
            .map { source in
                let sourceID = MetricSourceID(bundleIdentifier: source.bundleIdentifier, sourceName: source.name)
                return MetricSourceCandidate(
                    id: .source(sourceID),
                    displayName: sourceID.displayName,
                    baseSource: sourceID,
                    variant: nil,
                    kind: .source,
                    hkSource: source
                )
            }
            .sorted { lhs, rhs in
                if lhs.baseSource.sourceName == rhs.baseSource.sourceName {
                    return lhs.baseSource.bundleIdentifier < rhs.baseSource.bundleIdentifier
                }
                return lhs.baseSource.sourceName < rhs.baseSource.sourceName
            }
    }
}
