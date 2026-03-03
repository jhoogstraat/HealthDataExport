//
//  ExportHealthDataTests.swift
//  ExportHealthDataTests
//

import Combine
import Foundation
import HealthKit
import Testing
@testable import ExportHealthData

@MainActor
struct ExportHealthDataTests {

    @Test("A1: requestStepCountAccess returns success when access is granted")
    func authorizationSuccess() async {
        let store = MockHealthStore()
        store.authorizationResult = (true, nil)
        let manager = AuthorizationManager(healthStore: store)

        let result = await requestAccess(with: manager)
        switch result {
        case .success:
            #expect(Bool(true))
        case .failure:
            #expect(Bool(false))
        }
    }

    @Test("A2: requestStepCountAccess returns HealthAuthError on failure")
    func authorizationFailure() async {
        let store = MockHealthStore()
        store.authorizationResult = (false, NSError(domain: "tests", code: 1))
        let manager = AuthorizationManager(healthStore: store)

        let result = await requestAccess(with: manager)
        switch result {
        case .failure(let error):
            #expect(error == .requestFailed)
        case .success:
            #expect(Bool(false))
        }
    }

    @Test("B1: StepQueryEngine aggregates mock statistics into StepRecord values")
    func stepAggregationSuccess() async {
        let store = MockHealthStore()
        let now = Date(timeIntervalSince1970: 1_735_689_600) // 2025-01-01T00:00:00Z
        let day: TimeInterval = 86_400
        let buckets = [
            StepStatisticsBucket(startDate: now, endDate: now.addingTimeInterval(day), stepCount: 3_100),
            StepStatisticsBucket(startDate: now.addingTimeInterval(day), endDate: now.addingTimeInterval(day * 2), stepCount: 6_500),
            StepStatisticsBucket(startDate: now.addingTimeInterval(day * 2), endDate: now.addingTimeInterval(day * 3), stepCount: 8_900)
        ]
        let query = MockHealthQuery(result: .success(buckets))
        let engine = StepQueryEngine(healthStore: store, query: query)

        let result = await fetchSteps(with: engine, from: now, to: now.addingTimeInterval(day * 3))
        #expect(result == .success(buckets.map { StepRecord(startDate: $0.startDate, endDate: $0.endDate, stepCount: $0.stepCount) }))
    }

    @Test("B2: StepQueryEngine returns empty array when no statistics exist")
    func stepAggregationEmptyResult() async {
        let store = MockHealthStore()
        let query = MockHealthQuery(result: .success([]))
        let engine = StepQueryEngine(healthStore: store, query: query)

        let start = Date(timeIntervalSince1970: 1_735_689_600)
        let end = start.addingTimeInterval(86_400)
        let result = await fetchSteps(with: engine, from: start, to: end)

        #expect(result == .success([]))
    }

    @Test("B3: StepQueryEngine maps HKError.databaseInaccessible to AppError.deviceLocked")
    func stepAggregationDeviceLocked() async {
        let store = MockHealthStore()
        let lockError = NSError(domain: HKErrorDomain, code: 6)
        let query = MockHealthQuery(result: .failure(lockError))
        let engine = StepQueryEngine(healthStore: store, query: query)

        let start = Date(timeIntervalSince1970: 1_735_689_600)
        let end = start.addingTimeInterval(86_400)
        let result = await fetchSteps(with: engine, from: start, to: end)

        #expect(result == .failure(.deviceLocked))
    }

    @Test("C1: CSVTransformer creates header and ISO8601 rows")
    func csvGeneration() {
        let transformer = CSVTransformer()
        let records = [
            StepRecord(
                startDate: Date(timeIntervalSince1970: 1_735_689_600),
                endDate: Date(timeIntervalSince1970: 1_735_776_000),
                stepCount: 1_000
            ),
            StepRecord(
                startDate: Date(timeIntervalSince1970: 1_735_776_000),
                endDate: Date(timeIntervalSince1970: 1_735_862_400),
                stepCount: 2_000
            )
        ]

        let csv = transformer.transform(records: records)
        let expected = """
        Start,End,Steps
        2025-01-01T00:00:00Z,2025-01-02T00:00:00Z,1000
        2025-01-02T00:00:00Z,2025-01-03T00:00:00Z,2000
        """
        #expect(csv == expected)
    }

    @Test("C2: FHIRTransformer creates valid Observation JSON with LOINC 41950-7")
    func fhirGeneration() throws {
        let transformer = FHIRTransformer()
        let record = StepRecord(
            startDate: Date(timeIntervalSince1970: 1_735_689_600),
            endDate: Date(timeIntervalSince1970: 1_735_776_000),
            stepCount: 3_000
        )

        let json = try transformer.transform(record: record)
        let data = try #require(json.data(using: .utf8))
        let jsonObject = try JSONSerialization.jsonObject(with: data)
        let object = try #require(jsonObject as? [String: Any])
        let resourceType = object["resourceType"] as? String
        let code = (object["code"] as? [String: Any])?["coding"] as? [[String: Any]]
        let loincCode = code?.first?["code"] as? String

        #expect(resourceType == "Observation")
        #expect(loincCode == "41950-7")
    }

    @Test("C3: CSVTransformer enforces dot decimal separator regardless of locale")
    func csvDecimalSeparator() {
        let transformer = CSVTransformer(locale: Locale(identifier: "de_DE"))
        let records = [
            StepRecord(
                startDate: Date(timeIntervalSince1970: 1_735_689_600),
                endDate: Date(timeIntervalSince1970: 1_735_776_000),
                stepCount: 1234.5
            )
        ]

        let csv = transformer.transform(records: records)
        #expect(csv.contains(",1234.5"))
        #expect(!csv.contains(",1234,5"))
    }

    @Test("D1: FileStorageManager saves file with complete file protection")
    func fileSaveWithProtection() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let mockFileSystem = MockFileSystem()
        let manager = FileStorageManager(directoryURL: directory, fileSystem: mockFileSystem)
        let url = try manager.save(data: "hello", filename: "steps.csv")

        #expect(url == directory.appendingPathComponent("steps.csv"))
        #expect(mockFileSystem.writtenData == Data("hello".utf8))
        let requestedProtection = mockFileSystem.setAttributesCalls.last?.attributes[.protectionKey] as? FileProtectionType
        #expect(requestedProtection == .complete)
    }

    @Test("D2: FileStorageManager maps out-of-space writes to AppError.diskFull")
    func fileSaveDiskFull() {
        let mockFileSystem = MockFileSystem()
        mockFileSystem.writeError = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        let manager = FileStorageManager(
            directoryURL: FileManager.default.temporaryDirectory,
            fileSystem: mockFileSystem
        )

        do {
            _ = try manager.save(data: "hello", filename: "steps.csv")
            #expect(Bool(false))
        } catch let error as AppError {
            #expect(error == .diskFull)
        } catch {
            #expect(Bool(false))
        }
    }

    @Test("E1: ExportCoordinator publishes quarter progress updates on main thread")
    func progressUpdates() async throws {
        let coordinator = ExportCoordinator()
        let processor = MockBatchProcessor(totalBatches: 4)

        let collector = Task { await collectProgress(from: coordinator, count: 4) }
        try await coordinator.run(processor: processor)
        let updates = await collector.value
        #expect(updates.map(\.0) == [0.25, 0.5, 0.75, 1.0])
        #expect(updates.map(\.1) == [true, true, true, true])
    }

    @Test("F1: PHISafeLogger redacts PHI-like numeric values from logs")
    func phiFreeLogging() {
        var emitted: String = ""
        let logger = PHISafeLogger { message in
            emitted = message
        }

        let output = logger.log(error: MockLocalizedError(description: "Fehler bei 12000 Schritten"))
        #expect(!output.contains("12000"))
        #expect(!emitted.contains("12000"))
    }

    private func requestAccess(with manager: AuthorizationManager) async -> Result<Void, HealthAuthError> {
        await withCheckedContinuation { continuation in
            manager.requestStepCountAccess { result in
                continuation.resume(returning: result)
            }
        }
    }

    private func fetchSteps(
        with engine: StepQueryEngine,
        from startDate: Date,
        to endDate: Date
    ) async -> Result<[StepRecord], AppError> {
        await withCheckedContinuation { continuation in
            engine.fetchSteps(from: startDate, to: endDate) { result in
                continuation.resume(returning: result)
            }
        }
    }

    private func collectProgress(
        from coordinator: ExportCoordinator,
        count: Int
    ) async -> [(Double, Bool)] {
        var collected: [(Double, Bool)] = []
        var cancellable: AnyCancellable?

        return await withCheckedContinuation { continuation in
            cancellable = coordinator.progressPublisher.sink { value in
                collected.append((value, Thread.isMainThread))
                if collected.count == count {
                    cancellable?.cancel()
                    continuation.resume(returning: collected)
                }
            }
        }
    }
}

@MainActor
private final class MockHealthStore: HealthStoreProtocol {
    var authorizationResult: (Bool, Error?) = (true, nil)
    private(set) var executedQueries: [HKQuery] = []

    func requestAuthorization(
        toShare typesToShare: Set<HKSampleType>?,
        read typesToRead: Set<HKObjectType>?,
        completion: @escaping (Bool, Error?) -> Void
    ) {
        completion(authorizationResult.0, authorizationResult.1)
    }

    func execute(_ query: HKQuery) {
        executedQueries.append(query)
    }
}

@MainActor
private final class MockHealthQuery: HealthQueryProtocol {
    private let result: Result<[StepStatisticsBucket], Error>

    init(result: Result<[StepStatisticsBucket], Error>) {
        self.result = result
    }

    func execute(
        from startDate: Date,
        to endDate: Date,
        healthStore: HealthStoreProtocol,
        completion: @escaping (Result<[StepStatisticsBucket], Error>) -> Void
    ) {
        _ = startDate
        _ = endDate
        _ = healthStore
        completion(result)
    }
}

private final class MockFileSystem: FileSystemProtocol {
    var writeError: Error?
    var setAttributesError: Error?
    private(set) var writtenData: Data?
    private(set) var writeURL: URL?
    private(set) var setAttributesCalls: [(attributes: [FileAttributeKey: Any], path: String)] = []
    private(set) var removedURL: URL?

    func write(_ data: Data, to url: URL) throws {
        writtenData = data
        writeURL = url
        if let writeError {
            throw writeError
        }
    }

    func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws {
        setAttributesCalls.append((attributes: attributes, path: path))
        if let setAttributesError {
            throw setAttributesError
        }
    }

    func removeItem(at url: URL) throws {
        removedURL = url
    }
}

@MainActor
private struct MockBatchProcessor: BatchProcessingProtocol {
    let totalBatches: Int

    func processBatch(at index: Int) async throws {
        _ = index
    }
}

private struct MockLocalizedError: LocalizedError {
    let description: String

    var errorDescription: String? {
        description
    }
}
