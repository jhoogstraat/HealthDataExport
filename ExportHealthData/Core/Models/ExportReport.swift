//
//  ExportReport.swift
//  ExportHealthData
//

import Foundation

struct SkippedMetricReason: Codable, Equatable {
    let metricID: String
    let reason: String
    let count: Int
}

struct RequestedMetricSourceSelection: Codable, Equatable {
    let metricID: String
    let mode: String
    let selectedSourceIDs: [String]
}

struct MetricSourceRecordCount: Codable, Equatable {
    let metricID: String
    let sourceID: String
    let count: Int
}

struct ExportReport: Codable, Equatable {
    let requestedMetricIDs: [String]
    let csvRecordCount: Int
    let fhirResourceCount: Int
    let skippedForFHIR: [SkippedMetricReason]
    let requestedSourcesByMetric: [RequestedMetricSourceSelection]
    let filteredRecordCountsByMetricSource: [MetricSourceRecordCount]

    private enum CodingKeys: String, CodingKey {
        case requestedMetricIDs
        case csvRecordCount
        case fhirResourceCount
        case skippedForFHIR
        case requestedSourcesByMetric
        case filteredRecordCountsByMetricSource
    }

    init(
        requestedMetricIDs: [String],
        csvRecordCount: Int,
        fhirResourceCount: Int,
        skippedForFHIR: [SkippedMetricReason],
        requestedSourcesByMetric: [RequestedMetricSourceSelection],
        filteredRecordCountsByMetricSource: [MetricSourceRecordCount]
    ) {
        self.requestedMetricIDs = requestedMetricIDs
        self.csvRecordCount = csvRecordCount
        self.fhirResourceCount = fhirResourceCount
        self.skippedForFHIR = skippedForFHIR
        self.requestedSourcesByMetric = requestedSourcesByMetric
        self.filteredRecordCountsByMetricSource = filteredRecordCountsByMetricSource
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requestedMetricIDs = try container.decode([String].self, forKey: .requestedMetricIDs)
        csvRecordCount = try container.decode(Int.self, forKey: .csvRecordCount)
        fhirResourceCount = try container.decode(Int.self, forKey: .fhirResourceCount)
        skippedForFHIR = try container.decode([SkippedMetricReason].self, forKey: .skippedForFHIR)
        requestedSourcesByMetric = try container.decodeIfPresent([RequestedMetricSourceSelection].self, forKey: .requestedSourcesByMetric) ?? []
        filteredRecordCountsByMetricSource = try container.decodeIfPresent([MetricSourceRecordCount].self, forKey: .filteredRecordCountsByMetricSource) ?? []
    }
}

struct ExportArtifacts {
    let csvURL: URL
    let fhirURL: URL
    let reportURL: URL
    let report: ExportReport
}
