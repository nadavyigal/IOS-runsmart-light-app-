import Foundation

// C8.3: structured steps and repeats (UX spec §B.5, v1.3 C8.3).
//
// Wire shape in `workouts.workout_structure` (version 1). It extends the shape
// `StructuredWorkoutFactory` already reads; nothing in production wrote steps before C8.3.
//
//   {"version":1,"source":"coach","steps":[
//     {"type":"warmup","duration_seconds":900,"effort":"easy","description":"Warm-up 15 min · easy"},
//     {"type":"repeat","repeat_count":6,"steps":[
//        {"type":"run","distance_meters":800,"pace_from_seconds_per_km":230,"pace_to_seconds_per_km":240,"pace_seconds_per_km":235},
//        {"type":"recovery","recover_kind":"jog","duration_seconds":90}],
//      "reps_count":6,"rep_distance":"800 m","pace_seconds_per_km":235,"note":"90 s jog recovery"},
//     {"type":"cooldown","duration_seconds":600}]}
//
// A repeat of one Run plus one Recover also writes the old `reps_count` / `rep_distance` / `note`
// keys, so a 1.2.6 client still builds its live guide from it. Repeats are not nested in v2.

nonisolated enum CoachStepKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case warmup, run, recover, cooldown

    var id: String { rawValue }

    var label: String {
        switch self {
        case .warmup: "Warm-up"
        case .run: "Run"
        case .recover: "Recover"
        case .cooldown: "Cool-down"
        }
    }

    /// The `type` key in `workout_structure`.
    var wireType: String {
        switch self {
        case .warmup: "warmup"
        case .run: "run"
        case .recover: "recovery"
        case .cooldown: "cooldown"
        }
    }

    init?(wireType: String) {
        switch wireType.lowercased() {
        case "warmup", "warm_up", "warm-up": self = .warmup
        case "run", "work", "main": self = .run
        case "recovery", "recover", "rest", "recovery_jog": self = .recover
        case "cooldown", "cool_down", "cool-down": self = .cooldown
        default: return nil
        }
    }
}

nonisolated enum CoachRecoverKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case jog, walk, stand

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var spoken: String {
        switch self {
        case .jog: "jogging"
        case .walk: "walking"
        case .stand: "standing"
        }
    }
}

/// Effort words, allowed instead of a pace (G9).
nonisolated enum CoachStepEffort: String, CaseIterable, Codable, Identifiable, Sendable {
    case easy, steady, hard

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

nonisolated enum CoachStepAmount: Codable, Equatable, Hashable, Sendable {
    case distance(meters: Int)
    case time(seconds: Int)

    static let metersRange: ClosedRange<Int> = 50...50_000
    static let secondsRange: ClosedRange<Int> = 10...18_000

    var isValid: Bool {
        switch self {
        case .distance(let meters): Self.metersRange.contains(meters)
        case .time(let seconds): Self.secondsRange.contains(seconds)
        }
    }

    /// "800 m", "1.5 km", "90 s", "15 min", "1 h 10 min".
    var label: String {
        switch self {
        case .distance(let meters):
            return meters < 1_000 ? "\(meters) m" : "\(CoachWorkoutFormat.distance(Double(meters) / 1_000)) km"
        case .time(let seconds):
            // Under two minutes with seconds: "90 s", as coaches write recoveries.
            if seconds < 60 || (seconds < 120 && seconds % 60 != 0) { return "\(seconds) s" }
            let minutes = seconds / 60
            let rest = seconds % 60
            if rest != 0 { return "\(minutes) min \(rest) s" }
            if minutes < 60 { return "\(minutes) min" }
            return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
        }
    }

    var spoken: String {
        switch self {
        case .distance(let meters):
            return meters < 1_000 ? "\(meters) meters" : "\(CoachWorkoutFormat.distance(Double(meters) / 1_000)) kilometers"
        case .time(let seconds):
            if seconds < 60 || (seconds < 120 && seconds % 60 != 0) { return "\(seconds) seconds" }
            let minutes = seconds / 60
            let rest = seconds % 60
            let unit = minutes == 1 ? "minute" : "minutes"
            return rest == 0 ? "\(minutes) \(unit)" : "\(minutes) \(unit) \(rest) seconds"
        }
    }
}

nonisolated struct CoachStep: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var kind: CoachStepKind
    var amount: CoachStepAmount
    /// Seconds per km. `paceFrom` is the faster end. Both or neither.
    var paceFrom: Int?
    var paceTo: Int?
    var effort: CoachStepEffort?
    /// Recover only.
    var recoverKind: CoachRecoverKind?

    init(kind: CoachStepKind, amount: CoachStepAmount, paceFrom: Int? = nil, paceTo: Int? = nil,
         effort: CoachStepEffort? = nil, recoverKind: CoachRecoverKind? = nil) {
        self.kind = kind
        self.amount = amount
        self.paceFrom = paceFrom
        self.paceTo = paceTo
        self.effort = effort
        self.recoverKind = kind == .recover ? (recoverKind ?? .jog) : nil
    }

    var pace: (from: Int, to: Int)? {
        guard let paceFrom, let paceTo else { return nil }
        return (paceFrom, paceTo)
    }

    var paceCenter: Int? { pace.map { ($0.from + $0.to) / 2 } }

    /// "3:50–4:00 /km", "90 s jog"'s "jog", or the effort word.
    var targetLabel: String? {
        if kind == .recover { return recoverKind?.rawValue }
        if let pace { return "\(CoachWorkoutFormat.pace(pace.from))–\(CoachWorkoutFormat.pace(pace.to)) /km" }
        return effort?.rawValue
    }

    /// B3 row: "Run · 800 m · 3:50–4:00 /km".
    var rowLabel: String {
        [kind.label, amount.label, targetLabel].compactMap { $0 }.joined(separator: " · ")
    }

    /// VoiceOver: "run 800 meters at 3 minutes 50 seconds to 4 minutes per kilometer".
    var spoken: String {
        switch kind {
        case .recover:
            return "recover \(amount.spoken) \(recoverKind?.spoken ?? "jogging")"
        default:
            var text = "\(kind.label.lowercased().replacingOccurrences(of: "-", with: " ")) \(amount.spoken)"
            if let pace {
                text += " at \(CoachWorkoutFormat.spokenPace(pace.from)) to \(CoachWorkoutFormat.spokenPace(pace.to))"
            } else if let effort {
                text += ", \(effort.rawValue)"
            }
            return text
        }
    }

    var error: String? {
        guard amount.isValid else {
            if case .distance = amount { return CoachStepsCopy.stepDistanceRange }
            return CoachStepsCopy.stepTimeRange
        }
        if let pace, pace.from > pace.to { return CoachWorkoutCopy.paceOrder }
        return nil
    }
}

nonisolated struct CoachRepeat: Codable, Equatable, Identifiable, Sendable {
    static let countRange: ClosedRange<Int> = 2...30

    var id = UUID()
    var count: Int
    var steps: [CoachStep]
}

nonisolated enum CoachStepItem: Codable, Equatable, Identifiable, Sendable {
    case step(CoachStep)
    case repeated(CoachRepeat)

    var id: UUID {
        switch self {
        case .step(let step): step.id
        case .repeated(let block): block.id
        }
    }

    /// The steps in run order, repeats expanded.
    var expanded: [CoachStep] {
        switch self {
        case .step(let step): [step]
        case .repeated(let block): Array(repeating: block.steps, count: min(max(block.count, 0), 50)).flatMap { $0 }
        }
    }
}

/// Where a step sits: a top-level item, or a step inside a repeat.
nonisolated struct CoachStepPath: Equatable, Hashable, Sendable {
    var item: Int
    var inner: Int?
}

nonisolated struct CoachWorkoutSteps: Codable, Equatable, Sendable {
    static let wireVersion = 1
    static let longWorkoutMinutes = 240

    var items: [CoachStepItem]

    init(items: [CoachStepItem]) {
        self.items = items
    }

    var allSteps: [CoachStep] { items.flatMap(\.expanded) }

    // MARK: Starters (§B.5 "Starter templates")

    enum Starter: String, CaseIterable, Identifiable, Sendable {
        case intervals, tempo, runWalk

        var id: String { rawValue }

        var label: String {
            switch self {
            case .intervals: "Intervals (6 × 800 m)"
            case .tempo: "Tempo (20 min)"
            case .runWalk: "Run–walk (8 × 1 min run, 1 min walk)"
            }
        }
    }

    static func starter(_ starter: Starter) -> CoachWorkoutSteps {
        switch starter {
        case .intervals:
            CoachWorkoutSteps(items: [
                .step(CoachStep(kind: .warmup, amount: .time(seconds: 900), effort: .easy)),
                .repeated(CoachRepeat(count: 6, steps: [
                    CoachStep(kind: .run, amount: .distance(meters: 800), effort: .hard),
                    CoachStep(kind: .recover, amount: .time(seconds: 90), recoverKind: .jog),
                ])),
                .step(CoachStep(kind: .cooldown, amount: .time(seconds: 600), effort: .easy)),
            ])
        case .tempo:
            CoachWorkoutSteps(items: [
                .step(CoachStep(kind: .warmup, amount: .time(seconds: 600), effort: .easy)),
                .step(CoachStep(kind: .run, amount: .time(seconds: 1_200), effort: .steady)),
                .step(CoachStep(kind: .cooldown, amount: .time(seconds: 600), effort: .easy)),
            ])
        case .runWalk:
            CoachWorkoutSteps(items: [
                .repeated(CoachRepeat(count: 8, steps: [
                    CoachStep(kind: .run, amount: .time(seconds: 60), effort: .easy),
                    CoachStep(kind: .recover, amount: .time(seconds: 60), recoverKind: .walk),
                ])),
            ])
        }
    }

    /// What "Add step" inserts for each kind.
    static func newStep(_ kind: CoachStepKind) -> CoachStep {
        switch kind {
        case .warmup: CoachStep(kind: .warmup, amount: .time(seconds: 600), effort: .easy)
        case .run: CoachStep(kind: .run, amount: .distance(meters: 1_000))
        case .recover: CoachStep(kind: .recover, amount: .time(seconds: 90), recoverKind: .jog)
        case .cooldown: CoachStep(kind: .cooldown, amount: .time(seconds: 600), effort: .easy)
        }
    }

    static func newRepeat() -> CoachRepeat {
        CoachRepeat(count: 4, steps: [
            CoachStep(kind: .run, amount: .distance(meters: 400)),
            CoachStep(kind: .recover, amount: .time(seconds: 60), recoverKind: .jog),
        ])
    }

    // MARK: Validation (§B.5)

    /// Blocking errors, first one shown. Empty means the steps can be saved.
    var errors: [String] {
        var result: [String] = []
        if !allSteps.contains(where: { $0.kind == .run }) && !items.isEmpty {
            result.append(CoachStepsCopy.needsRun)
        }
        if items.isEmpty { result.append(CoachStepsCopy.needsRun) }
        for item in items {
            switch item {
            case .step(let step):
                if let error = step.error { result.append(error) }
            case .repeated(let block):
                if block.steps.isEmpty { result.append(CoachStepsCopy.repeatNeedsStep) }
                if !CoachRepeat.countRange.contains(block.count) { result.append(CoachStepsCopy.repeatRange) }
                result.append(contentsOf: block.steps.compactMap(\.error))
            }
        }
        if allSteps.count > 100 { result.append(CoachStepsCopy.tooManySteps) }
        var seen = Set<String>()
        return result.filter { seen.insert($0).inserted }
    }

    // MARK: Estimate (§B.5 preview)

    struct Estimate: Equatable, Sendable {
        /// Nil when a time step has no pace to turn into distance.
        var km: Double?
        /// Nil when a distance step has no pace to turn into time.
        var minutes: Int?
        var usedEasyPace: Bool
        /// Distance from distance steps alone (always known). Written to `workouts.distance` when `km` is nil.
        var knownKm: Double
    }

    /// `easyPace` (seconds per km) fills in steps that have no pace.
    func estimate(easyPace: Int? = nil) -> Estimate {
        var meters = 0.0
        var seconds = 0.0
        var knownMeters = 0.0
        var kmKnown = true
        var timeKnown = true
        var usedEasy = false
        for step in allSteps {
            let pace: Double?
            if let center = step.paceCenter {
                pace = Double(center)
            } else if let easyPace, step.kind != .recover || step.recoverKind == .jog {
                pace = Double(easyPace)
                usedEasy = true
            } else {
                pace = nil
            }
            switch step.amount {
            case .distance(let m):
                meters += Double(m)
                knownMeters += Double(m)
                if let pace { seconds += Double(m) / 1_000 * pace } else { timeKnown = false }
            case .time(let s):
                seconds += Double(s)
                if step.kind == .recover && step.recoverKind == .stand { continue }
                if let pace, pace > 0 { meters += Double(s) / pace * 1_000 } else { kmKnown = false }
            }
        }
        return Estimate(km: kmKnown ? meters / 1_000 : nil,
                        minutes: timeKnown ? Int((seconds / 60).rounded()) : nil,
                        usedEasyPace: usedEasy,
                        knownKm: knownMeters / 1_000)
    }

    /// "About 8.5 km · 52 min", with the §B.5 wording when a pace is missing.
    func previewLine(athlete: String, easyPace: Int? = nil) -> String {
        let estimate = estimate(easyPace: easyPace)
        let km = estimate.km.map { "About \(CoachWorkoutFormat.distance(($0 * 10).rounded() / 10)) km" }
        switch (km, estimate.minutes) {
        case let (km?, minutes?):
            if estimate.usedEasyPace {
                return BidiText.fill("{km} · about {min} min (estimated with {Athlete}'s easy pace)",
                                     ["km": km, "min": String(minutes), "Athlete": athlete])
            }
            return "\(km) · \(minutes) min"
        case let (km?, nil):
            return "\(km) · time depends on pace"
        case let (nil, minutes?):
            return "About \(minutes) min · distance depends on pace"
        case (nil, nil):
            return "About \(CoachWorkoutFormat.distance((estimate.knownKm * 10).rounded() / 10)) km of set distance · time depends on pace"
        }
    }

    /// Soft warning: Save is still allowed.
    func warning(easyPace: Int? = nil) -> String? {
        guard let minutes = estimate(easyPace: easyPace).minutes, minutes > Self.longWorkoutMinutes else { return nil }
        return CoachStepsCopy.overFourHours
    }

    // MARK: Text (§B.5 athlete-facing summary, written to `notes`)

    /// "Warm-up 15 min · 6 × 800 m at 3:50–4:00 /km, 90 s jog · Cool-down 10 min".
    var summary: String {
        items.map { item -> String in
            switch item {
            case .step(let step):
                return Self.inlineText(step, leading: true)
            case .repeated(let block):
                let parts = block.steps.enumerated().map { index, step in
                    Self.inlineText(step, leading: index > 0)
                }
                return "\(block.count) × \(parts.joined(separator: ", "))"
            }
        }.joined(separator: " · ")
    }

    private static func inlineText(_ step: CoachStep, leading: Bool) -> String {
        switch step.kind {
        case .recover:
            return "\(step.amount.label) \(step.recoverKind?.rawValue ?? "jog")"
        case .run where !leading:
            return [step.amount.label, step.pace.map { "at \(CoachWorkoutFormat.pace($0.from))–\(CoachWorkoutFormat.pace($0.to)) /km" } ?? step.effort?.rawValue]
                .compactMap { $0 }.joined(separator: " ")
        case .run:
            return ["Run \(step.amount.label)", step.pace.map { "at \(CoachWorkoutFormat.pace($0.from))–\(CoachWorkoutFormat.pace($0.to)) /km" } ?? step.effort?.rawValue]
                .compactMap { $0 }.joined(separator: " ")
        case .warmup, .cooldown:
            return "\(step.kind.label) \(step.amount.label)"
        }
    }

    /// VoiceOver sentence for a whole item (§C.4 "Step rows read as sentences").
    static func spoken(_ item: CoachStepItem) -> String {
        switch item {
        case .step(let step):
            let text = step.spoken
            return text.prefix(1).uppercased() + text.dropFirst()
        case .repeated(let block):
            let parts = block.steps.map(\.spoken)
            return "Repeat \(block.count) times: " + parts.joined(separator: ", then ")
        }
    }

    // MARK: Editing

    func step(at path: CoachStepPath) -> CoachStep? {
        guard items.indices.contains(path.item) else { return nil }
        switch (items[path.item], path.inner) {
        case (.step(let step), nil): return step
        case (.repeated(let block), let inner?) where block.steps.indices.contains(inner): return block.steps[inner]
        default: return nil
        }
    }

    mutating func replace(at path: CoachStepPath, with step: CoachStep) {
        guard items.indices.contains(path.item) else { return }
        switch (items[path.item], path.inner) {
        case (.step, nil):
            items[path.item] = .step(step)
        case (.repeated(var block), let inner?) where block.steps.indices.contains(inner):
            block.steps[inner] = step
            items[path.item] = .repeated(block)
        default:
            break
        }
    }

    mutating func setRepeatCount(item: Int, count: Int) {
        guard items.indices.contains(item), case .repeated(var block) = items[item] else { return }
        block.count = count
        items[item] = .repeated(block)
    }

    mutating func addToRepeat(item: Int, kind: CoachStepKind) {
        guard items.indices.contains(item), case .repeated(var block) = items[item] else { return }
        block.steps.append(Self.newStep(kind))
        items[item] = .repeated(block)
    }

    /// Removes the step or repeat at `path` and returns what the undo needs.
    @discardableResult
    mutating func remove(at path: CoachStepPath) -> CoachWorkoutSteps {
        let before = self
        guard items.indices.contains(path.item) else { return before }
        if let inner = path.inner, case .repeated(var block) = items[path.item], block.steps.indices.contains(inner) {
            block.steps.remove(at: inner)
            items[path.item] = .repeated(block)
        } else {
            items.remove(at: path.item)
        }
        return before
    }

    func canMove(_ path: CoachStepPath, by offset: Int) -> Bool {
        if let inner = path.inner {
            guard case .repeated(let block) = items[safe: path.item] else { return false }
            return block.steps.indices.contains(inner + offset)
        }
        return items.indices.contains(path.item + offset)
    }

    mutating func move(_ path: CoachStepPath, by offset: Int) {
        guard canMove(path, by: offset) else { return }
        if let inner = path.inner, case .repeated(var block) = items[path.item] {
            block.steps.swapAt(inner, inner + offset)
            items[path.item] = .repeated(block)
        } else {
            items.swapAt(path.item, path.item + offset)
        }
    }

    // MARK: Wire format

    /// JSON for `workout_structure`. Keys are sorted so two saves of the same steps are equal.
    var wireJSON: String {
        let object: [String: Any] = [
            "version": Self.wireVersion,
            "source": "coach",
            "steps": items.map(Self.wireItem),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "{\"steps\":[]}" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func wireStep(_ step: CoachStep) -> [String: Any] {
        var object: [String: Any] = ["type": step.kind.wireType, "description": step.rowLabel]
        switch step.amount {
        case .distance(let meters): object["distance_meters"] = meters
        case .time(let seconds): object["duration_seconds"] = seconds
        }
        if let pace = step.pace {
            object["pace_from_seconds_per_km"] = pace.from
            object["pace_to_seconds_per_km"] = pace.to
            object["pace_seconds_per_km"] = (pace.from + pace.to) / 2
        }
        if let effort = step.effort { object["effort"] = effort.rawValue }
        if let recover = step.recoverKind { object["recover_kind"] = recover.rawValue }
        return object
    }

    private static func wireItem(_ item: CoachStepItem) -> [String: Any] {
        switch item {
        case .step(let step):
            return wireStep(step)
        case .repeated(let block):
            var object: [String: Any] = [
                "type": "repeat",
                "repeat_count": block.count,
                "steps": block.steps.map(wireStep),
            ]
            // 1.2.6 reads a repeat as `reps_count` × `rep_distance` with the recovery in `note`.
            if block.steps.count == 2, block.steps[0].kind == .run, block.steps[1].kind == .recover,
               case .distance(let meters) = block.steps[0].amount {
                object["reps_count"] = block.count
                object["rep_distance"] = "\(meters) m"
                if let center = block.steps[0].paceCenter { object["pace_seconds_per_km"] = center }
                object["note"] = "\(block.steps[1].amount.label) \(block.steps[1].recoverKind?.rawValue ?? "jog") recovery"
            }
            return object
        }
    }

    /// Reads a coach (version 1) structure. Nil for anything else, including older or AI shapes:
    /// the editor then shows the text summary read-only with "Rebuild as steps".
    init?(wireJSON json: String) {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (object["version"] as? Int) == Self.wireVersion,
              let rawSteps = object["steps"] as? [[String: Any]], !rawSteps.isEmpty else { return nil }
        var items: [CoachStepItem] = []
        for raw in rawSteps {
            if (raw["type"] as? String) == "repeat" {
                // Bounded here: the server checks only the top-level shape, and the guide loops over the count.
                guard let count = raw["repeat_count"] as? Int, CoachRepeat.countRange.contains(count),
                      let inner = raw["steps"] as? [[String: Any]], (1...20).contains(inner.count) else { return nil }
                var steps: [CoachStep] = []
                for innerRaw in inner {
                    guard let step = Self.step(from: innerRaw) else { return nil }
                    steps.append(step)
                }
                items.append(.repeated(CoachRepeat(count: count, steps: steps)))
            } else {
                guard let step = Self.step(from: raw) else { return nil }
                items.append(.step(step))
            }
        }
        self.items = items
    }

    private static func step(from raw: [String: Any]) -> CoachStep? {
        guard let type = raw["type"] as? String, let kind = CoachStepKind(wireType: type) else { return nil }
        let amount: CoachStepAmount
        if let meters = raw["distance_meters"] as? Int {
            amount = .distance(meters: meters)
        } else if let seconds = raw["duration_seconds"] as? Int {
            amount = .time(seconds: seconds)
        } else {
            return nil
        }
        return CoachStep(kind: kind, amount: amount,
                         paceFrom: raw["pace_from_seconds_per_km"] as? Int,
                         paceTo: raw["pace_to_seconds_per_km"] as? Int,
                         effort: (raw["effort"] as? String).flatMap(CoachStepEffort.init(rawValue:)),
                         recoverKind: (raw["recover_kind"] as? String).flatMap(CoachRecoverKind.init(rawValue:)))
    }
}

nonisolated enum CoachStepsCopy {
    static let needsRun = "Add at least one Run step"
    static let repeatNeedsStep = "A repeat needs at least one step"
    static let repeatRange = "Repeats must be between 2 and 30"
    static let overFourHours = "This workout is over 4 hours. Check the steps."
    static let stepDistanceRange = "Enter a distance between 50 m and 50 km"
    static let stepTimeRange = "Enter a time between 10 seconds and 5 hours"
    static let tooManySteps = "Keep the workout under 100 steps"
    static let summaryTooLong = "Too many steps to save. Put steps that repeat into a repeat"
    static let addStep = "Add step"
    static let addSteps = "Add steps"
    static let removeSteps = "Remove steps"
    static let rebuildAsSteps = "Rebuild as steps"
    static let stepDeleted = "Step deleted"
    static let undo = "Undo"
    static let steps = "Steps"
    static let moveUp = "Move up"
    static let moveDown = "Move down"

    /// C8.10: a template has no athlete yet.
    static let athletesSee = "Athletes see:"

    static func athleteSees(_ athlete: String) -> String {
        guard !athlete.isEmpty else { return athletesSee }
        return BidiText.fill("{Athlete} sees:", ["Athlete": athlete])
    }
}

nonisolated private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
