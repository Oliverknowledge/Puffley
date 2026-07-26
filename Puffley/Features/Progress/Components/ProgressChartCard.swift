import SwiftUI
import Charts

/// The Progress screen's trend chart — `docs/ui-spec.md` §8.6, chart card row
/// of `docs/phase-5-api-contract.md` "Agent A".
///
/// Renders `state.report.days` only; performs no analytics of its own.
///
/// **Gap technique (load-bearing rule 1):** a day with `hasAnyEntries == false`
/// must never be interpolated across or drawn as a zero point. This view
/// splits `days` into contiguous runs of logged days (`actualSegments`) and
/// gives each run its own `series:` value on `LineMark`. Swift Charts only
/// draws a connecting line between marks that share a series, so consecutive
/// segments are never joined — the visual gap falls out of the data shape,
/// not a masking trick. Missing days simply contribute no mark at all.
///
/// **Estimate distinction (rule 4):** filled vs hollow circle, via a custom
/// `.symbol { }` per point — shape, not colour, per `docs/ui-spec.md` §1.
///
/// **Under-target dots:** a second, independent point series placed just
/// below the plotted y-domain, `outcomeGood`, only for logged
/// (`hasAnyEntries`) under-target days.
struct ProgressChartCard: View {
    let days: [ProgressDay]
    let accessibilitySummary: String

    private var loggedDays: [ProgressDay] { days.filter(\.hasAnyEntries) }
    private var underTargetDays: [ProgressDay] { loggedDays.filter(\.isUnderTarget) }

    /// Contiguous runs of logged days. A gap (unlogged day) ends the current
    /// run; the next logged day starts a new one. Each run becomes a
    /// separately-seriesed `LineMark` run so Charts never bridges the gap.
    private var actualSegments: [[ProgressDay]] {
        var segments: [[ProgressDay]] = []
        var current: [ProgressDay] = []
        for day in days {
            if day.hasAnyEntries {
                current.append(day)
            } else if !current.isEmpty {
                segments.append(current)
                current = []
            }
        }
        if !current.isEmpty { segments.append(current) }
        return segments
    }

    private var maxPlotValue: Int {
        max(days.map(\.actual).max() ?? 0, days.map(\.target).max() ?? 0, 1)
    }

    /// A small negative y-value, below the zero line, used to park the
    /// under-target dots "beneath the axis" per the spec — never mixed into
    /// the actual/target series.
    private var underTargetY: Double { -Double(maxPlotValue) * 0.06 }

    var body: some View {
        ChartCardChrome {
            VStack(alignment: .leading, spacing: Space.s4) {
                // Editorial card title (`docs/ui-spec-v2.md` §3, §4). Sits
                // OUTSIDE the Dynamic Type clamp below so it keeps scaling for
                // low-vision users — only the dense chart chrome is capped.
                Text("Your trend")
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)

                chartBody
            }
        }
    }

    private var chartBody: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            chart
                .frame(height: 220)

            legend
        }
        // Documented, component-specific Dynamic Type cap: the chart's
        // fixed-height plot and its dense axis / legend labels overlap into
        // an unreadable jumble past ~`.xLarge` (`Typo.footnote` axes and
        // legend). The full trend is already exposed to VoiceOver via
        // `accessibilitySummary` on the chart, and the numeric Weekly-change
        // and Baseline cards below scale without limit — so low-vision users
        // still get the data at any size while the visualisation itself
        // stays legible. This is the "specific component becomes unusable"
        // exception to unbounded scaling (`docs/ui-spec.md` §2).
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var chart: some View {
        Chart {
            ForEach(Array(actualSegments.enumerated()), id: \.offset) { index, segment in
                ForEach(segment) { day in
                    LineMark(
                        x: .value("Date", day.date),
                        y: .value("Actual", day.actual),
                        series: .value("Segment", index)
                    )
                    .foregroundStyle(Palette.primaryBright)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }
            }

            ForEach(days) { day in
                LineMark(
                    x: .value("Date", day.date),
                    y: .value("Target", day.target)
                )
                .foregroundStyle(Palette.inkTertiary)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            }

            ForEach(loggedDays) { day in
                PointMark(
                    x: .value("Date", day.date),
                    y: .value("Actual", day.actual)
                )
                .symbol {
                    if day.containsEstimates {
                        Circle()
                            .strokeBorder(Palette.primaryBright, lineWidth: 1.5)
                            .frame(width: 8, height: 8)
                    } else {
                        Circle()
                            .fill(Palette.primaryBright)
                            .frame(width: 8, height: 8)
                    }
                }
            }

            ForEach(underTargetDays) { day in
                PointMark(
                    x: .value("Date", day.date),
                    y: .value("Under target", underTargetY)
                )
                .foregroundStyle(Palette.outcomeGood)
                .symbolSize(18)
            }
        }
        .chartYScale(domain: (underTargetY * 1.6)...(Double(maxPlotValue) * 1.15))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: max(1, days.count / 4))) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .chartYAxis {
            AxisMarks { _ in
                AxisGridLine()
                AxisValueLabel()
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .chartLegend(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var legend: some View {
        HStack(spacing: Space.s4) {
            legendItem {
                Rectangle()
                    .fill(Palette.primaryBright)
                    .frame(width: 16, height: 2)
            } label: {
                "Actual"
            }
            legendItem {
                DashedSwatch()
                    .stroke(Palette.inkTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: 16, height: 2)
            } label: {
                "Target"
            }
            legendItem {
                Circle()
                    .strokeBorder(Palette.primaryBright, lineWidth: 1.5)
                    .frame(width: 8, height: 8)
            } label: {
                "Hollow = estimated"
            }
        }
        .font(Typo.footnote)
        .foregroundStyle(Palette.inkTertiary)
    }

    private func legendItem(@ViewBuilder swatch: () -> some View, label: () -> String) -> some View {
        HStack(spacing: Space.s1) {
            swatch()
            Text(label())
        }
    }
}

/// A single horizontal line, used only as a shape to stroke with a dash
/// pattern for the target-line legend swatch.
private struct DashedSwatch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// Chart-card chrome: `surface`, `Radius.card`, `space5` padding, hairline
/// border + the v2 restrained shadow — matching `BaseCard`/`CardChrome` so the
/// chart reads as the same premium surface as the cards beneath it.
///
/// v2 redesign (`docs/ui-spec-v2.md` §4) moves the chart card onto the shared
/// 24pt card radius and the softer `black 0.04, radius 12, y 4` shadow (was
/// v1's `Radius.lg` 20pt / `0.05, 8, 2`). `CardChrome` is fixed at that radius
/// too, but the chart card keeps its own copy so the DesignSystem stays
/// frozen — this is a local visual update, not a change to shared code.
private struct ChartCardChrome<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(Space.s5)
            .background(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(Palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.04), radius: 12, x: 0, y: 4)
    }
}

#Preview("ProgressChartCard — normal") {
    ProgressChartCard(days: ProgressState.preview(.normal).report.days,
                      accessibilitySummary: ProgressState.preview(.normal).report.accessibilitySummary)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("ProgressChartCard — sparse (gaps)") {
    ProgressChartCard(days: ProgressState.preview(.sparse).report.days,
                      accessibilitySummary: ProgressState.preview(.sparse).report.accessibilitySummary)
        .padding(Space.s5)
        .background(Palette.canvas)
}
