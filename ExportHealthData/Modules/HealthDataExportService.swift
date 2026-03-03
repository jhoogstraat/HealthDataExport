//
//  HealthDataExportService.swift
//  ExportHealthData
//

import Combine
import Foundation
import HealthKit

final class HealthDataExportService {
    private let healthStore: HealthStoreProtocol
    private let sampleQuery: HealthSampleQueryProtocol
    private let sourceDiscovery: HealthSourceDiscoveryProtocol
    private let sampleMapper: ExportSampleMapper
    private let csvTransformer: CombinedCSVTransformer
    private let fhirTransformer: FHIRBundleTransformer
    private let fileStorageManager: FileStorageManager
    private let logger: PHISafeLogger
    private let coordinator: ExportCoordinator

    init(
        healthStore: HealthStoreProtocol,
        sampleQuery: HealthSampleQueryProtocol = HealthKitSampleQueryEngine(),
        sourceDiscovery: HealthSourceDiscoveryProtocol = HealthKitSourceDiscoveryEngine(),
        sampleMapper: ExportSampleMapper = ExportSampleMapper(),
        csvTransformer: CombinedCSVTransformer = CombinedCSVTransformer(),
        fhirTransformer: FHIRBundleTransformer = FHIRBundleTransformer(),
        fileStorageManager: FileStorageManager? = nil,
        logger: PHISafeLogger = PHISafeLogger(),
        coordinator: ExportCoordinator = ExportCoordinator()
    ) {
        self.healthStore = healthStore
        self.sampleQuery = sampleQuery
        self.sourceDiscovery = sourceDiscovery
        self.sampleMapper = sampleMapper
        self.csvTransformer = csvTransformer
        self.fhirTransformer = fhirTransformer
        self.fileStorageManager = fileStorageManager ?? FileStorageManager(directoryURL: Self.defaultExportDirectory())
        self.logger = logger
        self.coordinator = coordinator
    }

    var progressPublisher: AnyPublisher<Double, Never> {
        coordinator.progressPublisher
    }

    func export(
        metrics: [HealthMetricDefinition],
        from startDate: Date,
        to endDate: Date,
        sourceSelections: [String: MetricSourceSelection] = [:]
    ) async throws -> ExportArtifacts {
        let activeMetrics = metrics.compactMap { metric -> HealthMetricDefinition? in
            metric.objectType == nil ? nil : metric
        }

        guard !activeMetrics.isEmpty else {
            throw AppError.healthDataUnavailable
        }

        var sourceCandidatesByMetricID: [String: [MetricSourceCandidate]] = [:]
        var normalizedSelectionsByMetricID: [String: MetricSourceSelection] = [:]

        for metric in activeMetrics {
            do {
                let candidates = try await discoverSources(for: metric)
                sourceCandidatesByMetricID[metric.id] = candidates
            } catch {
                _ = logger.log(error: error)
                throw AppError.sourceDiscoveryFailed(metricID: metric.id)
            }

            let selection = sourceSelections[metric.id] ?? .all
            guard isSelectionValid(selection, candidates: sourceCandidatesByMetricID[metric.id] ?? []) else {
                throw AppError.sourceSelectionInvalid(metricID: metric.id)
            }
            normalizedSelectionsByMetricID[metric.id] = selection
        }

        let processor = MetricBatchProcessor(
            metrics: activeMetrics,
            startDate: startDate,
            endDate: endDate,
            sourceSelectionsByMetricID: normalizedSelectionsByMetricID,
            sourceCandidatesByMetricID: sourceCandidatesByMetricID,
            sampleQuery: sampleQuery,
            sampleMapper: sampleMapper,
            healthStore: healthStore,
            logger: logger
        )

        try await coordinator.run(processor: processor)
        let queryResult = processor.result

        if queryResult.records.isEmpty && queryResult.queryFailures.count == activeMetrics.count {
            throw AppError.queryFailed
        }

        let csv = csvTransformer.transform(records: queryResult.records)
        let fhirResult = try fhirTransformer.transform(records: queryResult.records)

        let report = ExportReport(
            requestedMetricIDs: activeMetrics.map(\ .id),
            csvRecordCount: queryResult.records.count,
            fhirResourceCount: fhirResult.resourceCount,
            skippedForFHIR: mergeSkipReasons(query: queryResult.queryFailures, fhir: fhirResult.skippedForFHIR),
            requestedSourcesByMetric: requestedSourcesSummary(metrics: activeMetrics, selections: normalizedSelectionsByMetricID),
            filteredRecordCountsByMetricSource: sourceRecordCounts(records: queryResult.records)
        )

        let timestamp = Self.exportTimestamp()
        var savedURLs: [URL] = []

        do {
            let csvURL = try fileStorageManager.save(data: csv, filename: "health_export_\(timestamp).csv")
            savedURLs.append(csvURL)

            let fhirURL = try fileStorageManager.save(data: fhirResult.json, filename: "health_export_\(timestamp).fhir.json")
            savedURLs.append(fhirURL)

            let reportURL = try fileStorageManager.save(data: try serializeReport(report), filename: "health_export_\(timestamp).report.json")
            savedURLs.append(reportURL)

            return ExportArtifacts(csvURL: csvURL, fhirURL: fhirURL, reportURL: reportURL, report: report)
        } catch {
            cleanupSavedFiles(savedURLs)
            throw error
        }
    }

    private func discoverSources(for metric: HealthMetricDefinition) async throws -> [MetricSourceCandidate] {
        try await withCheckedThrowingContinuation { continuation in
            sourceDiscovery.fetchSources(for: metric, healthStore: healthStore) { result in
                continuation.resume(with: result)
            }
        }
    }

    private func isSelectionValid(_ selection: MetricSourceSelection, candidates: [MetricSourceCandidate]) -> Bool {
        switch selection {
        case .all:
            return true
        case .selected(let ids):
            let available = Set(candidates.map { $0.baseSource })
            return ids.allSatisfy { available.contains($0.baseSource) }
        }
    }

    private func requestedSourcesSummary(
        metrics: [HealthMetricDefinition],
        selections: [String: MetricSourceSelection]
    ) -> [RequestedMetricSourceSelection] {
        metrics.map { metric in
            let selection = selections[metric.id] ?? .all
            switch selection {
            case .all:
                return RequestedMetricSourceSelection(metricID: metric.id, mode: "all", selectedSourceIDs: [])
            case .selected(let ids):
                return RequestedMetricSourceSelection(
                    metricID: metric.id,
                    mode: "selected",
                    selectedSourceIDs: ids.map(\ .stableID).sorted()
                )
            }
        }
    }

    private func sourceRecordCounts(records: [ExportSampleRecord]) -> [MetricSourceRecordCount] {
        var counters: [String: Int] = [:]
        for record in records {
            let sourceID = MetricSourceID(
                bundleIdentifier: record.sourceBundleIdentifier,
                sourceName: record.sourceName
            ).stableID
            let key = "\(record.metricID)||\(sourceID)"
            counters[key, default: 0] += 1
        }

        return counters.compactMap { key, count in
            let parts = key.components(separatedBy: "||")
            guard parts.count == 2 else { return nil }
            return MetricSourceRecordCount(metricID: parts[0], sourceID: parts[1], count: count)
        }
        .sorted { lhs, rhs in
            if lhs.metricID == rhs.metricID {
                return lhs.sourceID < rhs.sourceID
            }
            return lhs.metricID < rhs.metricID
        }
    }

    private func serializeReport(_ report: ExportReport) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        guard let output = String(data: data, encoding: .utf8) else {
            throw AppError.fileWriteFailed
        }

        return output
    }

    private func mergeSkipReasons(
        query: [SkippedMetricReason],
        fhir: [SkippedMetricReason]
    ) -> [SkippedMetricReason] {
        var counters: [String: [String: Int]] = [:]
        for item in query + fhir {
            counters[item.metricID, default: [:]][item.reason, default: 0] += item.count
        }

        var merged: [SkippedMetricReason] = []
        for (metricID, reasons) in counters {
            for (reason, count) in reasons {
                merged.append(SkippedMetricReason(metricID: metricID, reason: reason, count: count))
            }
        }

        return merged.sorted {
            if $0.metricID == $1.metricID {
                return $0.reason < $1.reason
            }
            return $0.metricID < $1.metricID
        }
    }

    private static func exportTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter.string(from: Date())
    }

    private static func defaultExportDirectory() -> URL {
        if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            return documents
        }

        return FileManager.default.temporaryDirectory
    }

    private func cleanupSavedFiles(_ urls: [URL]) {
        let fileManager = FileManager.default
        for url in urls {
            try? fileManager.removeItem(at: url)
        }
    }
}

private final class MetricBatchProcessor: BatchProcessingProtocol {
    private let metrics: [HealthMetricDefinition]
    private let startDate: Date
    private let endDate: Date
    private let sourceSelectionsByMetricID: [String: MetricSourceSelection]
    private let sourceCandidatesByMetricID: [String: [MetricSourceCandidate]]
    private let sampleQuery: HealthSampleQueryProtocol
    private let sampleMapper: ExportSampleMapper
    private let healthStore: HealthStoreProtocol
    private let logger: PHISafeLogger

    private(set) var result = MetricQueryResult(records: [], queryFailures: [])

    init(
        metrics: [HealthMetricDefinition],
        startDate: Date,
        endDate: Date,
        sourceSelectionsByMetricID: [String: MetricSourceSelection],
        sourceCandidatesByMetricID: [String: [MetricSourceCandidate]],
        sampleQuery: HealthSampleQueryProtocol,
        sampleMapper: ExportSampleMapper,
        healthStore: HealthStoreProtocol,
        logger: PHISafeLogger
    ) {
        self.metrics = metrics
        self.startDate = startDate
        self.endDate = endDate
        self.sourceSelectionsByMetricID = sourceSelectionsByMetricID
        self.sourceCandidatesByMetricID = sourceCandidatesByMetricID
        self.sampleQuery = sampleQuery
        self.sampleMapper = sampleMapper
        self.healthStore = healthStore
        self.logger = logger
    }

    var totalBatches: Int {
        metrics.count
    }

    func processBatch(at index: Int) async throws {
        let metric = metrics[index]

        do {
            let selection = sourceSelectionsByMetricID[metric.id] ?? .all
            let candidates = sourceCandidatesByMetricID[metric.id] ?? []
            let samples = try await fetchSamples(metric: metric, selection: selection, candidates: candidates)
            let records = samples
                .compactMap { sampleMapper.map(sample: $0, metric: metric) }
            result.records.append(contentsOf: records)
        } catch {
            if Self.isDeviceLockedError(error) {
                throw AppError.deviceLocked
            }

            result.queryFailures.append(
                SkippedMetricReason(metricID: metric.id, reason: "query_failed", count: 1)
            )
            _ = logger.log(error: error)
        }
    }

    private func fetchSamples(
        metric: HealthMetricDefinition,
        selection: MetricSourceSelection,
        candidates: [MetricSourceCandidate]
    ) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            sampleQuery.fetchSamples(
                for: metric,
                from: startDate,
                to: endDate,
                sourceSelection: selection,
                sourceCandidates: candidates,
                healthStore: healthStore
            ) { result in
                continuation.resume(with: result)
            }
        }
    }

    private static func isDeviceLockedError(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == HKErrorDomain && nsError.code == 6
    }
}

private struct MetricQueryResult {
    var records: [ExportSampleRecord]
    var queryFailures: [SkippedMetricReason]
}
