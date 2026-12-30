import SwiftUI

/// What to tell the user right after they log a fill-up.
struct FillupSummary: Equatable {
    let id = UUID()
    let title: String
    let detail: String?

    init(fillup: GasFillup, vehicle: Vehicle) {
        let entries = vehicle.fuelEntries(.mpg)
        if let index = entries.firstIndex(where: { $0.fillup === fillup }) {
            title = String(format: "%.1f mpg this tank", entries[index].value)
            // A single tank is noisy, so show a steadier number beside it.
            let recent = entries[...index].suffix(3)
            if recent.count > 1, let average = recent.ratio {
                detail = String(format: "%.1f over your last %d tanks", average, recent.count)
            } else {
                detail = nil
            }
        } else if fillup.skippedPrevious || vehicle.gasFillups.allSatisfy({ $0 === fillup }) {
            title = "Fill-up saved"
            detail = "MPG will show after your next one"
        } else {
            title = "Fill-up saved"
            detail = "No MPG: mileage isn't above your last fill-up"
        }
    }
}

private struct FillupSummaryBanner: ViewModifier {
    @Binding var summary: FillupSummary?
    @AppStorage("accentColorName") private var accentColorName: String = "blue"

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let summary {
                    HStack(spacing: 12) {
                        Image(systemName: "fuelpump.fill")
                            .font(.title2)
                            .foregroundStyle(Color.fromName(accentColorName))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(summary.title).font(.headline)
                            if let detail = summary.detail {
                                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .shadow(radius: 8, y: 2)
                    .padding()
                    .accessibilityElement(children: .combine)
                    .onTapGesture { self.summary = nil }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.4), value: summary)
            .task(id: summary?.id) {
                guard let summary else { return }
                AccessibilityNotification.Announcement([summary.title, summary.detail].compactMap { $0 }.joined(separator: ", ")).post()
                // Includes the moment it takes the form to slide away.
                try? await Task.sleep(for: .seconds(4.5))
                if !Task.isCancelled { self.summary = nil }
            }
    }
}

extension View {
    func fillupSummaryBanner(_ summary: Binding<FillupSummary?>) -> some View {
        modifier(FillupSummaryBanner(summary: summary))
    }
}
