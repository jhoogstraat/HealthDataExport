//
//  HealthQueryProtocol.swift
//  ExportHealthData
//

import Foundation

protocol HealthQueryProtocol {
    func execute(
        from startDate: Date,
        to endDate: Date,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[StepStatisticsBucket], Error>) -> Void
    )
}
