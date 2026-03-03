//
//  MultiMetricExportTests.swift
//  ExportHealthDataTests
//

import Foundation
import HealthKit
import Testing
@testable import ExportHealthData

@MainActor
struct MultiMetricExportTests {
    @Test("AuthorizationManager requests access for multiple metrics")
    func authorizationGenericSuccess() async {
        let store = StubHealthStore()
        store.authorizationResult = (true, nil)
        let manager = AuthorizationManager(healthStore: store)

        let result = await withCheckedContinuation { continuation in
            manager.requestAccess(for: [HealthMetricCatalog.stepCount, HealthMetricCatalog.defaultMetrics.last!]) { value in
                continuation.resume(returning: value)
            }
        }

        switch result {
        case .success:
            #expect(store.didRequestAuthorization)
        case .failure:
            #expect(Bool(false))
        }
    }

    @Test("AuthorizationManager returns typeUnavailable for invalid metric definition")
    func authorizationGenericUnavailableType() async {
        let store = StubHealthStore()
        let manager = AuthorizationManager(healthStore: store)
        let invalidMetric = HealthMetricDefinition(
            id: "invalid.metric",
            displayName: "Invalid",
            kind: .quantity,
            objectTypeIdentifier: "not_real_identifier",
            defaultUnit: .count,
            csvValueStrategy: .quantityInDefaultUnit
        )

        let result = await withCheckedContinuation { continuation in
            manager.requestAccess(for: [invalidMetric]) { value in
                continuation.resume(returning: value)
            }
        }

        switch result {
        case .failure(let error):
            #expect(error == .typeUnavailable)
        case .success:
            #expect(Bool(false))
        }
    }

    @Test("MetricSourceSelection codable roundtrip")
    func sourceSelectionCodableRoundtrip() throws {
        let source = MetricSourceID(bundleIdentifier: "com.apple.health.watch", sourceName: "Apple Watch")
        let variant = MetricSourceVariantID(baseSource: source, productType: "Watch7,2", deviceLocalIdentifier: "abc")
        let selection: MetricSourceSelection = .selected([.source(source), .variant(variant)])

        let data = try JSONEncoder().encode(selection)
        let decoded = try JSONDecoder().decode(MetricSourceSelection.self, from: data)
        #expect(decoded == selection)
    }

    @Test("CombinedCSVTransformer outputs mixed metric rows with source audit columns")
    func combinedCSVTransform() {
        let transformer = CombinedCSVTransformer()
        let first = makeRecord(
            metricID: "quantity.stepCount",
            metricName: "Step Count",
            value: "1000",
            unit: "count",
            sample: makeStepSample(value: 1000, start: Date(timeIntervalSince1970: 1_735_689_600)),
            sourceName: "iPhone",
            sourceBundleIdentifier: "com.apple.health.iphone",
            sourceProductType: "iPhone15,2",
            sourceDeviceLocalIdentifier: "phone-device"
        )
        let second = makeRecord(
            metricID: "category.sleepAnalysis",
            metricName: "Sleep Analysis",
            value: "2",
            unit: nil,
            sample: makeSleepSample(value: 2, start: Date(timeIntervalSince1970: 1_735_776_000)),
            sourceName: "Apple Watch",
            sourceBundleIdentifier: "com.apple.health.watch",
            sourceProductType: "Watch7,2",
            sourceDeviceLocalIdentifier: "watch-device"
        )

        let csv = transformer.transform(records: [first, second])
        #expect(csv.contains("MetricID,MetricName,SampleType,SourceName,SourceBundleID,SourceProductType,SourceDeviceLocalID,Start,End,Value,Unit"))
        #expect(csv.contains(",iPhone,com.apple.health.iphone,iPhone15,2,phone-device,"))
        #expect(csv.contains(",Apple Watch,com.apple.health.watch,Watch7,2,watch-device,"))
    }

    @Test("FHIRBundleTransformer skips unconvertible records and emits bundle JSON")
    func fhirBundleTransformerSkipPolicy() throws {
        let converter = StubFHIRConverter()
        converter.failOnSampleTypeIdentifiers = [HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!.identifier]
        let transformer = FHIRBundleTransformer(converter: converter)

        let records = [
            makeRecord(
                metricID: "quantity.stepCount",
                metricName: "Step Count",
                value: "1000",
                unit: "count",
                sample: makeStepSample(value: 1000, start: Date(timeIntervalSince1970: 1_735_689_600))
            ),
            makeRecord(
                metricID: "category.sleepAnalysis",
                metricName: "Sleep Analysis",
                value: "2",
                unit: nil,
                sample: makeSleepSample(value: 2, start: Date(timeIntervalSince1970: 1_735_689_600))
            )
        ]

        let result = try transformer.transform(records: records)
        #expect(result.resourceCount == 1)
        #expect(result.skippedForFHIR == [SkippedMetricReason(metricID: "category.sleepAnalysis", reason: "fhir_conversion_failed", count: 1)])
        #expect(result.json.contains("\"resourceType\":\"Bundle\""))
    }

    @Test("HealthDataExportService exports artifacts and includes source selection report")
    func exportServiceSuccess() async throws {
        let store = StubHealthStore()
        let query = StubSampleQuery()
        let sourceDiscovery = StubSourceDiscovery()
        let converter = StubFHIRConverter()
        converter.failOnSampleTypeIdentifiers = [HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!.identifier]
        let fhirTransformer = FHIRBundleTransformer(converter: converter)
        let fileSystem = SpyFileSystem()
        let directory = URL(fileURLWithPath: "/tmp/export-health-tests")
        let storage = FileStorageManager(directoryURL: directory, fileSystem: fileSystem)

        let stepMetric = HealthMetricCatalog.stepCount
        let sleepMetric = try #require(HealthMetricCatalog.metric(id: "category.sleepAnalysis"))
        let stepSource = MetricSourceID(bundleIdentifier: "com.apple.health.iphone", sourceName: "iPhone")
        let sleepSource = MetricSourceID(bundleIdentifier: "com.apple.health.watch", sourceName: "Apple Watch")
        sourceDiscovery.responses = [
            stepMetric.id: .success([makeSourceCandidate(stepSource)]),
            sleepMetric.id: .success([makeSourceCandidate(sleepSource)])
        ]
        query.responses = [
            stepMetric.id: .success([makeStepSample(value: 1500, start: Date(timeIntervalSince1970: 1_735_689_600))]),
            sleepMetric.id: .success([makeSleepSample(value: 2, start: Date(timeIntervalSince1970: 1_735_776_000))])
        ]

        let service = HealthDataExportService(
            healthStore: store,
            sampleQuery: query,
            sourceDiscovery: sourceDiscovery,
            sampleMapper: ExportSampleMapper(),
            csvTransformer: CombinedCSVTransformer(),
            fhirTransformer: fhirTransformer,
            fileStorageManager: storage
        )

        let selections: [String: MetricSourceSelection] = [
            stepMetric.id: .selected([.source(stepSource)]),
            sleepMetric.id: .selected([.source(sleepSource)])
        ]

        let artifacts = try await service.export(
            metrics: [stepMetric, sleepMetric],
            from: Date(timeIntervalSince1970: 1_735_600_000),
            to: Date(timeIntervalSince1970: 1_735_900_000),
            sourceSelections: selections
        )

        #expect(artifacts.report.csvRecordCount == 2)
        #expect(artifacts.report.fhirResourceCount == 1)
        #expect(artifacts.report.requestedSourcesByMetric.count == 2)
        #expect(artifacts.report.filteredRecordCountsByMetricSource.count >= 1)
        #expect(artifacts.csvURL.lastPathComponent.hasSuffix(".csv"))
        #expect(artifacts.fhirURL.lastPathComponent.hasSuffix(".fhir.json"))
        #expect(artifacts.reportURL.lastPathComponent.hasSuffix(".report.json"))
        #expect(fileSystem.writes.count == 3)
        #expect(query.selectionsByMetric[stepMetric.id] == .selected([.source(stepSource)]))
    }

    @Test("HealthDataExportService fails when source discovery fails")
    func exportServiceSourceDiscoveryFailure() async {
        let store = StubHealthStore()
        let query = StubSampleQuery()
        let sourceDiscovery = StubSourceDiscovery()
        let metric = HealthMetricCatalog.stepCount
        sourceDiscovery.responses = [
            metric.id: .failure(NSError(domain: "tests.discovery", code: 1))
        ]

        let service = HealthDataExportService(
            healthStore: store,
            sampleQuery: query,
            sourceDiscovery: sourceDiscovery,
            fileStorageManager: FileStorageManager(
                directoryURL: URL(fileURLWithPath: "/tmp/export-health-tests"),
                fileSystem: SpyFileSystem()
            )
        )

        do {
            _ = try await service.export(
                metrics: [metric],
                from: Date(timeIntervalSince1970: 1_735_600_000),
                to: Date(timeIntervalSince1970: 1_735_900_000)
            )
            #expect(Bool(false))
        } catch let error as AppError {
            #expect(error == .sourceDiscoveryFailed(metricID: metric.id))
        } catch {
            #expect(Bool(false))
        }
    }

    @Test("HealthDataExportService fails for invalid source selection")
    func exportServiceInvalidSourceSelection() async {
        let store = StubHealthStore()
        let query = StubSampleQuery()
        let sourceDiscovery = StubSourceDiscovery()
        let metric = HealthMetricCatalog.stepCount
        sourceDiscovery.responses = [
            metric.id: .success([makeSourceCandidate(MetricSourceID(bundleIdentifier: "com.apple.health.iphone", sourceName: "iPhone"))])
        ]

        let service = HealthDataExportService(
            healthStore: store,
            sampleQuery: query,
            sourceDiscovery: sourceDiscovery,
            fileStorageManager: FileStorageManager(
                directoryURL: URL(fileURLWithPath: "/tmp/export-health-tests"),
                fileSystem: SpyFileSystem()
            )
        )

        let invalid = MetricSourceID(bundleIdentifier: "com.apple.health.watch", sourceName: "Apple Watch")

        do {
            _ = try await service.export(
                metrics: [metric],
                from: Date(timeIntervalSince1970: 1_735_600_000),
                to: Date(timeIntervalSince1970: 1_735_900_000),
                sourceSelections: [metric.id: .selected([.source(invalid)])]
            )
            #expect(Bool(false))
        } catch let error as AppError {
            #expect(error == .sourceSelectionInvalid(metricID: metric.id))
        } catch {
            #expect(Bool(false))
        }
    }

    @Test("HealthDataExportService maps HKErrorDatabaseInaccessible to deviceLocked")
    func exportServiceDeviceLocked() async {
        let store = StubHealthStore()
        let query = StubSampleQuery()
        let sourceDiscovery = StubSourceDiscovery()
        let metric = HealthMetricCatalog.stepCount
        let stepSource = MetricSourceID(bundleIdentifier: "com.apple.health.iphone", sourceName: "iPhone")
        sourceDiscovery.responses = [
            metric.id: .success([makeSourceCandidate(stepSource)])
        ]
        query.responses = [
            metric.id: .failure(NSError(domain: HKErrorDomain, code: 6))
        ]

        let service = HealthDataExportService(
            healthStore: store,
            sampleQuery: query,
            sourceDiscovery: sourceDiscovery,
            fileStorageManager: FileStorageManager(
                directoryURL: URL(fileURLWithPath: "/tmp/export-health-tests"),
                fileSystem: SpyFileSystem()
            )
        )

        do {
            _ = try await service.export(
                metrics: [metric],
                from: Date(timeIntervalSince1970: 1_735_600_000),
                to: Date(timeIntervalSince1970: 1_735_900_000),
                sourceSelections: [metric.id: .selected([.source(stepSource)])]
            )
            #expect(Bool(false))
        } catch let error as AppError {
            #expect(error == .deviceLocked)
        } catch {
            #expect(Bool(false))
        }
    }

    private func makeStepSample(value: Double, start: Date) -> HKQuantitySample {
        let type = HKObjectType.quantityType(forIdentifier: .stepCount)!
        let quantity = HKQuantity(unit: HKUnit.count(), doubleValue: value)
        return HKQuantitySample(type: type, quantity: quantity, start: start, end: start.addingTimeInterval(3600))
    }

    private func makeSleepSample(value: Int, start: Date) -> HKCategorySample {
        let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
        return HKCategorySample(type: type, value: value, start: start, end: start.addingTimeInterval(3600))
    }

    private func makeSourceCandidate(_ source: MetricSourceID) -> MetricSourceCandidate {
        MetricSourceCandidate(
            id: .source(source),
            displayName: source.displayName,
            baseSource: source,
            variant: nil,
            kind: .source,
            hkSource: nil
        )
    }

    private func makeRecord(
        metricID: String,
        metricName: String,
        value: String,
        unit: String?,
        sample: HKSample,
        sourceName: String = "Unknown Source",
        sourceBundleIdentifier: String = "unknown.bundle.id",
        sourceProductType: String? = nil,
        sourceDeviceLocalIdentifier: String? = nil
    ) -> ExportSampleRecord {
        ExportSampleRecord(
            metricID: metricID,
            metricDisplayName: metricName,
            sampleTypeIdentifier: sample.sampleType.identifier,
            sourceName: sourceName,
            sourceBundleIdentifier: sourceBundleIdentifier,
            sourceProductType: sourceProductType,
            sourceDeviceLocalIdentifier: sourceDeviceLocalIdentifier,
            startDate: sample.startDate,
            endDate: sample.endDate,
            valueString: value,
            unitString: unit,
            rawSample: sample
        )
    }
}

@MainActor
private final class StubHealthStore: HealthStoreProtocol {
    var authorizationResult: (Bool, Error?) = (true, nil)
    private(set) var didRequestAuthorization = false

    func requestAuthorization(
        toShare typesToShare: Set<HKSampleType>?,
        read typesToRead: Set<HKObjectType>?,
        completion: @escaping (Bool, Error?) -> Void
    ) {
        _ = typesToShare
        _ = typesToRead
        didRequestAuthorization = true
        completion(authorizationResult.0, authorizationResult.1)
    }

    func execute(_ query: HKQuery) {
        _ = query
    }
}

@MainActor
private final class StubSourceDiscovery: HealthSourceDiscoveryProtocol {
    var responses: [String: Result<[MetricSourceCandidate], Error>] = [:]

    func fetchSources(
        for metric: HealthMetricDefinition,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[MetricSourceCandidate], Error>) -> Void
    ) {
        _ = healthStore
        completion(responses[metric.id] ?? .success([]))
    }
}

@MainActor
private final class StubSampleQuery: HealthSampleQueryProtocol {
    var responses: [String: Result<[HKSample], Error>] = [:]
    private(set) var selectionsByMetric: [String: MetricSourceSelection] = [:]

    func fetchSamples(
        for metric: HealthMetricDefinition,
        from startDate: Date,
        to endDate: Date,
        sourceSelection: MetricSourceSelection,
        sourceCandidates: [MetricSourceCandidate],
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[HKSample], Error>) -> Void
    ) {
        _ = startDate
        _ = endDate
        _ = sourceCandidates
        _ = healthStore
        selectionsByMetric[metric.id] = sourceSelection
        completion(responses[metric.id] ?? .success([]))
    }
}

private final class StubFHIRConverter: HealthKitFHIRResourceConverting {
    var failOnSampleTypeIdentifiers: Set<String> = []

    func convert(sample: HKSample) throws -> [String: Any] {
        if failOnSampleTypeIdentifiers.contains(sample.sampleType.identifier) {
            throw NSError(domain: "tests.fhir", code: 1)
        }

        return [
            "resourceType": "Observation",
            "id": sample.uuid.uuidString
        ]
    }
}

private final class SpyFileSystem: FileSystemProtocol {
    private(set) var writes: [URL: Data] = [:]
    private(set) var attributes: [String: [FileAttributeKey: Any]] = [:]

    func write(_ data: Data, to url: URL) throws {
        writes[url] = data
    }

    func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws {
        self.attributes[path] = attributes
    }

    func removeItem(at url: URL) throws {
        writes.removeValue(forKey: url)
    }
}
