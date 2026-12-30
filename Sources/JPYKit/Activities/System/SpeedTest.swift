import Foundation
import Observation

/// What `networkQuality` of macOS measured.
struct SpeedResult: Codable, Equatable {
    /// Bits a second.
    var download: Double
    var upload: Double
    /// Seconds until something answers while the line is busy. nil when it was not measured.
    var response: Double?
    var date: Date

    /// nil when it could not measure, such as without a connection.
    static func parse(_ text: String, at date: Date) -> SpeedResult? {
        struct Output: Decodable {
            var dl_throughput: Double?
            var ul_throughput: Double?
            /// Round trips a minute.
            var responsiveness: Double?
            var error_code: Int?
        }
        guard let output = try? JSONDecoder().decode(Output.self, from: Data(text.utf8)), output.error_code ?? 0 == 0,
              let download = output.dl_throughput, let upload = output.ul_throughput, isPossible(download), isPossible(upload) else { return nil }
        return SpeedResult(download: download, upload: upload, response: output.responsiveness.flatMap { $0 > 0 && $0.isFinite ? 60 / $0 : nil }, date: date)
    }

    /// More than a petabit is not a home connection but a broken answer.
    private static func isPossible(_ bits: Double) -> Bool { bits > 0 && bits < 1e15 }

    /// Apple calls these high, medium and low responsiveness.
    enum Pace {
        case quick, fair, slow

        var title: String {
            switch self {
            case .quick: "Quick"
            case .fair: "Fair"
            case .slow: "Slow"
            }
        }

        var meaning: String {
            switch self {
            case .quick: "Calls stay smooth"
            case .fair: "Calls may pause"
            case .slow: "Calls may break up"
            }
        }
    }

    var pace: Pace? { response.map { $0 <= 0.06 ? .quick : $0 <= 0.3 ? .fair : .slow } }

    /// Says more than a number of bits.
    static func fileTime(_ bits: Double, locale: Locale = .current) -> String {
        let seconds = max(1, (8e9 / bits).rounded())
        guard seconds < 360_000 else { return "1 GB takes days" }
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : seconds < 3600 ? [.minutes] : [.hours]
        return "1 GB in \(Duration.seconds(seconds).formatted(.units(allowed: units, width: .abbreviated).locale(locale)))"
    }

    func when(now: Date = .now, calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "Today, \(time)" }
        return "\(date.formatted(.dateTime.day().month(.abbreviated).year())), \(time)"
    }
}

/// Measures the connection with the tool of macOS. Only when somebody asks for it, because it uses data and asks a server of Apple.
@MainActor @Observable
final class SpeedTest {
    nonisolated static let notice = "This uses data and asks a server of Apple."
    nonisolated static let command = "/usr/bin/networkQuality -c 2>/dev/null"
    static let key = "system.speed"

    private(set) var last: SpeedResult?
    private(set) var isRunning = false
    private(set) var hasFailed = false
    /// Takes the place of the readings.
    var isShown = false
    /// nil when it could not measure. Not called when somebody stopped it.
    @ObservationIgnored var ended: (SpeedResult?) -> Void = { _ in }

    @ObservationIgnored private let measure: @Sendable () async -> String?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var test: Task<Void, Never>?
    @ObservationIgnored private var isDemo = false

    /// The answer lists every single measurement, so it is long.
    private static let runner = ScriptRunner(timeout: .seconds(60), byteLimit: 1 << 20, queue: DispatchQueue(label: "jpy.system.speed", qos: .userInitiated))

    init(defaults: UserDefaults?, measure: @escaping @Sendable () async -> String? = {
        let output = await SpeedTest.runner.run(SpeedTest.command)
        return output?.status.succeeded == true ? output?.text : nil
    }) {
        (self.defaults, self.measure) = (defaults, measure)
        last = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SpeedResult.self, from: $0) }
    }

    func start() {
        guard !isDemo, !isRunning else { return }
        (isRunning, hasFailed) = (true, false)
        test = Task { [weak self, measure] in
            let text = await measure()
            guard !Task.isCancelled, let self else { return }
            let result = text.flatMap { SpeedResult.parse($0, at: Date()) }
            (isRunning, hasFailed) = (false, result == nil)
            if let result {
                last = result
                if let data = try? JSONEncoder().encode(result) { defaults?.set(data, forKey: Self.key) }
            }
            ended(result)
        }
    }

    func stop() {
        test?.cancel()
        isRunning = false
    }

    /// Nobody looks any more. A test that runs is still there when they are back.
    func leave() { if !isRunning { (isShown, hasFailed) = (false, false) } }

    enum DemoState { case first, running, failed, done }

    func loadDemo(_ state: DemoState = .done, at now: Date = Date(timeIntervalSinceReferenceDate: 800_000_000)) {
        isDemo = true
        (isRunning, hasFailed) = (state == .running, state == .failed)
        last = state == .first ? nil : SpeedResult(download: 243e6, upload: 38.4e6, response: 0.118, date: now)
    }
}

extension Services {
    /// Closed by then, the notch says how it went.
    func speedTestEnded(_ result: SpeedResult?) {
        guard !isShown(.system) else { return }
        let down = result.map { SystemValueText.bitsPerSecond($0.download).label }, up = result.map { SystemValueText.bitsPerSecond($0.upload).label }
        hud.show(HUDEvent(kind: .limit, symbol: SpeedView.symbol, tint: ActivityID.system.tint, text: up.map { "Up \($0)" } ?? "No connection", leading: down.map { "Down \($0)" }), for: 6)
        leave(.system)
    }
}
