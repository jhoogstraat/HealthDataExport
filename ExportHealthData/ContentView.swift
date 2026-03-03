//
//  ContentView.swift
//  ExportHealthData
//
//  Created by HOOGSTRAAT, JOSHUA on 01.03.26.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ExportViewModel()
    @State private var preview: ExportFilePreview?
    @State private var sourceMetric: HealthMetricDefinition?
    @State private var expandedBaseSourcesByMetricID: [String: Set<MetricSourceID>] = [:]

    var body: some View {
        NavigationStack {
            List {
                Section("Menu") {
                    Picker("Screen", selection: $viewModel.selectedSection) {
                        ForEach(DevelopmentMenuSection.allCases) { section in
                            Text(section.rawValue).tag(section)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if viewModel.selectedSection == .runExport {
                    runExportSections
                } else {
                    exportInspectionSections
                }
            }
            .navigationTitle("Health Export Dev")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(DevelopmentMenuSection.allCases) { section in
                            Button(section.rawValue) {
                                viewModel.selectedSection = section
                            }
                        }

                        Divider()
                        Button("Refresh Exports") {
                            viewModel.refreshExportHistory()
                        }
                    } label: {
                        Label("Menu", systemImage: "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .task {
                viewModel.refreshExportHistory()
            }
            .sheet(item: $preview) { preview in
                ExportFilePreviewView(preview: preview)
            }
            .sheet(item: $sourceMetric) { metric in
                MetricSourceSelectorSheet(
                    metric: metric,
                    viewModel: viewModel,
                    expandedBaseSources: Binding(
                        get: { expandedBaseSourcesByMetricID[metric.id] ?? [] },
                        set: { expandedBaseSourcesByMetricID[metric.id] = $0 }
                    )
                )
            }
        }
    }

    @ViewBuilder
    private var runExportSections: some View {
        Section("Date Range") {
            DatePicker("From", selection: $viewModel.startDate, displayedComponents: .date)
            DatePicker("To", selection: $viewModel.endDate, displayedComponents: .date)
        }

        Section("Quantity Metrics") {
            ForEach(viewModel.quantityMetrics) { metric in
                MetricSelectionRow(
                    title: metric.displayName,
                    subtitle: viewModel.sourceSummary(for: metric.id),
                    isSelected: viewModel.isSelected(metric),
                    onToggle: {
                        viewModel.toggleSelection(metric)
                    },
                    onSelectSources: {
                        sourceMetric = metric
                        Task { await viewModel.loadSources(for: metric.id) }
                    }
                )
            }
        }

        Section("Category Metrics") {
            ForEach(viewModel.categoryMetrics) { metric in
                MetricSelectionRow(
                    title: metric.displayName,
                    subtitle: viewModel.sourceSummary(for: metric.id),
                    isSelected: viewModel.isSelected(metric),
                    onToggle: {
                        viewModel.toggleSelection(metric)
                    },
                    onSelectSources: {
                        sourceMetric = metric
                        Task { await viewModel.loadSources(for: metric.id) }
                    }
                )
            }
        }

        Section("Run Export") {
            Button("Request Health Access") {
                Task { await viewModel.requestAuthorization() }
            }
            .disabled(viewModel.isAuthorizing || viewModel.isExporting)

            Button("Export Selected Metrics") {
                Task { await viewModel.exportSelectedMetrics() }
            }
            .disabled(viewModel.isExporting || viewModel.selectedMetricIDs.isEmpty)

            if viewModel.isExporting {
                ProgressView(value: viewModel.progress)
            }

            if !viewModel.statusMessage.isEmpty {
                Text(viewModel.statusMessage)
                    .font(.footnote)
            }
        }
    }

    @ViewBuilder
    private var exportInspectionSections: some View {
        Section("Jobs") {
            if viewModel.exportJobs.isEmpty {
                Text("No jobs yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.exportJobs) { job in
                    ExportJobRow(job: job)
                }
            }
        }

        Section("Export History") {
            if viewModel.exportHistory.isEmpty {
                Text("No export files found in Documents.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.exportHistory) { item in
                    ExportHistoryRow(
                        item: item,
                        onOpenFile: { url in
                            openPreview(url: url)
                        }
                    )
                }
            }
        }

        Section("Status") {
            if viewModel.statusMessage.isEmpty {
                Text("Ready")
                    .foregroundStyle(.secondary)
            } else {
                Text(viewModel.statusMessage)
                    .font(.footnote)
            }
        }
    }

    private func openPreview(url: URL) {
        do {
            preview = try viewModel.makePreview(for: url)
        } catch {
            viewModel.statusMessage = "Preview failed: \(error.localizedDescription)"
        }
    }
}

private struct MetricSourceSelectorSheet: View {
    let metric: HealthMetricDefinition
    @ObservedObject var viewModel: ExportViewModel
    @Binding var expandedBaseSources: Set<MetricSourceID>

    var body: some View {
        NavigationStack {
            List {
                Section("Selection") {
                    Toggle(
                        "Use all sources",
                        isOn: Binding(
                            get: { viewModel.isUsingAllSources(metricID: metric.id) },
                            set: { useAll in
                                viewModel.setUseAllSources(metricID: metric.id, useAll: useAll)
                            }
                        )
                    )

                    Button("Refresh Sources") {
                        Task { await viewModel.loadSources(for: metric.id, forceRefresh: true) }
                    }

                    if viewModel.isSourceLoading(metric.id) {
                        ProgressView()
                    }
                }

                Section("Available Sources") {
                    let baseSources = viewModel.baseSources(for: metric.id)
                    if baseSources.isEmpty {
                        Text("No sources loaded yet.")
                            .foregroundStyle(.secondary)
                    }

                    ForEach(baseSources) { sourceCandidate in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Button {
                                    viewModel.toggleSource(metricID: metric.id, sourceID: sourceCandidate.id)
                                } label: {
                                    HStack {
                                        Image(systemName: viewModel.isSourceSelected(metricID: metric.id, sourceID: sourceCandidate.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(viewModel.isSourceSelected(metricID: metric.id, sourceID: sourceCandidate.id) ? Color.accentColor : Color.secondary)
                                        Text(sourceCandidate.displayName)
                                            .foregroundStyle(.primary)
                                    }
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                Button(expandedBaseSources.contains(sourceCandidate.baseSource) ? "Hide Variants" : "Show Variants") {
                                    Task {
                                        if expandedBaseSources.contains(sourceCandidate.baseSource) {
                                            expandedBaseSources.remove(sourceCandidate.baseSource)
                                        } else {
                                            await viewModel.loadVariants(for: metric.id, baseSource: sourceCandidate.baseSource)
                                            expandedBaseSources.insert(sourceCandidate.baseSource)
                                        }
                                    }
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)
                            }

                            if expandedBaseSources.contains(sourceCandidate.baseSource) {
                                let variants = viewModel.variants(for: metric.id, baseSource: sourceCandidate.baseSource)
                                if variants.isEmpty {
                                    Text("No variants found")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 26)
                                } else {
                                    ForEach(variants) { variantCandidate in
                                        Button {
                                            viewModel.toggleSource(metricID: metric.id, sourceID: variantCandidate.id)
                                        } label: {
                                            HStack {
                                                Image(systemName: viewModel.isSourceSelected(metricID: metric.id, sourceID: variantCandidate.id) ? "checkmark.circle.fill" : "circle")
                                                    .foregroundStyle(viewModel.isSourceSelected(metricID: metric.id, sourceID: variantCandidate.id) ? Color.accentColor : Color.secondary)
                                                Text(variantCandidate.displayName)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.leading, 26)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("\(metric.displayName) Sources")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await viewModel.loadSources(for: metric.id)
            }
        }
    }
}

private struct MetricSelectionRow: View {
    let title: String
    let subtitle: String
    let isSelected: Bool
    let onToggle: () -> Void
    let onSelectSources: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onToggle) {
                HStack {
                    Text(title)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.tint)
                    } else {
                        Image(systemName: "circle")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)

            HStack {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Select Sources") {
                    onSelectSources()
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct ExportJobRow: View {
    let job: ExportJob

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(stateLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stateColor)
                Spacer()
                Text(job.startedAt, format: .dateTime.year().month().day().hour().minute().second())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: job.progress)

            Text("Metrics: \(job.metricNames.joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let finishedAt = job.finishedAt {
                Text("Finished: \(finishedAt, format: .dateTime.hour().minute().second())")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(job.message)
                .font(.caption)
        }
        .padding(.vertical, 4)
    }

    private var stateLabel: String {
        switch job.state {
        case .running:
            return "Running"
        case .succeeded:
            return "Succeeded"
        case .failed:
            return "Failed"
        }
    }

    private var stateColor: Color {
        switch job.state {
        case .running:
            return .blue
        case .succeeded:
            return .green
        case .failed:
            return .red
        }
    }
}

private struct ExportHistoryRow: View {
    let item: ExportHistoryItem
    let onOpenFile: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let createdAt = item.createdAt {
                    Text(createdAt, format: .dateTime.year().month().day().hour().minute().second())
                        .font(.subheadline.weight(.semibold))
                } else {
                    Text(item.timestamp)
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                Text(item.timestamp)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let report = item.report {
                Text("CSV \(report.csvRecordCount) rows, FHIR \(report.fhirResourceCount) resources")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if let csvURL = item.csvURL {
                    Button("CSV") {
                        onOpenFile(csvURL)
                    }
                }
                if let fhirURL = item.fhirURL {
                    Button("FHIR") {
                        onOpenFile(fhirURL)
                    }
                }
                if let reportURL = item.reportURL {
                    Button("Report") {
                        onOpenFile(reportURL)
                    }
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

private struct ExportFilePreviewView: View {
    let preview: ExportFilePreview

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(preview.path)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    if preview.isTruncated {
                        Text("Preview truncated to first 120000 characters.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    Text(preview.content)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
            }
            .navigationTitle(preview.title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
