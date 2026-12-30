import Foundation

/// The one form both tools write, "2026-01-07T12:00:00.000Z". Everything else goes to the system's slower formatter.
enum AgentTimestamp {
    static func date(_ text: String) -> Date? {
        var text = text
        return text.withUTF8 { bytes in
            guard bytes.count == 24, bytes[23] == UInt8(ascii: "Z") else { return nil }
            for (index, mark) in zip([4, 7, 10, 13, 16, 19], "--T::.".utf8) where bytes[index] != mark { return nil }
            func number(_ range: Range<Int>) -> Int? {
                var value = 0
                for byte in bytes[range] {
                    guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) else { return nil }
                    value = value * 10 + Int(byte - UInt8(ascii: "0"))
                }
                return value
            }
            guard let year = number(0..<4), let month = number(5..<7), let day = number(8..<10),
                  let hour = number(11..<13), let minute = number(14..<16), let second = number(17..<19), let milli = number(20..<23),
                  (2001...2100).contains(year), (1...12).contains(month), (1...28).contains(day) || isDay(day, month, year),
                  hour < 24, minute < 60, second < 60 else { return nil }
            // Days since 1970-01-01 in the Gregorian calendar, with March as the first month.
            let shifted = month > 2 ? year : year - 1, monthIndex = (month + 9) % 12
            let days = 365 * shifted + shifted / 4 - shifted / 100 + shifted / 400 + (153 * monthIndex + 2) / 5 + day - 1 - 719_468
            let seconds = days * 86_400 + hour * 3_600 + minute * 60 + second
            return Date(timeIntervalSince1970: Double(seconds) + Double(milli) / 1_000)
        }
    }

    private static func isDay(_ day: Int, _ month: Int, _ year: Int) -> Bool {
        let isLeap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        return day >= 1 && day <= [31, isLeap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
    }
}
