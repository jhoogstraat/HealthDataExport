//
//  HealthMetricDefinition.swift
//  ExportHealthData
//

import Foundation
import HealthKit

enum HealthMetricKind: String, Codable, Hashable {
    case quantity
    case category
}

enum CSVValueStrategy: String, Codable, Hashable {
    case quantityInDefaultUnit
    case categoryRawValue
}

enum HealthMetricUnit: String, Codable, Hashable {
    case count
    case countPerMinute
    case kilocalorie
    case meter
    case kilogram
    case percent

    var hkUnit: HKUnit {
        switch self {
        case .count:
            return HKUnit.count()
        case .countPerMinute:
            return HKUnit.count().unitDivided(by: HKUnit.minute())
        case .kilocalorie:
            return HKUnit.kilocalorie()
        case .meter:
            return HKUnit.meter()
        case .kilogram:
            return HKUnit.gramUnit(with: .kilo)
        case .percent:
            return HKUnit.percent()
        }
    }

    var symbol: String {
        switch self {
        case .count:
            return "count"
        case .countPerMinute:
            return "count/min"
        case .kilocalorie:
            return "kcal"
        case .meter:
            return "m"
        case .kilogram:
            return "kg"
        case .percent:
            return "%"
        }
    }
}

struct HealthMetricDefinition: Identifiable, Hashable {
    let id: String
    let displayName: String
    let kind: HealthMetricKind
    let objectTypeIdentifier: String
    let defaultUnit: HealthMetricUnit?
    let csvValueStrategy: CSVValueStrategy

    var objectType: HKObjectType? {
        switch kind {
        case .quantity:
            let identifier = HKQuantityTypeIdentifier(rawValue: objectTypeIdentifier)
            return HKObjectType.quantityType(forIdentifier: identifier)
        case .category:
            let identifier = HKCategoryTypeIdentifier(rawValue: objectTypeIdentifier)
            return HKObjectType.categoryType(forIdentifier: identifier)
        }
    }
}

enum HealthMetricCatalog {
    static let defaultMetrics: [HealthMetricDefinition] = [
        HealthMetricDefinition(
            id: "quantity.stepCount",
            displayName: "Step Count",
            kind: .quantity,
            objectTypeIdentifier: HKQuantityTypeIdentifier.stepCount.rawValue,
            defaultUnit: .count,
            csvValueStrategy: .quantityInDefaultUnit
        ),
        HealthMetricDefinition(
            id: "quantity.heartRate",
            displayName: "Heart Rate",
            kind: .quantity,
            objectTypeIdentifier: HKQuantityTypeIdentifier.heartRate.rawValue,
            defaultUnit: .countPerMinute,
            csvValueStrategy: .quantityInDefaultUnit
        ),
        HealthMetricDefinition(
            id: "quantity.activeEnergyBurned",
            displayName: "Active Energy Burned",
            kind: .quantity,
            objectTypeIdentifier: HKQuantityTypeIdentifier.activeEnergyBurned.rawValue,
            defaultUnit: .kilocalorie,
            csvValueStrategy: .quantityInDefaultUnit
        ),
        HealthMetricDefinition(
            id: "quantity.distanceWalkingRunning",
            displayName: "Walking + Running Distance",
            kind: .quantity,
            objectTypeIdentifier: HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue,
            defaultUnit: .meter,
            csvValueStrategy: .quantityInDefaultUnit
        ),
        HealthMetricDefinition(
            id: "quantity.bodyMass",
            displayName: "Body Mass",
            kind: .quantity,
            objectTypeIdentifier: HKQuantityTypeIdentifier.bodyMass.rawValue,
            defaultUnit: .kilogram,
            csvValueStrategy: .quantityInDefaultUnit
        ),
        HealthMetricDefinition(
            id: "quantity.bodyFatPercentage",
            displayName: "Body Fat Percentage",
            kind: .quantity,
            objectTypeIdentifier: HKQuantityTypeIdentifier.bodyFatPercentage.rawValue,
            defaultUnit: .percent,
            csvValueStrategy: .quantityInDefaultUnit
        ),
        HealthMetricDefinition(
            id: "category.sleepAnalysis",
            displayName: "Sleep Analysis",
            kind: .category,
            objectTypeIdentifier: HKCategoryTypeIdentifier.sleepAnalysis.rawValue,
            defaultUnit: nil,
            csvValueStrategy: .categoryRawValue
        ),
        HealthMetricDefinition(
            id: "category.mindfulSession",
            displayName: "Mindful Session",
            kind: .category,
            objectTypeIdentifier: HKCategoryTypeIdentifier.mindfulSession.rawValue,
            defaultUnit: nil,
            csvValueStrategy: .categoryRawValue
        )
    ]

    static var stepCount: HealthMetricDefinition {
        defaultMetrics.first { $0.id == "quantity.stepCount" }!
    }

    static func metric(id: String) -> HealthMetricDefinition? {
        defaultMetrics.first { $0.id == id }
    }
}
