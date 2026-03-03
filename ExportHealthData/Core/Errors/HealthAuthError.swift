//
//  HealthAuthError.swift
//  ExportHealthData
//

import Foundation

enum HealthAuthError: Error, Equatable {
    case typeUnavailable
    case deniedOrCancelled
    case requestFailed
}
