//
//  PHISafeLogger.swift
//  ExportHealthData
//

import Foundation

final class PHISafeLogger {
    private let sink: (String) -> Void

    init(sink: @escaping (String) -> Void = { _ in }) {
        self.sink = sink
    }

    @discardableResult
    func log(error: Error) -> String {
        let sanitized = redactNumericValues(in: error.localizedDescription)
        let message = "HealthDataExporter error: \(sanitized)"
        sink(message)
        return message
    }

    private func redactNumericValues(in text: String) -> String {
        text.replacingOccurrences(
            of: #"\d+([.,]\d+)?"#,
            with: "[REDACTED]",
            options: .regularExpression
        )
    }
}
