//
//  CombinedCSVTransformer.swift
//  ExportHealthData
//

import Foundation

final class CombinedCSVTransformer {
    private let dateFormatter: ISO8601DateFormatter

    init() {
        self.dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime]
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
    }

    func transform(records: [ExportSampleRecord]) -> String {
        let header = "MetricID,MetricName,SampleType,SourceName,SourceBundleID,SourceProductType,SourceDeviceLocalID,Start,End,Value,Unit"
        let lines = records.map { record in
            let start = dateFormatter.string(from: record.startDate)
            let end = dateFormatter.string(from: record.endDate)
            let unit = record.unitString ?? ""
            let productType = record.sourceProductType ?? ""
            let deviceLocalID = record.sourceDeviceLocalIdentifier ?? ""
            return "\(escape(record.metricID)),\(escape(record.metricDisplayName)),\(escape(record.sampleTypeIdentifier)),\(escape(record.sourceName)),\(escape(record.sourceBundleIdentifier)),\(escape(productType)),\(escape(deviceLocalID)),\(start),\(end),\(escape(record.valueString)),\(escape(unit))"
        }

        return ([header] + lines).joined(separator: "\n")
    }

    private func escape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }

        return value
    }
}
