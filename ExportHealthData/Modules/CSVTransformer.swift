//
//  CSVTransformer.swift
//  ExportHealthData
//

import Foundation

final class CSVTransformer {
    private let dateFormatter: ISO8601DateFormatter
    private let numberFormatter: NumberFormatter

    init(locale: Locale = .current) {
        self.dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime]
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)

        self.numberFormatter = NumberFormatter()
        numberFormatter.numberStyle = .decimal
        numberFormatter.locale = Locale(identifier: "en_US_POSIX")
        numberFormatter.decimalSeparator = "."
        numberFormatter.usesGroupingSeparator = false
        numberFormatter.minimumFractionDigits = 0
        numberFormatter.maximumFractionDigits = 6

        _ = locale
    }

    func transform(records: [StepRecord]) -> String {
        let header = "Start,End,Steps"
        let lines = records.map { record in
            let start = dateFormatter.string(from: record.startDate)
            let end = dateFormatter.string(from: record.endDate)
            let steps = formattedStepCount(record.stepCount)
            return "\(start),\(end),\(steps)"
        }

        return ([header] + lines).joined(separator: "\n")
    }

    private func formattedStepCount(_ value: Double) -> String {
        if let formatted = numberFormatter.string(from: NSNumber(value: value)) {
            return formatted
        }

        return String(value)
    }
}
