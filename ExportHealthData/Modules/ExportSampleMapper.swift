//
//  ExportSampleMapper.swift
//  ExportHealthData
//

import Foundation
import HealthKit

final class ExportSampleMapper {
    private let numberFormatter: NumberFormatter

    init() {
        self.numberFormatter = NumberFormatter()
        numberFormatter.numberStyle = .decimal
        numberFormatter.locale = Locale(identifier: "en_US_POSIX")
        numberFormatter.decimalSeparator = "."
        numberFormatter.usesGroupingSeparator = false
        numberFormatter.minimumFractionDigits = 0
        numberFormatter.maximumFractionDigits = 8
    }

    func map(sample: HKSample, metric: HealthMetricDefinition) -> ExportSampleRecord? {
        switch metric.csvValueStrategy {
        case .quantityInDefaultUnit:
            guard let quantitySample = sample as? HKQuantitySample,
                  let unit = metric.defaultUnit?.hkUnit else {
                return nil
            }

            let rawValue = quantitySample.quantity.doubleValue(for: unit)
            let valueString = formatDecimal(rawValue)
            return ExportSampleRecord(
                metricID: metric.id,
                metricDisplayName: metric.displayName,
                sampleTypeIdentifier: quantitySample.sampleType.identifier,
                sourceName: quantitySample.sourceRevision.source.name,
                sourceBundleIdentifier: quantitySample.sourceRevision.source.bundleIdentifier,
                sourceProductType: quantitySample.sourceRevision.productType,
                sourceDeviceLocalIdentifier: quantitySample.device?.localIdentifier,
                startDate: quantitySample.startDate,
                endDate: quantitySample.endDate,
                valueString: valueString,
                unitString: metric.defaultUnit?.symbol,
                rawSample: quantitySample
            )

        case .categoryRawValue:
            guard let categorySample = sample as? HKCategorySample else {
                return nil
            }

            return ExportSampleRecord(
                metricID: metric.id,
                metricDisplayName: metric.displayName,
                sampleTypeIdentifier: categorySample.sampleType.identifier,
                sourceName: categorySample.sourceRevision.source.name,
                sourceBundleIdentifier: categorySample.sourceRevision.source.bundleIdentifier,
                sourceProductType: categorySample.sourceRevision.productType,
                sourceDeviceLocalIdentifier: categorySample.device?.localIdentifier,
                startDate: categorySample.startDate,
                endDate: categorySample.endDate,
                valueString: String(categorySample.value),
                unitString: nil,
                rawSample: categorySample
            )
        }
    }

    private func formatDecimal(_ value: Double) -> String {
        numberFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
