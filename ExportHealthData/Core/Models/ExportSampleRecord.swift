//
//  ExportSampleRecord.swift
//  ExportHealthData
//

import Foundation
import HealthKit

struct ExportSampleRecord {
    let metricID: String
    let metricDisplayName: String
    let sampleTypeIdentifier: String
    let sourceName: String
    let sourceBundleIdentifier: String
    let sourceProductType: String?
    let sourceDeviceLocalIdentifier: String?
    let startDate: Date
    let endDate: Date
    let valueString: String
    let unitString: String?
    let rawSample: HKSample
}
