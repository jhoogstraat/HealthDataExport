//
//  HealthKitStore.swift
//  ExportHealthData
//

import HealthKit

final class HealthKitStore: HealthStoreProtocol {
    private let store: HKHealthStore

    init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }

    func requestAuthorization(
        toShare typesToShare: Set<HKSampleType>?,
        read typesToRead: Set<HKObjectType>?,
        completion: @escaping (Bool, Error?) -> Void
    ) {
        store.requestAuthorization(toShare: typesToShare, read: typesToRead, completion: completion)
    }

    func execute(_ query: HKQuery) {
        store.execute(query)
    }

    var underlyingStore: HKHealthStore? {
        store
    }
}
