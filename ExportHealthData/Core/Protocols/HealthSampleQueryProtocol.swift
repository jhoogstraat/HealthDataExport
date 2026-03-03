//
//  HealthSampleQueryProtocol.swift
//  ExportHealthData
//

import Foundation
import HealthKit

protocol HealthSampleQueryProtocol {
    func fetchSamples(
        for metric: HealthMetricDefinition,
        from startDate: Date,
        to endDate: Date,
        sourceSelection: MetricSourceSelection,
        sourceCandidates: [MetricSourceCandidate],
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[HKSample], Error>) -> Void
    )
}
