//
//  HealthSourceDiscoveryProtocol.swift
//  ExportHealthData
//

import HealthKit

protocol HealthSourceDiscoveryProtocol {
    func fetchSources(
        for metric: HealthMetricDefinition,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[MetricSourceCandidate], Error>) -> Void
    )
}

protocol HealthSourceVariantDiscoveryProtocol {
    func fetchVariants(
        for metric: HealthMetricDefinition,
        source: MetricSourceID,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[MetricSourceCandidate], Error>) -> Void
    )
}
