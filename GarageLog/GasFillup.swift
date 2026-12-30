import Foundation
import SwiftData

@Model
final class GasFillup {
    var date: Date = Date()
    var mileage: Int = 0
    var gallons: Double = 0
    var totalCost: Double = 0
    // True when the user didn't log the fillup immediately before this one;
    // consecutive-pair MPG is skipped for this entry.
    var skippedPrevious: Bool = false
    var vehicle: Vehicle?

    init(date: Date = Date(), mileage: Int = 0, gallons: Double = 0, totalCost: Double = 0, skippedPrevious: Bool = false) {
        self.date = date
        self.mileage = mileage
        self.gallons = gallons
        self.totalCost = totalCost
        self.skippedPrevious = skippedPrevious
    }

    var pricePerGallon: Double {
        gallons > 0 ? totalCost / gallons : 0
    }
}

// MARK: - Fuel stats

/// The series the fuel graph can show. Raw values of the first two match the
/// old "economy"/"spending" setting so the saved choice carries over.
enum FuelMetric: String, CaseIterable, Identifiable {
    case mpg = "economy"
    case totalSpent = "spending"
    case costPerMile
    case pricePerGallon
    case totalGallons

    var id: String { rawValue }

    /// Totals are drawn as a running sum; the others get one point per fill-up.
    var isCumulative: Bool { self == .totalSpent || self == .totalGallons }
}

/// One fill-up's contribution to a metric, kept as numerator and denominator so
/// several can be combined as total ÷ total. That way a few extra clicks of the
/// pump on one tank are offset by the next tank instead of skewing the average.
struct FuelEntry: Identifiable {
    let fillup: GasFillup
    let amount: Double
    let per: Double

    var id: PersistentIdentifier { fillup.persistentModelID }
    var date: Date { fillup.date }
    var value: Double { amount / per }
}

extension Collection where Element == FuelEntry {
    var total: Double { reduce(0) { $0 + $1.amount } }

    /// Total ÷ total, or nil when there's nothing to average.
    var ratio: Double? {
        let per = reduce(0) { $0 + $1.per }
        return per > 0 ? total / per : nil
    }
}

extension Vehicle {
    /// Entries for a metric, oldest first. MPG and cost per mile need the distance since
    /// the previous fill-up, so they leave out entries marked "skipped previous".
    func fuelEntries(_ metric: FuelMetric) -> [FuelEntry] {
        switch metric {
        case .totalSpent:
            return fillupsByDate.map { FuelEntry(fillup: $0, amount: $0.totalCost, per: 1) }
        case .totalGallons:
            return fillupsByDate.map { FuelEntry(fillup: $0, amount: $0.gallons, per: 1) }
        case .pricePerGallon:
            return fillupsByDate
                .filter { $0.gallons > 0 && $0.totalCost > 0 }
                .map { FuelEntry(fillup: $0, amount: $0.totalCost, per: $0.gallons) }
        case .mpg:
            return tanks
                .filter { $0.fillup.gallons > 0 }
                .map { FuelEntry(fillup: $0.fillup, amount: $0.miles, per: $0.fillup.gallons) }
        case .costPerMile:
            return tanks
                .filter { $0.fillup.totalCost > 0 }
                .map { FuelEntry(fillup: $0.fillup, amount: $0.fillup.totalCost, per: $0.miles) }
        }
    }

    private var fillupsByDate: [GasFillup] {
        gasFillups.sorted { $0.date < $1.date }
    }

    private var tanks: [(fillup: GasFillup, miles: Double)] {
        let sorted = gasFillups.sorted { $0.mileage < $1.mileage }
        return zip(sorted, sorted.dropFirst()).compactMap { prev, curr in
            let miles = curr.mileage - prev.mileage
            guard !curr.skippedPrevious, miles > 0 else { return nil }
            return (curr, Double(miles))
        }
    }

    /// True (rising), false (falling), or nil (no change or not enough data), comparing
    /// the most recent `window` fill-ups against the `window` before those.
    func fuelTrend(_ metric: FuelMetric, window: Int) -> Bool? {
        let entries = fuelEntries(metric)
        guard entries.count >= window * 2,
              let recent = entries.suffix(window).ratio,
              let previous = entries.dropLast(window).suffix(window).ratio,
              recent != previous else { return nil }
        return recent > previous
    }
}
