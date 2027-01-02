import AxiotypicStatistics
import SwiftUI

struct PlanResults: View {
    let page: StudyPlan
    let width: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        let count = typeSize.isAccessibilitySize || width < 310 ? 1 : width < 660 ? 2 : 4
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(page.success == nil ? "Power and detectable gain" : "Power and assurance")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("results")
                Text("\(page.assumptions.design.name) · \(page.sizeLabel)")
                    .foregroundStyle(.secondary)
            }
            if let regression = page.assumptions.regression {
                Text(regression.explanation)
            }
            ForEach(page.notices, id: \.self) { notice in
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.primary, .orange)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.10), in: .rect(cornerRadius: 12))
            }
            LazyVGrid(
                columns: columns,
                alignment: .leading, spacing: 12
            ) {
                ForEach(Array(page.metrics.enumerated()), id: \.offset) { index, metric in
                    let teal = scheme == .dark ? Color.teal : Color(red: 0, green: 0.42, blue: 0.44)
                    let color: Color = index == 0 ? .indigo : (index == 1 && page.success != nil ? teal : .primary)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(metric.label).font(.subheadline.weight(.medium))
                        Text(metric.value)
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(color)
                        Text(metric.detail).font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(14)
                    .background(.background, in: .rect(cornerRadius: 16))
                    .overlay { RoundedRectangle(cornerRadius: 16).stroke(color.opacity(0.16)) }
                    .accessibilityElement(children: .combine)
                }
            }
            .accessibilityLabel("Study results")
            StudyCharts(page: page)
            table(
                "Chances by size", headers: page.tableHeaders, rows: page.rows.map(page.cells),
                selected: page.rows.firstIndex { $0.size == page.request.size })
            table("Test details", headers: ["Measure", "Value"], rows: page.details)
            Text(
                "The wrong-sign rate is the share of significant estimates in the wrong direction. Exaggeration compares the average absolute size of all significant estimates with the true gain."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 1100)
        .frame(maxWidth: .infinity)
    }

    private func table(_ title: String, headers: [String], rows: [[String]], selected: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if typeSize.isAccessibilitySize {
                ForEach(rows.indices, id: \.self) { index in
                    VStack(alignment: .leading) {
                        ForEach(headers.indices, id: \.self) { column in
                            Text("\(headers[column]) \(rows[index][column])")
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Divider()
                }
            } else {
                Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        ForEach(headers.indices, id: \.self) { index in
                            Text(headers[index])
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .trailing)
                        }
                    }
                    Divider()
                    ForEach(rows.indices, id: \.self) { index in
                        let row = rows[index]
                        GridRow {
                            ForEach(row.indices, id: \.self) { column in
                                Text(row[column])
                                    .frame(maxWidth: .infinity, alignment: column == 0 ? .leading : .trailing)
                            }
                        }
                        .fontWeight(index == selected ? .bold : .regular)
                        .foregroundStyle(index == selected ? Color.indigo : .primary)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(zip(headers, row).map { "\($0) \($1)" }.joined(separator: ", "))
                    }
                }
                .monospacedDigit()
            }
        }
        .panel()
    }
}

extension View {
    func panel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(.quaternary) }
    }
}
