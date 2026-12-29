import Foundation

/// "5 km in miles", through Foundation's units.
enum UnitConversion {
    private static let units: [String: Dimension] = {
        let named: [(Dimension, String)] = [
            (UnitLength.kilometers, "km kms kilometer kilometers kilometre kilometres"),
            (UnitLength.meters, "m meter meters metre metres"),
            (UnitLength.centimeters, "cm centimeter centimeters centimetre centimetres"),
            (UnitLength.millimeters, "mm millimeter millimeters millimetre millimetres"),
            (UnitLength.miles, "mi mile miles"), (UnitLength.yards, "yd yds yard yards"),
            (UnitLength.feet, "ft foot feet '"), (UnitLength.inches, "in inch inches \""),
            (UnitLength.nauticalMiles, "nmi"),
            (UnitMass.kilograms, "kg kgs kilo kilos kilogram kilograms"), (UnitMass.grams, "g gram grams"),
            (UnitMass.milligrams, "mg milligram milligrams"), (UnitMass.pounds, "lb lbs pound pounds"),
            (UnitMass.ounces, "oz ounce ounces"), (UnitMass.stones, "st stone stones"), (UnitMass.metricTons, "t tonne tonnes"),
            (UnitTemperature.celsius, "c °c celsius"), (UnitTemperature.fahrenheit, "f °f fahrenheit"), (UnitTemperature.kelvin, "k kelvin"),
            (UnitVolume.liters, "l liter liters litre litres"), (UnitVolume.milliliters, "ml milliliter milliliters millilitre millilitres"),
            (UnitVolume.gallons, "gal gallon gallons"), (UnitVolume.pints, "pt pint pints"), (UnitVolume.quarts, "qt quart quarts"),
            (UnitVolume.cups, "cup cups"), (UnitVolume.tablespoons, "tbsp tablespoon tablespoons"),
            (UnitVolume.teaspoons, "tsp teaspoon teaspoons"), (UnitVolume.fluidOunces, "floz"),
            (UnitSpeed.kilometersPerHour, "kmh km/h kph"), (UnitSpeed.milesPerHour, "mph mi/h"),
            (UnitSpeed.metersPerSecond, "m/s"), (UnitSpeed.knots, "kn knot knots"),
            (UnitArea.squareMeters, "m2 m² sqm"), (UnitArea.squareFeet, "ft2 ft² sqft"), (UnitArea.squareKilometers, "km2 km²"),
            (UnitArea.squareMiles, "mi2 mi²"), (UnitArea.acres, "acre acres"), (UnitArea.hectares, "ha hectare hectares"),
            (UnitInformationStorage.bytes, "b byte bytes"), (UnitInformationStorage.kilobytes, "kb"), (UnitInformationStorage.megabytes, "mb"),
            (UnitInformationStorage.gigabytes, "gb"), (UnitInformationStorage.terabytes, "tb"),
            (UnitInformationStorage.kibibytes, "kib"), (UnitInformationStorage.mebibytes, "mib"), (UnitInformationStorage.gibibytes, "gib"),
            (UnitInformationStorage.bits, "bit bits"), (UnitInformationStorage.megabits, "mbit"), (UnitInformationStorage.gigabits, "gbit"),
            (UnitDuration.seconds, "s sec secs second seconds"), (UnitDuration.minutes, "min mins minute minutes"),
            (UnitDuration.hours, "h hr hrs hour hours"), (days, "d day days"), (weeks, "w week weeks"),
            (UnitPressure.bars, "bar bars"), (UnitPressure.poundsForcePerSquareInch, "psi"), (UnitPressure.kilopascals, "kpa"),
            (UnitEnergy.kilojoules, "kj"), (UnitEnergy.kilocalories, "kcal calories"), (UnitEnergy.kilowattHours, "kwh"),
            (UnitPower.kilowatts, "kw"), (UnitPower.watts, "watt watts"), (UnitPower.horsepower, "hp"),
        ]
        return Dictionary(uniqueKeysWithValues: named.flatMap { unit, names in names.split(separator: " ").map { (String($0), unit) } })
    }()

    private static let days = UnitDuration(symbol: "days", converter: UnitConverterLinear(coefficient: 86_400))
    private static let weeks = UnitDuration(symbol: "weeks", converter: UnitConverterLinear(coefficient: 604_800))

    static func answer(_ text: String, locale: Locale = .current) -> QuickAnswer? {
        guard text.count <= 200 else { return nil }
        let words = text.lowercased().replacingOccurrences(of: "→", with: " to ").split(separator: " ").map(String.init)
        // "10 cm in in" has two candidates, so take the first split that reads as units on both sides.
        for index in words.indices.dropFirst().dropLast() where ["in", "to", "as", "="].contains(words[index]) {
            if let target = units[words[(index + 1)...].joined(separator: " ")],
               let answer = convert(words[..<index].joined(separator: " "), to: target, locale: locale) { return answer }
        }
        return nil
    }

    private static func convert(_ source: String, to target: Dimension, locale: Locale) -> QuickAnswer? {
        for start in source.indices where source[start].isLetter || "°'\"".contains(source[start]) {
            let name = source[start...].trimmingCharacters(in: .whitespaces)
            guard let unit = units[name], type(of: unit) == type(of: target),
                  case .success(let amount) = Calculator.evaluate(String(source[..<start]), locale: locale) else { continue }
            let value = Measurement(value: NSDecimalNumber(decimal: amount).doubleValue, unit: unit).converted(to: target).value
            guard value.isFinite, let number = Decimal(string: String(value)) else { return nil }
            let digits = abs(value) >= 100 ? 2 : abs(value) >= 0.01 ? 4 : 8
            return QuickAnswer(symbol: "arrow.left.arrow.right",
                               question: "\(Calculator.format(amount, locale: locale)) \(unit.symbol)",
                               result: "\(Calculator.format(number, digits: digits, locale: locale)) \(target.symbol)",
                               copy: "\(Calculator.format(number, digits: digits, grouping: false, locale: locale)) \(target.symbol)",
                               note: rate(from: unit, to: target, locale: locale))
        }
        return nil
    }

    /// Temperatures have no single rate.
    private static func rate(from unit: Dimension, to target: Dimension, locale: Locale) -> String? {
        guard !(unit is UnitTemperature), let rate = Decimal(string: String(Measurement(value: 1, unit: unit).converted(to: target).value)) else { return nil }
        return "1 \(unit.symbol) is \(Calculator.format(rate, digits: rate < 0.01 ? 8 : 4, locale: locale)) \(target.symbol)"
    }
}
