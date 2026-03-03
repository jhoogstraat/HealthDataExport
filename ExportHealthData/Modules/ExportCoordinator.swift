//
//  ExportCoordinator.swift
//  ExportHealthData
//

import Combine
import Foundation

protocol BatchProcessingProtocol {
    var totalBatches: Int { get }
    func processBatch(at index: Int) async throws
}

final class ExportCoordinator {
    private let subject = PassthroughSubject<Double, Never>()

    var progressPublisher: AnyPublisher<Double, Never> {
        subject.eraseToAnyPublisher()
    }

    func run(processor: BatchProcessingProtocol) async throws {
        guard processor.totalBatches > 0 else {
            await MainActor.run {
                subject.send(1.0)
            }
            return
        }

        for index in 0..<processor.totalBatches {
            try await processor.processBatch(at: index)
            let progress = Double(index + 1) / Double(processor.totalBatches)
            await MainActor.run {
                subject.send(progress)
            }
        }
    }
}
