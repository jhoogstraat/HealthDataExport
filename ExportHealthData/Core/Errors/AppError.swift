//
//  AppError.swift
//  ExportHealthData
//

import Foundation

enum AppError: Error, Equatable {
    case deviceLocked
    case diskFull
    case healthDataUnavailable
    case queryFailed
    case fileWriteFailed
    case sourceDiscoveryFailed(metricID: String)
    case sourceSelectionInvalid(metricID: String)
}
