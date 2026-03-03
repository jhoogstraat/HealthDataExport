//
//  HealthKitSampleQueryEngine.swift
//  ExportHealthData
//

import Foundation
import HealthKit

private enum HealthSampleQueryError: Error {
    case unsupportedObjectType
}

final class HealthKitSampleQueryEngine: HealthSampleQueryProtocol {
    func fetchSamples(
        for metric: HealthMetricDefinition,
        from startDate: Date,
        to endDate: Date,
        sourceSelection: MetricSourceSelection,
        sourceCandidates: [MetricSourceCandidate],
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[HKSample], Error>) -> Void
    ) {
        guard let sampleType = metric.objectType as? HKSampleType else {
            completion(.failure(HealthSampleQueryError.unsupportedObjectType))
            return
        }

        let datePredicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: .strictStartDate
        )

        let selectedSourceIDs = Set(sourceSelection.selectedIDs.map(\ .baseSource))
        let sourceObjects = sourceCandidates.compactMap { candidate -> HKSource? in
            guard case .source(let sourceID) = candidate.id,
                  selectedSourceIDs.contains(sourceID) else {
                return nil
            }
            return candidate.hkSource
        }

        let queryPredicate: NSPredicate
        if sourceSelection.selectedIDs.isEmpty || sourceObjects.isEmpty {
            queryPredicate = datePredicate
        } else {
            let sourcePredicate = HKQuery.predicateForObjects(from: Set(sourceObjects))
            queryPredicate = NSCompoundPredicate(andPredicateWithSubpredicates: [datePredicate, sourcePredicate])
        }

        let sortDescriptors = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]

        let query = HKSampleQuery(
            sampleType: sampleType,
            predicate: queryPredicate,
            limit: HKObjectQueryNoLimit,
            sortDescriptors: sortDescriptors
        ) { _, samples, error in
            if let error {
                completion(.failure(error))
                return
            }

            let filtered = (samples ?? []).filter { sample in
                Self.matches(sample: sample, selection: sourceSelection)
            }

            completion(.success(filtered))
        }

        healthStore.execute(query)
    }

    private static func matches(sample: HKSample, selection: MetricSourceSelection) -> Bool {
        switch selection {
        case .all:
            return true
        case .selected(let selectedIDs):
            if selectedIDs.isEmpty {
                return false
            }

            let sampleSource = MetricSourceID(
                bundleIdentifier: sample.sourceRevision.source.bundleIdentifier,
                sourceName: sample.sourceRevision.source.name
            )

            let sampleVariant = MetricSourceVariantID(
                baseSource: sampleSource,
                productType: sample.sourceRevision.productType,
                deviceLocalIdentifier: sample.device?.localIdentifier
            )

            for id in selectedIDs {
                switch id {
                case .source(let source):
                    if source == sampleSource {
                        return true
                    }
                case .variant(let variant):
                    if variant == sampleVariant {
                        return true
                    }
                }
            }

            return false
        }
    }
}
