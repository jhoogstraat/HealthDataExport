//
//  AuthorizationManager.swift
//  ExportHealthData
//

import HealthKit

final class AuthorizationManager {
    private let healthStore: HealthStoreProtocol

    init(healthStore: HealthStoreProtocol) {
        self.healthStore = healthStore
    }

    func requestStepCountAccess(completion: @escaping (Result<Void, HealthAuthError>) -> Void) {
        requestAccess(for: [HealthMetricCatalog.stepCount], completion: completion)
    }

    func requestAccess(
        for metrics: [HealthMetricDefinition],
        completion: @escaping (Result<Void, HealthAuthError>) -> Void
    ) {
        if metrics.isEmpty {
            completion(.success(()))
            return
        }

        let objectTypes = metrics.compactMap(\.objectType)
        guard objectTypes.count == metrics.count else {
            completion(.failure(.typeUnavailable))
            return
        }

        healthStore.requestAuthorization(toShare: nil, read: Set(objectTypes)) { success, error in
            if success {
                completion(.success(()))
                return
            }

            if error != nil {
                completion(.failure(.requestFailed))
            } else {
                completion(.failure(.deniedOrCancelled))
            }
        }
    }
}
