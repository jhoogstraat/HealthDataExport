//
//  StepQueryEngine.swift
//  ExportHealthData
//

import Foundation
import HealthKit

final class StepQueryEngine {
    private let healthStore: HealthStoreProtocol
    private let legacyQuery: HealthQueryProtocol?
    private let sampleQuery: HealthSampleQueryProtocol
    private let sampleMapper: ExportSampleMapper

    init(
        healthStore: HealthStoreProtocol,
        query: HealthQueryProtocol? = nil,
        sampleQuery: HealthSampleQueryProtocol = HealthKitSampleQueryEngine(),
        sampleMapper: ExportSampleMapper = ExportSampleMapper()
    ) {
        self.healthStore = healthStore
        self.legacyQuery = query
        self.sampleQuery = sampleQuery
        self.sampleMapper = sampleMapper
    }

    func fetchSteps(
        from startDate: Date,
        to endDate: Date,
        completion: @escaping (Result<[StepRecord], AppError>) -> Void
    ) {
        if let legacyQuery {
            fetchWithLegacyQuery(
                legacyQuery: legacyQuery,
                from: startDate,
                to: endDate,
                completion: completion
            )
            return
        }

        sampleQuery.fetchSamples(
            for: HealthMetricCatalog.stepCount,
            from: startDate,
            to: endDate,
            sourceSelection: .all,
            sourceCandidates: [],
            healthStore: healthStore
        ) { [sampleMapper] result in
            switch result {
            case .success(let samples):
                let records = samples.compactMap { sampleMapper.map(sample: $0, metric: HealthMetricCatalog.stepCount) }
                    .compactMap { record in
                        Double(record.valueString).map {
                            StepRecord(startDate: record.startDate, endDate: record.endDate, stepCount: $0)
                        }
                    }
                    .sorted { $0.startDate < $1.startDate }
                completion(.success(records))
            case .failure(let error):
                completion(.failure(Self.mapQueryError(error)))
            }
        }
    }

    private func fetchWithLegacyQuery(
        legacyQuery: HealthQueryProtocol,
        from startDate: Date,
        to endDate: Date,
        completion: @escaping (Result<[StepRecord], AppError>) -> Void
    ) {
        legacyQuery.execute(from: startDate, to: endDate, healthStore: healthStore) { result in
            switch result {
            case .success(let buckets):
                let records = buckets.map {
                    StepRecord(startDate: $0.startDate, endDate: $0.endDate, stepCount: $0.stepCount)
                }
                completion(.success(records))
            case .failure(let error):
                completion(.failure(Self.mapQueryError(error)))
            }
        }
    }

    private static func mapQueryError(_ error: Error) -> AppError {
        let nsError = error as NSError
        if nsError.domain == HKErrorDomain,
           nsError.code == 6 {
            return .deviceLocked
        }

        return .queryFailed
    }
}
