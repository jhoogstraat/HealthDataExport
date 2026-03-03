//
//  ExportViewModel.swift
//  ExportHealthData
//

import Combine
import Foundation
import HealthKit

enum DevelopmentMenuSection: String, CaseIterable, Identifiable {
    case runExport = "Run Export"
    case exportsAndJobs = "Exports & Jobs"

    var id: String { rawValue }
}

struct ExportFilePreview: Identifiable {
    let id = UUID()
    let title: String
    let path: String
    let content: String
    let isTruncated: Bool
}

struct ExportHistoryItem: Identifiable {
    let id: String
    let timestamp: String
    let createdAt: Date?
    let csvURL: URL?
    let fhirURL: URL?
    let reportURL: URL?
    let report: ExportReport?
}

struct ExportJob: Identifiable {
    enum State {
        case running
        case succeeded
        case failed
    }

    let id: UUID
    let startedAt: Date
    var finishedAt: Date?
    var state: State
    var progress: Double
    var metricNames: [String]
    var message: String
}

@MainActor
final class ExportViewModel: ObservableObject {
    @Published var selectedSection: DevelopmentMenuSection = .exportsAndJobs
    @Published var selectedMetricIDs: Set<String>
    @Published var sourceSelectionsByMetricID: [String: MetricSourceSelection]
    @Published var startDate: Date
    @Published var endDate: Date
    @Published var isExporting = false
    @Published var isAuthorizing = false
    @Published var progress: Double = 0
    @Published var statusMessage = ""
    @Published var csvURL: URL?
    @Published var fhirURL: URL?
    @Published var reportURL: URL?
    @Published private(set) var exportHistory: [ExportHistoryItem] = []
    @Published private(set) var exportJobs: [ExportJob] = []
    @Published private(set) var sourceCandidatesByMetricID: [String: [MetricSourceCandidate]] = [:]
    @Published private(set) var sourceLoadingMetricIDs: Set<String> = []

    let metrics: [HealthMetricDefinition]

    private let healthStore: HealthStoreProtocol
    private let authorizationManager: AuthorizationManager
    private let exportService: HealthDataExportService
    private let sourceDiscovery: HealthSourceDiscoveryProtocol
    private let sourceVariantDiscovery: HealthSourceVariantDiscoveryProtocol
    private var progressCancellable: AnyCancellable?
    private let userDefaults: UserDefaults

    init(
        metrics: [HealthMetricDefinition] = HealthMetricCatalog.defaultMetrics,
        healthStore: HealthStoreProtocol = HealthKitStore(),
        sourceDiscovery: HealthSourceDiscoveryProtocol = HealthKitSourceDiscoveryEngine(),
        sourceVariantDiscovery: HealthSourceVariantDiscoveryProtocol = HealthKitSourceVariantDiscoveryEngine(),
        userDefaults: UserDefaults = .standard
    ) {
        self.metrics = metrics.sorted { $0.displayName < $1.displayName }
        self.healthStore = healthStore
        self.authorizationManager = AuthorizationManager(healthStore: healthStore)
        self.sourceDiscovery = sourceDiscovery
        self.sourceVariantDiscovery = sourceVariantDiscovery
        self.exportService = HealthDataExportService(
            healthStore: healthStore,
            sourceDiscovery: sourceDiscovery
        )
        self.startDate = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        self.endDate = Date()

        let persisted = userDefaults.array(forKey: Self.selectionKey) as? [String] ?? []
        if persisted.isEmpty {
            self.selectedMetricIDs = [HealthMetricCatalog.stepCount.id]
        } else {
            self.selectedMetricIDs = Set(persisted)
        }

        self.sourceSelectionsByMetricID = Self.loadSourceSelections(userDefaults: userDefaults)
        self.userDefaults = userDefaults

        // One-time migration cleanup for removed global source filter keys.
        userDefaults.removeObject(forKey: Self.legacySourceFilterModeKey)
        userDefaults.removeObject(forKey: Self.legacySourceFilterTextKey)

        refreshExportHistory()
    }

    var quantityMetrics: [HealthMetricDefinition] {
        metrics.filter { $0.kind == .quantity }
    }

    var categoryMetrics: [HealthMetricDefinition] {
        metrics.filter { $0.kind == .category }
    }

    func isSelected(_ metric: HealthMetricDefinition) -> Bool {
        selectedMetricIDs.contains(metric.id)
    }

    func toggleSelection(_ metric: HealthMetricDefinition) {
        if selectedMetricIDs.contains(metric.id) {
            selectedMetricIDs.remove(metric.id)
        } else {
            selectedMetricIDs.insert(metric.id)
        }
        persistSelection()
    }

    func requestAuthorization() async {
        guard !selectedMetrics.isEmpty else {
            statusMessage = "Select at least one metric first."
            return
        }

        isAuthorizing = true
        defer { isAuthorizing = false }

        let result = await withCheckedContinuation { continuation in
            authorizationManager.requestAccess(for: selectedMetrics) { result in
                continuation.resume(returning: result)
            }
        }

        switch result {
        case .success:
            statusMessage = "Authorization granted."
        case .failure(let error):
            statusMessage = "Authorization failed: \(Self.message(for: error))"
        }
    }

    func exportSelectedMetrics() async {
        guard !selectedMetrics.isEmpty else {
            statusMessage = "Select at least one metric first."
            return
        }

        guard startDate <= endDate else {
            statusMessage = "Start date must be before end date."
            return
        }

        isExporting = true
        progress = 0
        statusMessage = "Export started..."
        csvURL = nil
        fhirURL = nil
        reportURL = nil
        let jobID = UUID()
        let metricNames = selectedMetrics.map(\ .displayName)
        exportJobs.insert(
            ExportJob(
                id: jobID,
                startedAt: Date(),
                finishedAt: nil,
                state: .running,
                progress: 0,
                metricNames: metricNames,
                message: "Export running"
            ),
            at: 0
        )

        progressCancellable = exportService.progressPublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.progress = value
                self?.updateJob(id: jobID) { job in
                    job.progress = value
                }
            }

        defer {
            isExporting = false
            progressCancellable?.cancel()
            progressCancellable = nil
        }

        do {
            for metric in selectedMetrics {
                try await loadSourcesThrowing(for: metric.id, forceRefresh: false)
            }

            let artifacts = try await exportService.export(
                metrics: selectedMetrics,
                from: startDate,
                to: endDate,
                sourceSelections: sourceSelectionsByMetricID
            )

            csvURL = artifacts.csvURL
            fhirURL = artifacts.fhirURL
            reportURL = artifacts.reportURL
            statusMessage = "Export finished. CSV: \(artifacts.report.csvRecordCount), FHIR: \(artifacts.report.fhirResourceCount)"
            updateJob(id: jobID) { job in
                job.state = .succeeded
                job.finishedAt = Date()
                job.progress = 1.0
                job.message = "Completed. CSV \(artifacts.report.csvRecordCount), FHIR \(artifacts.report.fhirResourceCount)"
            }
            refreshExportHistory()
        } catch let error as AppError {
            statusMessage = "Export failed: \(Self.message(for: error))"
            updateJob(id: jobID) { job in
                job.state = .failed
                job.finishedAt = Date()
                job.message = "Failed: \(Self.message(for: error))"
            }
        } catch {
            statusMessage = "Export failed: \(error.localizedDescription)"
            updateJob(id: jobID) { job in
                job.state = .failed
                job.finishedAt = Date()
                job.message = "Failed: \(error.localizedDescription)"
            }
        }
    }

    func refreshExportHistory() {
        let directory = Self.defaultExportDirectory()
        let fileManager = FileManager.default
        let urls = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var grouped: [String: (csv: URL?, fhir: URL?, report: URL?)] = [:]
        for url in urls {
            let name = url.lastPathComponent
            guard let (timestamp, kind) = Self.parseExportFile(name: name) else {
                continue
            }

            var bucket = grouped[timestamp] ?? (nil, nil, nil)
            switch kind {
            case .csv:
                bucket.csv = url
            case .fhir:
                bucket.fhir = url
            case .report:
                bucket.report = url
            }
            grouped[timestamp] = bucket
        }

        exportHistory = grouped.map { timestamp, bucket in
            let report = bucket.report.flatMap { url -> ExportReport? in
                guard let data = try? Data(contentsOf: url) else {
                    return nil
                }
                return try? JSONDecoder().decode(ExportReport.self, from: data)
            }

            return ExportHistoryItem(
                id: timestamp,
                timestamp: timestamp,
                createdAt: Self.timestampDate(from: timestamp),
                csvURL: bucket.csv,
                fhirURL: bucket.fhir,
                reportURL: bucket.report,
                report: report
            )
        }
        .sorted { $0.timestamp > $1.timestamp }
    }

    func makePreview(for url: URL) throws -> ExportFilePreview {
        let data = try Data(contentsOf: url)
        let content: String

        if url.lastPathComponent.hasSuffix(".json"),
           let object = try? JSONSerialization.jsonObject(with: data),
           let prettyData = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let prettyString = String(data: prettyData, encoding: .utf8) {
            content = prettyString
        } else {
            content = String(decoding: data, as: UTF8.self)
        }

        let maxCharacters = 120_000
        let truncatedContent: String
        let isTruncated: Bool
        if content.count > maxCharacters {
            truncatedContent = String(content.prefix(maxCharacters))
            isTruncated = true
        } else {
            truncatedContent = content
            isTruncated = false
        }

        return ExportFilePreview(
            title: url.lastPathComponent,
            path: url.path,
            content: truncatedContent,
            isTruncated: isTruncated
        )
    }

    func loadSources(for metricID: String, forceRefresh: Bool = false) async {
        do {
            try await loadSourcesThrowing(for: metricID, forceRefresh: forceRefresh)
        } catch {
            statusMessage = "Source discovery failed: \(error.localizedDescription)"
        }
    }

    func loadVariants(for metricID: String, baseSource: MetricSourceID) async {
        guard let metric = metrics.first(where: { $0.id == metricID }) else {
            return
        }

        if sourceLoadingMetricIDs.contains(metricID) {
            return
        }

        sourceLoadingMetricIDs.insert(metricID)
        defer { sourceLoadingMetricIDs.remove(metricID) }

        do {
            let variants = try await withCheckedThrowingContinuation { continuation in
                sourceVariantDiscovery.fetchVariants(
                    for: metric,
                    source: baseSource,
                    healthStore: healthStore
                ) { result in
                    continuation.resume(with: result)
                }
            }

            let existing = sourceCandidatesByMetricID[metricID] ?? []
            sourceCandidatesByMetricID[metricID] = mergeCandidates(existing: existing, incoming: variants)
        } catch {
            statusMessage = "Variant discovery failed for \(metric.displayName)."
        }
    }

    func isSourceLoading(_ metricID: String) -> Bool {
        sourceLoadingMetricIDs.contains(metricID)
    }

    func sourceSummary(for metricID: String) -> String {
        let selection = sourceSelectionsByMetricID[metricID] ?? .all
        let totalBaseSources = baseSources(for: metricID).count

        switch selection {
        case .all:
            return totalBaseSources > 0 ? "All sources (\(totalBaseSources))" : "All sources"
        case .selected(let selected):
            let selectedCount = selected.count
            let denominator = max(totalBaseSources, selectedCount)
            return "\(selectedCount) selected of \(denominator)"
        }
    }

    func isUsingAllSources(metricID: String) -> Bool {
        if case .all = sourceSelectionsByMetricID[metricID] ?? .all {
            return true
        }
        return false
    }

    func setUseAllSources(metricID: String, useAll: Bool) {
        if useAll {
            sourceSelectionsByMetricID[metricID] = .all
        } else {
            sourceSelectionsByMetricID[metricID] = .selected([])
        }
        persistSourceSelections()
    }

    func isSourceSelected(metricID: String, sourceID: MetricSourceCandidateID) -> Bool {
        let selection = sourceSelectionsByMetricID[metricID] ?? .all
        switch selection {
        case .all:
            return true
        case .selected(let selected):
            return selected.contains(sourceID)
        }
    }

    func toggleSource(metricID: String, sourceID: MetricSourceCandidateID) {
        let current = sourceSelectionsByMetricID[metricID] ?? .all
        switch current {
        case .all:
            sourceSelectionsByMetricID[metricID] = .selected([sourceID])
        case .selected(var selected):
            if selected.contains(sourceID) {
                selected.remove(sourceID)
            } else {
                selected.insert(sourceID)
            }
            sourceSelectionsByMetricID[metricID] = .selected(selected)
        }
        persistSourceSelections()
    }

    func setAllSources(metricID: String) {
        sourceSelectionsByMetricID[metricID] = .all
        persistSourceSelections()
    }

    func baseSources(for metricID: String) -> [MetricSourceCandidate] {
        (sourceCandidatesByMetricID[metricID] ?? [])
            .filter { $0.kind == .source }
            .sorted { $0.displayName < $1.displayName }
    }

    func variants(for metricID: String, baseSource: MetricSourceID) -> [MetricSourceCandidate] {
        (sourceCandidatesByMetricID[metricID] ?? [])
            .filter { $0.kind == .variant && $0.baseSource == baseSource }
            .sorted { $0.displayName < $1.displayName }
    }

    private func loadSourcesThrowing(for metricID: String, forceRefresh: Bool) async throws {
        if !forceRefresh, sourceCandidatesByMetricID[metricID] != nil {
            return
        }

        guard let metric = metrics.first(where: { $0.id == metricID }) else {
            return
        }

        if sourceLoadingMetricIDs.contains(metricID) {
            return
        }

        sourceLoadingMetricIDs.insert(metricID)
        defer { sourceLoadingMetricIDs.remove(metricID) }

        let sources = try await withCheckedThrowingContinuation { continuation in
            sourceDiscovery.fetchSources(for: metric, healthStore: healthStore) { result in
                continuation.resume(with: result)
            }
        }

        let existing = sourceCandidatesByMetricID[metricID] ?? []
        sourceCandidatesByMetricID[metricID] = mergeCandidates(existing: existing, incoming: sources)
        if sourceSelectionsByMetricID[metricID] == nil {
            sourceSelectionsByMetricID[metricID] = .all
            persistSourceSelections()
        }
    }

    private func mergeCandidates(
        existing: [MetricSourceCandidate],
        incoming: [MetricSourceCandidate]
    ) -> [MetricSourceCandidate] {
        var merged: [MetricSourceCandidateID: MetricSourceCandidate] = [:]
        for candidate in existing + incoming {
            merged[candidate.id] = candidate
        }

        return merged.values.sorted { lhs, rhs in
            if lhs.kind == rhs.kind {
                return lhs.displayName < rhs.displayName
            }
            if lhs.kind == .source {
                return true
            }
            return false
        }
    }

    private var selectedMetrics: [HealthMetricDefinition] {
        metrics.filter { selectedMetricIDs.contains($0.id) }
    }

    private func persistSelection() {
        userDefaults.set(Array(selectedMetricIDs).sorted(), forKey: Self.selectionKey)
    }

    private func persistSourceSelections() {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(sourceSelectionsByMetricID) {
            userDefaults.set(data, forKey: Self.sourceSelectionsKey)
        }
    }

    private func updateJob(id: UUID, mutate: (inout ExportJob) -> Void) {
        guard let index = exportJobs.firstIndex(where: { $0.id == id }) else {
            return
        }
        mutate(&exportJobs[index])
    }

    private static func loadSourceSelections(userDefaults: UserDefaults) -> [String: MetricSourceSelection] {
        guard let data = userDefaults.data(forKey: sourceSelectionsKey),
              let decoded = try? JSONDecoder().decode([String: MetricSourceSelection].self, from: data) else {
            return [:]
        }

        return decoded
    }

    private static func message(for error: HealthAuthError) -> String {
        switch error {
        case .typeUnavailable:
            return "Metric type unavailable on this device."
        case .deniedOrCancelled:
            return "Permission denied or cancelled."
        case .requestFailed:
            return "Health authorization request failed."
        }
    }

    private static func message(for error: AppError) -> String {
        switch error {
        case .deviceLocked:
            return "Health database is inaccessible while device is locked."
        case .diskFull:
            return "Disk is full."
        case .healthDataUnavailable:
            return "No valid metrics selected."
        case .queryFailed:
            return "Data query failed for all selected metrics."
        case .fileWriteFailed:
            return "Could not write export files."
        case .sourceDiscoveryFailed(let metricID):
            return "Source discovery failed for \(metricID)."
        case .sourceSelectionInvalid(let metricID):
            return "Source selection is invalid for \(metricID)."
        }
    }

    private static let selectionKey = "selected_metric_ids"
    private static let sourceSelectionsKey = "source_selections_by_metric"
    private static let legacySourceFilterModeKey = "source_filter_mode"
    private static let legacySourceFilterTextKey = "source_filter_text"

    private enum ExportFileKind {
        case csv
        case fhir
        case report
    }

    private static func parseExportFile(name: String) -> (String, ExportFileKind)? {
        let prefix = "health_export_"
        guard name.hasPrefix(prefix) else {
            return nil
        }

        if name.hasSuffix(".csv") {
            let timestamp = String(name.dropFirst(prefix.count).dropLast(".csv".count))
            return (timestamp, .csv)
        }
        if name.hasSuffix(".fhir.json") {
            let timestamp = String(name.dropFirst(prefix.count).dropLast(".fhir.json".count))
            return (timestamp, .fhir)
        }
        if name.hasSuffix(".report.json") {
            let timestamp = String(name.dropFirst(prefix.count).dropLast(".report.json".count))
            return (timestamp, .report)
        }

        return nil
    }

    private static func timestampDate(from timestamp: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter.date(from: timestamp)
    }

    private static func defaultExportDirectory() -> URL {
        if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            return documents
        }
        return FileManager.default.temporaryDirectory
    }
}
