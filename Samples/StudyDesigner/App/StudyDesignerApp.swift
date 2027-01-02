import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
    import UniformTypeIdentifiers
#endif

@main
struct StudyDesignerApp: App {
    var body: some Scene {
        WindowGroup("Study Designer") {
            StudyView()
                #if os(macOS)
                    .frame(minWidth: 420, minHeight: 480)
                #endif
        }
        #if os(macOS)
            .defaultSize(width: 1180, height: 850)
        #endif
    }
}

struct StudyView: View {
    @State private var session = StudySession()
    @State private var choosingGraph = false
    @State private var graphDraft = GraphDraft()
    @State private var showingCode = false
    @State private var copied = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var session = session
        let revision = session.revision
        NavigationStack {
            GeometryReader { space in
                if space.size.width >= 860 && !typeSize.isAccessibilitySize {
                    HStack(spacing: 0) {
                        ScrollView {
                            StudyForm(inputs: $session.inputs, choosingGraph: $choosingGraph)
                                .padding(22)
                        }
                        .accessibilityLabel("Study inputs")
                        .frame(width: 322)
                        Divider()
                        ScrollView {
                            results(width: space.size.width - 371).padding(24)
                        }
                        .accessibilityLabel("Results")
                        .background(.quaternary.opacity(0.45))
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 24) {
                            StudyForm(inputs: $session.inputs, choosingGraph: $choosingGraph)
                            Divider()
                            results(width: space.size.width - 32)
                        }
                        .padding()
                    }
                    .accessibilityLabel("Study inputs and results")
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle("Study Designer")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                Button("Show code", systemImage: "chevron.left.forwardslash.chevron.right") {
                    showingCode = true
                }
                .accessibilityIdentifier("showCode")
                .disabled(session.page == nil)
                Menu(copied ? "Copied" : "Copy report", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    Button("Copy Markdown") { copy(.markdown) }
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                    Button("Copy HTML") { copy(.html) }
                }
                .accessibilityIdentifier("copyReport")
                .disabled(session.page == nil)
            }
        }
        .task(id: revision) { await session.refresh(revision) }
        .onChange(of: revision) {
            showingCode = false
            copied = false
        }
        .task(id: copied) {
            if copied {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { copied = false }
            }
        }
        .sheet(isPresented: $choosingGraph) {
            GraphPlanSheet(inputs: $session.inputs, draft: $graphDraft)
        }
        .sheet(isPresented: $showingCode) {
            if let page = session.page {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Run this Swift code in a target that imports AxiotypicStatistics.")
                                .foregroundStyle(.secondary)
                            Text(verbatim: page.code)
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                    }
                    .navigationTitle("Swift code")
                    .toolbar {
                        Button("Copy code") {
                            if let current = session.page { Clipboard.write(current.code) }
                        }
                        Button("Done") { showingCode = false }
                            .keyboardShortcut(.defaultAction)
                    }
                }
                #if os(macOS)
                    .frame(minWidth: 620, idealWidth: 720, minHeight: 480, idealHeight: 620)
                #endif
            }
        }
    }

    @ViewBuilder private func results(width: CGFloat) -> some View {
        if let page = session.page {
            PlanResults(page: page, width: width)
        } else if let failure = session.failure {
            ContentUnavailableView(
                "Could not calculate the plan", systemImage: "exclamationmark.triangle",
                description: Text(failure))
        } else if session.inputs.request != nil {
            ProgressView("Calculating the plan…").frame(maxWidth: .infinity, minHeight: 180)
        } else if session.inputs.gain.isEmpty {
            VStack(spacing: 14) {
                Label("What gain do you expect?", systemImage: "chart.xyaxis.line")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(
                    "Enter an improvement in points to compare study sizes, power and the chance of detecting a real gain."
                )
                .foregroundStyle(.secondary)
                Button("Try a 5-point gain") { session.inputs.gain = "5" }
                    .buttonStyle(.borderedProminent)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 400)
            .padding()
        } else {
            ContentUnavailableView("Check the highlighted fields", systemImage: "pencil.and.list.clipboard")
        }
    }

    private func copy(_ format: ReportFormat) {
        guard let page = session.page else { return }
        Clipboard.write(page.report(format), html: format == .html)
        copied = true
    }
}

@MainActor
private enum Clipboard {
    static func write(_ text: String, html: Bool = false) {
        #if os(macOS)
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(text, forType: .string)
            if html { board.setString(text, forType: .html) }
        #else
            var item: [String: Any] = [UTType.utf8PlainText.identifier: text]
            if html { item[UTType.html.identifier] = Data(text.utf8) }
            UIPasteboard.general.items = [item]
        #endif
    }
}
