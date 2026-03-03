//
//  FHIRTransformer.swift
//  ExportHealthData
//

import Foundation

final class FHIRTransformer {
    private let dateFormatter: ISO8601DateFormatter

    init() {
        self.dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime]
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
    }

    func transform(record: StepRecord) throws -> String {
        let payload: [String: Any] = [
            "resourceType": "Observation",
            "status": "final",
            "code": [
                "coding": [
                    [
                        "system": "http://loinc.org",
                        "code": "41950-7",
                        "display": "Number of steps in 24 hour Measured"
                    ]
                ]
            ],
            "effectivePeriod": [
                "start": dateFormatter.string(from: record.startDate),
                "end": dateFormatter.string(from: record.endDate)
            ],
            "valueQuantity": [
                "value": record.stepCount,
                "unit": "steps",
                "system": "http://unitsofmeasure.org",
                "code": "{steps}"
            ]
        ]

        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        guard let json = String(data: data, encoding: .utf8) else {
            throw AppError.queryFailed
        }

        return json
    }
}
