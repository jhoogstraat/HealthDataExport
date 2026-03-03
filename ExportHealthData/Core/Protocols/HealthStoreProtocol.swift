//
//  HealthStoreProtocol.swift
//  ExportHealthData
//

import HealthKit

protocol HealthStoreProtocol {
    func requestAuthorization(
        toShare typesToShare: Set<HKSampleType>?,
        read typesToRead: Set<HKObjectType>?,
        completion: @escaping (Bool, Error?) -> Void
    )

    func execute(_ query: HKQuery)
    var underlyingStore: HKHealthStore? { get }
}

extension HealthStoreProtocol {
    var underlyingStore: HKHealthStore? { nil }
}
