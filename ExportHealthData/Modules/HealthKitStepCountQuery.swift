//
//  HealthKitStepCountQuery.swift
//  ExportHealthData
//

import Foundation
import HealthKit

private enum StepCountQueryError: Error {
    case stepCountTypeUnavailable
}

final class HealthKitStepCountQuery: HealthQueryProtocol {
    private let intervalComponents: DateComponents
    private let calendar: Calendar

    init(
        intervalComponents: DateComponents = DateComponents(day: 1),
        calendar: Calendar = .current
    ) {
        self.intervalComponents = intervalComponents
        self.calendar = calendar
    }

    func execute(
        from startDate: Date,
        to endDate: Date,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[StepStatisticsBucket], Error>) -> Void
    ) {
        guard let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            completion(.failure(StepCountQueryError.stepCountTypeUnavailable))
            return
        }

        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: .strictStartDate
        )

        let anchorDate = calendar.startOfDay(for: startDate)
        let query = HKStatisticsCollectionQuery(
            quantityType: stepType,
            quantitySamplePredicate: predicate,
            options: .cumulativeSum,
            anchorDate: anchorDate,
            intervalComponents: intervalComponents
        )

        query.initialResultsHandler = { _, statisticsCollection, error in
            if let error {
                completion(.failure(error))
                return
            }

            guard let statisticsCollection else {
                completion(.success([]))
                return
            }

            var buckets: [StepStatisticsBucket] = []
            statisticsCollection.enumerateStatistics(from: startDate, to: endDate) { statistics, _ in
                let stepCount = statistics.sumQuantity()?.doubleValue(for: HKUnit.count()) ?? 0
                buckets.append(
                    StepStatisticsBucket(
                        startDate: statistics.startDate,
                        endDate: statistics.endDate,
                        stepCount: stepCount
                    )
                )
            }

            completion(.success(buckets))
        }

        healthStore.execute(query)
    }
}
