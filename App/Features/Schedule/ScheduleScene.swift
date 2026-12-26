//
//  ScheduleScene.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Container of the timetable: semester picker on top, the weekly
//  template below, plus the PDF / print hooks of the tab's action menu.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct ScheduleScene: View {
    @Bindable var viewModel: ScheduleWeekViewModel

    /// Triggered when the user taps a slot block. The receiver
    /// (typically `EventsRootView`) resolves the course ID to a concrete event or course detail
    /// push so the schedule's tap behaviour stays consistent with
    /// the list view. `nil` for personal schedule entries (no
    /// course reference) – those slots stay tap-no-op.
    var onSelectCourse: ((_ courseId: String) -> Void)?

    /// Save or print picked in the tab's action menu; runs once the
    /// timetable is loaded and is cleared then.
    @Binding var pendingOutput: ScheduleOutput?

    /// When `pdfShareItem != nil`, a share sheet with the generated
    /// PDF is presented.
    @State private var pdfShareItem: SchedulePDFShareItem?
    @State private var exportFailed = false

    /// The block whose course colour is being picked.
    @State private var colorBlock: ScheduleWeekRenderModel.Block?

    var body: some View {
        VStack(spacing: 0) {
            if !self.viewModel.semesters.isEmpty {
                self.semesterPicker
                Divider()
            }
            ScheduleWeekView(
                model: self.viewModel.weekRenderModel,
                onSelectBlock: { block in self.handleBlockTap(block) },
                onChangeColor: { block in self.colorBlock = block },
                onRetry: { [viewModel] in await viewModel.refresh() }
            )
        }
        .task(id: self.pendingOutput) {
            guard let output = self.pendingOutput else { return }
            let isReady = await self.viewModel.prepareForOutput()
            // Cancelled: a newer pick or a switch back to the list took over.
            guard Task.isCancelled == false else { return }
            self.pendingOutput = nil
            // Without slots the view says why; its placeholder is no timetable.
            guard isReady else { return }
            switch output {
            case .savePDF: self.savePDF()
            case .print: self.printPDF()
            }
        }
        .exportShareSheet(item: self.$pdfShareItem, url: \.url) { item in
            FileShareSheet(url: item.url, subject: item.subject)
        }
        .exportFailureAlert(isPresented: self.$exportFailed)
        .sheet(item: self.$colorBlock) { block in
            if let courseId = block.courseId {
                CourseColorSheet(courseTitle: block.title, selected: block.colorGroup) { group in
                    try await self.viewModel.changeColor(of: courseId, to: group)
                }
            }
        }
    }

    // MARK: - Semester picker

    private var semesterPicker: some View {
        SemesterPickerMenu(
            semesters: self.viewModel.semesters,
            selectedSemesterId: self.viewModel.selectedSemesterId,
            a11yLabel: "feat.schedule.semester.picker.a11y_label",
            a11yHint: "feat.schedule.semester.picker.a11y_hint",
            onSelect: { [viewModel] id in await viewModel.selectSemester(id) }
        )
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
    }

    /// Slot tap behaviour: forward the course reference to the caller
    /// so it can push the same event/course detail as the list view. Personal slots
    /// carry no course ID – for them the tap is currently a no-op
    /// (a personal-slot detail sheet is a separate task).
    private func handleBlockTap(_ block: ScheduleWeekRenderModel.Block) {
        guard let courseId = block.courseId else { return }
        self.onSelectCourse?(courseId)
    }

    // MARK: - PDF / print

    /// "Stundenplan – <semester>" for the PDF metadata, header and print job.
    private var pdfTitle: String {
        let prefix = String(
            localized: "feat.schedule.pdf.title_prefix",
            defaultValue: "Stundenplan"
        )
        guard let semester = self.viewModel.selectedSemester else { return prefix }
        return "\(prefix) – \(semester.title)"
    }

    private func savePDF() {
        let pdfData = SchedulePDFRenderer.renderWeekPDF(
            model: self.viewModel.weekRenderModel,
            title: self.pdfTitle
        )
        guard pdfData.isEmpty == false else {
            self.exportFailed = true
            return
        }
        let filename = SchedulePDFRenderer.suggestedFilename(
            semesterName: self.viewModel.selectedSemester?.title
        )
        do {
            let tmpURL = try TemporaryExport.write(pdfData, filename: filename)
            self.pdfShareItem = SchedulePDFShareItem(url: tmpURL, subject: self.pdfTitle)
        } catch {
            self.exportFailed = true
        }
    }

    private func printPDF() {
        let pdfData = SchedulePDFRenderer.renderWeekPDF(
            model: self.viewModel.weekRenderModel,
            title: self.pdfTitle
        )
        guard pdfData.isEmpty == false else {
            self.exportFailed = true
            return
        }
        SchedulePrintService.presentPrint(
            pdfData: pdfData,
            jobName: self.pdfTitle
        )
    }
}

// MARK: - Share-sheet item

/// `Identifiable` wrapper so `.sheet(item:)` can react to a URL
/// (URL is not directly Identifiable). A fresh `UUID` per export
/// also triggers the sheet on repeated actions with the same path.
/// Additionally carries the subject string (mail subject /
/// AirDrop title) for the ``FileShareSheet`` wiring.
struct SchedulePDFShareItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let subject: String?
}
