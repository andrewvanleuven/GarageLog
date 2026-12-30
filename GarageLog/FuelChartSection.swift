import SwiftUI
import Charts

enum FuelWindow: String, CaseIterable, Identifiable {
    case threeMonths = "3months"
    case sixMonths = "6months"
    case twelveMonths = "12months"
    case lifetime

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .threeMonths:  return "3M"
        case .sixMonths:    return "6M"
        case .twelveMonths: return "1Y"
        case .lifetime:     return "All"
        }
    }

    var label: String {
        switch self {
        case .threeMonths:  return "3-Month"
        case .sixMonths:    return "6-Month"
        case .twelveMonths: return "12-Month"
        case .lifetime:     return "Lifetime"
        }
    }

    var next: FuelWindow {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// Start of the window; `earliest` is the oldest entry, used by "lifetime".
    func start(earliest: Date?) -> Date {
        let now = Date()
        let calendar = Calendar.current
        switch self {
        case .threeMonths:  return calendar.date(byAdding: .month, value: -3, to: now) ?? now
        case .sixMonths:    return calendar.date(byAdding: .month, value: -6, to: now) ?? now
        case .twelveMonths: return calendar.date(byAdding: .month, value: -12, to: now) ?? now
        case .lifetime:     return calendar.date(byAdding: .day, value: -30, to: earliest ?? now) ?? now
        }
    }
}

/// The "Fuel" section on the vehicle page: pick what to graph on top, the time period below.
struct FuelChartSection: View {
    let vehicle: Vehicle

    @AppStorage("accentColorName") private var accentColorName: String = "blue"
    @AppStorage("mpgGraphStyle") private var mpgGraphStyle: String = "line"
    @AppStorage("mpgAverageWindow") private var window: FuelWindow = .sixMonths
    @AppStorage("mpgTrendWindow") private var trendWindow: Int = 2
    @AppStorage("fuelViewMode") private var metric: FuelMetric = .mpg

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    private var accentColor: Color { Color.fromName(accentColorName) }
    private var distanceUnit: String { vehicle.mileageUnit == .hours ? "hr" : "mi" }

    var body: some View {
        let entries = vehicle.fuelEntries(metric)
        let start = window.start(earliest: entries.map(\.date).min())
        let visible = entries.filter { $0.date >= start }

        Section("Fuel") {
            Picker("Graph", selection: $metric) {
                ForEach(FuelMetric.allCases) { Text(tabLabel($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if entries.isEmpty {
                Text(emptyMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Group {
                    if visible.isEmpty {
                        Text("No fill-ups in this period.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 180)
                    } else {
                        chart(visible, start: start)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { window = window.next }

                Picker("Time Period", selection: $window) {
                    ForEach(FuelWindow.allCases) { Text($0.shortLabel).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if let summary = metric.isCumulative ? visible.total : visible.ratio, !visible.isEmpty {
                    summaryRow(summary)
                }
            }
        }
    }

    // MARK: - Chart

    private func chart(_ entries: [FuelEntry], start: Date) -> some View {
        let end = max(Date(), entries.map(\.date).max() ?? Date())
        return Chart {
            if metric.isCumulative {
                // Starts at zero and runs flat to today so the last step is easy to read.
                ForEach(runningTotal(entries, start: start, end: end)) { point in
                    AreaMark(x: .value("Date", point.date), y: .value(title, point.value))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(accentColor.opacity(0.2))
                    LineMark(x: .value("Date", point.date), y: .value(title, point.value))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(accentColor)
                }
            } else if metric == .mpg && mpgGraphStyle == "bar" {
                ForEach(entries) { entry in
                    BarMark(x: .value("Date", entry.date, unit: .day), y: .value(title, entry.value))
                        .foregroundStyle(accentColor)
                }
            } else {
                ForEach(entries) { entry in
                    LineMark(x: .value("Date", entry.date), y: .value(title, entry.value))
                        .foregroundStyle(accentColor)
                    PointMark(x: .value("Date", entry.date), y: .value(title, entry.value))
                        .foregroundStyle(accentColor)
                }
            }
        }
        .chartXScale(domain: start...end)
        // Prices move by cents, so starting their axis at zero would flatten the line.
        .chartYScale(domain: .automatic(includesZero: metric != .pricePerGallon && metric != .costPerMile))
        .chartXAxis {
            AxisMarks(values: .automatic) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .chartYAxis {
            AxisMarks { mark in
                AxisGridLine()
                AxisValueLabel {
                    if let value = mark.as(Double.self) { Text(axisLabel(value)) }
                }
            }
        }
        .frame(height: 180)
    }

    private func runningTotal(_ entries: [FuelEntry], start: Date, end: Date) -> [Point] {
        var sum = 0.0
        var points = [Point(id: 0, date: start, value: 0)]
        for entry in entries {
            sum += entry.amount
            points.append(Point(id: points.count, date: entry.date, value: sum))
        }
        points.append(Point(id: points.count, date: end, value: sum))
        return points
    }

    // MARK: - Summary

    private func summaryRow(_ value: Double) -> some View {
        let trend = vehicle.fuelTrend(metric, window: trendWindow)
        return HStack(spacing: 8) {
            Text("\(window.label) \(metric.isCumulative ? "Total" : "Average"):")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accentColor)
            HStack(spacing: 8) {
                Text(summaryLabel(value))
                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.black)
                Image(systemName: trend == false ? "arrowtriangle.down.circle.fill" : trend == true ? "arrowtriangle.up.circle.fill" : "minus.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(trend == nil ? 0.35 : 1.0))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(accentColor.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    // MARK: - Labels

    private var title: String { tabLabel(metric) }

    private func tabLabel(_ metric: FuelMetric) -> String {
        switch metric {
        case .mpg:            return "MPG"
        case .totalSpent:     return "Spent"
        case .costPerMile:    return "$/\(distanceUnit)"
        case .pricePerGallon: return "$/gal"
        case .totalGallons:   return "Gallons"
        }
    }

    private func axisLabel(_ value: Double) -> String {
        switch metric {
        case .mpg, .totalGallons: return value.formatted(.number.precision(.fractionLength(0...1)))
        case .totalSpent:         return value.formatted(.currency(code: "USD").precision(.fractionLength(0)))
        case .pricePerGallon:     return value.formatted(.currency(code: "USD"))
        case .costPerMile:        return value.formatted(.currency(code: "USD").precision(.fractionLength(3)))
        }
    }

    private func summaryLabel(_ value: Double) -> String {
        switch metric {
        case .mpg:            return String(format: "%.1f mpg", value)
        case .totalSpent:     return value.formatted(.currency(code: "USD"))
        case .costPerMile:    return axisLabel(value) + "/\(distanceUnit)"
        case .pricePerGallon: return axisLabel(value) + "/gal"
        case .totalGallons:   return value.formatted(.number.precision(.fractionLength(1))) + " gal"
        }
    }

    private var emptyMessage: String {
        switch metric {
        case .mpg, .costPerMile: return "Add consecutive gas fill-ups to see this graph."
        default:                 return "Add gas fill-ups to see this graph."
        }
    }
}
