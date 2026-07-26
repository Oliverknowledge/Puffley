import SwiftUI

/// Formats a time-of-day bucket as a plain window label, e.g. "4–6 PM" or
/// "10 PM–12 AM" (recovery-engine contract §1.3 — a window is a bucket, never a
/// point). Pure time formatting, shared by the recovery views; asserts nothing
/// about behaviour.
enum RecoveryWindowFormat {
    static func label(startHour: Int, endHour: Int) -> String {
        let startPeriod = period(startHour)
        let endPeriod = period(endHour)
        if startPeriod == endPeriod {
            return "\(hour12(startHour))–\(hour12(endHour)) \(endPeriod)"
        }
        return "\(hour12(startHour)) \(startPeriod)–\(hour12(endHour)) \(endPeriod)"
    }

    private static func period(_ hour: Int) -> String { (hour % 24) < 12 ? "AM" : "PM" }

    private static func hour12(_ hour: Int) -> Int {
        let value = hour % 12
        return value == 0 ? 12 : value
    }
}

/// The "How was this calculated?" sheet (recovery-engine contract §5, §8). Shows
/// the raw evidence behind the insight — one bar per time-of-day bucket, the
/// totals, and the observation period — so the claim is inspectable and honest.
/// Every number comes from `InsightEvidence`; nothing is interpreted or framed
/// causally here.
public struct EvidenceSheet: View {
    private let evidence: InsightEvidence
    @Environment(\.dismiss) private var dismiss

    public init(evidence: InsightEvidence) {
        self.evidence = evidence
    }

    private var maxCount: Int { max(evidence.bucketCounts.max() ?? 0, 1) }
    private var topBucket: Int? {
        guard let peak = evidence.bucketCounts.max(), peak > 0 else { return nil }
        return evidence.bucketCounts.firstIndex(of: peak)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    intro
                    chart
                    totals
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .padding(.bottom, Space.s8)
            }
            .background(Palette.canvas)
            .navigationTitle("How this was calculated")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Palette.primary)
                }
            }
        }
    }

    private var intro: some View {
        Text("Each bar counts the moments you logged in that part of the day. The window is simply where they cluster most.")
            .font(Typo.callout)
            .foregroundStyle(Palette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var chart: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                ForEach(bucketIndices, id: \.self) { index in
                    bucketRow(index)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var bucketIndices: [Int] {
        Array(evidence.bucketCounts.indices)
    }

    private func bucketRow(_ index: Int) -> some View {
        let count = evidence.bucketCounts[index]
        let startHour = index * evidence.bucketHours
        let isTop = index == topBucket && count > 0
        let fraction = CGFloat(count) / CGFloat(maxCount)
        return HStack(spacing: Space.s3) {
            Text(RecoveryWindowFormat.label(startHour: startHour, endHour: startHour + evidence.bucketHours))
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
                .frame(width: 84, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Palette.surfaceSunken)
                    Capsule()
                        .fill(isTop ? Palette.primary : Palette.primaryTint)
                        .frame(width: max(fraction * geo.size.width, count > 0 ? 6 : 0))
                }
            }
            .frame(height: 12)

            Text("\(count)")
                .font(Typo.caption)
                .monospacedDigit()
                .foregroundStyle(isTop ? Palette.inkPrimary : Palette.inkSecondary)
                .frame(width: 28, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(RecoveryWindowFormat.label(startHour: startHour, endHour: startHour + evidence.bucketHours)): \(count)")
    }

    private var totals: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                totalRow("Records", "\(evidence.totalEvents)")
                Divider().overlay(Palette.hairline)
                totalRow("Days observed", "\(evidence.observationSpanDays)")
                Divider().overlay(Palette.hairline)
                totalRow("Days logged", "\(evidence.loggedDays)")
            }
        }
    }

    private func totalRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(Typo.callout)
                .foregroundStyle(Palette.inkSecondary)
            Spacer()
            Text(value)
                .font(Typo.headline)
                .monospacedDigit()
                .foregroundStyle(Palette.inkPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Evidence — established") {
    Color.clear.sheet(isPresented: .constant(true)) {
        EvidenceSheet(evidence: InsightEvidence(
            totalEvents: 51, observationSpanDays: 21, loggedDays: 15,
            bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))
    }
}

#Preview("Evidence — sparse") {
    EvidenceSheet(evidence: InsightEvidence(
        totalEvents: 6, observationSpanDays: 5, loggedDays: 3,
        bucketCounts: [0, 0, 0, 1, 0, 1, 0, 2, 1, 1, 0, 0], bucketHours: 2))
}

#Preview("Evidence — XXL Dynamic Type") {
    EvidenceSheet(evidence: InsightEvidence(
        totalEvents: 51, observationSpanDays: 21, loggedDays: 15,
        bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))
    .dynamicTypeSize(.accessibility3)
}
#endif
