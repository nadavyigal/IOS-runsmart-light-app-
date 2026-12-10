import Foundation
import Supabase
import XCTest
@testable import IOS_RunSmart_app

/// C8.10: templates service, B8 list model, "Save as template" and template edit mode.
@MainActor
final class CoachWorkoutTemplatesTests: XCTestCase {
    private let coach = UUID()
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        return calendar
    }

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "templates.\(UUID().uuidString)")!
    }

    private func template(_ name: String, type: String = "easy", distance: Double = 5, duration: Int? = 30,
                          pace: Int? = nil, structure: String? = nil) -> CoachWorkoutTemplate {
        CoachWorkoutTemplate(id: UUID(), name: name, type: type, distance: distance, duration: duration,
                             pace: pace, workoutStructure: structure)
    }

    private func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: Params and names

    func testSaveParamsSendEveryKeyAndStepsAsAnObject() throws {
        var draft = CoachWorkoutDraft(date: .now)
        draft.kind = .intervals
        draft.steps = .starter(.intervals)
        let params = CoachTemplateSaveParams(id: UUID(), name: "  Track night  ", draft: draft, calendar: calendar)
        let body = try json(params)
        XCTAssertEqual(Set(body.keys), ["p_id", "p_name", "p_type", "p_distance", "p_duration", "p_pace",
                                        "p_notes", "p_workout_structure", "p_intensity"])
        XCTAssertEqual(body["p_name"] as? String, "Track night")
        XCTAssertEqual(body["p_type"] as? String, "intervals")
        XCTAssertNotNil(body["p_workout_structure"] as? [String: Any], "steps go as a JSON object, not a string")
        XCTAssertTrue(body["p_pace"] is NSNull)
    }

    func testSimpleDraftSendsNullStructureAndPaceMiddle() throws {
        var draft = CoachWorkoutDraft(date: .now)
        draft.kind = .easy
        draft.distanceText = "6"
        draft.usesPace = true
        draft.paceFrom = 300
        draft.paceTo = 330
        let body = try json(CoachTemplateSaveParams(id: UUID(), name: "Easy", draft: draft, calendar: calendar))
        XCTAssertTrue(body["p_workout_structure"] is NSNull)
        XCTAssertEqual(body["p_distance"] as? Double, 6)
        XCTAssertEqual(body["p_pace"] as? Int, 315)
        XCTAssertEqual(body["p_notes"] as? String, "Easy run · 6 km · 5:00–5:30 /km")
    }

    func testNameRules() {
        XCTAssertFalse(CoachTemplateSaveParams.isValidName("   "))
        XCTAssertTrue(CoachTemplateSaveParams.isValidName(String(repeating: "x", count: 80)))
        XCTAssertFalse(CoachTemplateSaveParams.isValidName(String(repeating: "x", count: 81)))
        XCTAssertTrue(CoachTemplateSaveParams.isValidName("  " + String(repeating: "x", count: 80) + "  "))
    }

    func testDefaultNameIsTheSummaryCutToFit() {
        var draft = CoachWorkoutDraft(date: .now)
        draft.kind = .tempo
        draft.distanceText = "8"
        XCTAssertEqual(CoachTemplateSaveParams.defaultName(for: draft), "Tempo run · 8 km")
        draft.kind = .intervals
        draft.steps = CoachWorkoutSteps(items: Array(repeating: .step(CoachStep(kind: .run, amount: .distance(meters: 400))), count: 30))
        let name = CoachTemplateSaveParams.defaultName(for: draft)
        XCTAssertLessThanOrEqual(name.unicodeScalars.count, 80)
        XCTAssertTrue(name.hasSuffix("…"))
        XCTAssertTrue(CoachTemplateSaveParams.isValidName(name))
    }

    // MARK: Decoding, summary, search

    func testDecodesServerRowWithStructureObject() throws {
        let raw = """
        {"id":"7e000001-0000-4000-8000-000000000071","name":"6 × 800 m","type":"intervals","distance":7,
         "duration":52,"pace":null,"notes":"Warm up well","intensity":"threshold",
         "workout_structure":{"steps":[{"type":"warmup","duration_seconds":600}]},
         "updated_at":"2026-12-09T10:00:00+00:00"}
        """
        let row = try JSONDecoder().decode(CoachWorkoutTemplate.self, from: Data(raw.utf8))
        XCTAssertEqual(row.name, "6 × 800 m")
        XCTAssertEqual(row.duration, 52)
        XCTAssertTrue(row.workoutStructure?.contains("\"steps\"") ?? false)
        // The cache writes the structure as text and reads it back.
        let again = try JSONDecoder().decode(CoachWorkoutTemplate.self, from: JSONEncoder().encode(row))
        XCTAssertEqual(again, row)
    }

    func testSummaryLines() {
        XCTAssertEqual(template("Easy", distance: 5, duration: 30).summary, "5 km · about 30 min")
        XCTAssertEqual(template("Time", distance: 0, duration: 40).summary, "40 min")
        XCTAssertEqual(template("Rest", type: "rest", distance: 0, duration: nil).summary, "Rest day")
        var draft = CoachWorkoutDraft(date: .now)
        draft.kind = .intervals
        draft.steps = .starter(.intervals)
        let steps = template("Steps", type: "intervals", distance: 6, duration: 45, structure: draft.steps?.wireJSON)
        XCTAssertTrue(steps.summary.hasSuffix("about 45 min"), steps.summary)
        XCTAssertTrue(steps.summary.contains(draft.steps!.summary), steps.summary)
    }

    func testSearchMatchesNameAndSummaryIgnoringCase() {
        let hills = template("Hill Repeats", type: "hill", distance: 8)
        XCTAssertTrue(hills.matches("hill"))
        XCTAssertTrue(hills.matches("8 km"))
        XCTAssertTrue(hills.matches("  "))
        XCTAssertFalse(hills.matches("tempo"))
    }

    func testErrorMapping() {
        XCTAssertEqual(CoachTemplateError.map(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(CoachTemplateError.offline.message, CoachTemplateCopy.needsConnection)
        XCTAssertEqual(CoachTemplateError.limitReached.message, CoachTemplateCopy.limitReached)
    }

    func testServerCapErrorShowsTheLimitMessage() {
        let error = CoachTemplateError.map(PostgrestError(code: "P0001", message: "template_limit"))
        XCTAssertEqual(error, .limitReached)
        XCTAssertEqual(error.message, "You have 500 templates. Delete one to save another.")
        XCTAssertEqual(CoachTemplateError.map(PostgrestError(code: "P0002", message: "template_not_found")), .notFound)
    }

    // MARK: B8 model

    func testLoadStoresCacheAndOfflineReadsIt() async {
        let store = defaults()
        let rows = [template("Easy 5 km"), template("Long 18 km", type: "long", distance: 18)]
        let online = CoachTemplatesModel(service: MockCoachTemplateService(templates: rows),
                                         cache: CoachTemplateCache(defaults: store), coachID: { self.coach })
        XCTAssertEqual(online.phase, .loading)
        await online.load()
        XCTAssertEqual(online.phase, .loaded)
        XCTAssertEqual(online.templates.map(\.name), ["Easy 5 km", "Long 18 km"])

        // Offline: the cached list shows at once, and a failed read keeps it.
        let offline = CoachTemplatesModel(service: MockCoachTemplateService(failure: URLError(.notConnectedToInternet)),
                                          cache: CoachTemplateCache(defaults: store), coachID: { self.coach })
        offline.isOnline = false
        XCTAssertEqual(offline.phase, .loaded)
        await offline.load()
        XCTAssertEqual(offline.templates.count, 2)
        XCTAssertTrue(offline.isReadOnly)

        // Another coach on the same phone sees none of it.
        let other = CoachTemplatesModel(service: MockCoachTemplateService(failure: URLError(.notConnectedToInternet)),
                                        cache: CoachTemplateCache(defaults: store), coachID: { UUID() })
        await other.load()
        XCTAssertEqual(other.phase, .failed)
        XCTAssertTrue(other.templates.isEmpty)
    }

    func testEmptyAndNoResults() async {
        let empty = CoachTemplatesModel(service: MockCoachTemplateService(), cache: CoachTemplateCache(defaults: defaults()),
                                        coachID: { self.coach })
        await empty.load()
        XCTAssertTrue(empty.showsEmpty)
        XCTAssertFalse(empty.showsNoResults)

        let model = CoachTemplatesModel(service: MockCoachTemplateService(templates: [template("Easy 5 km")]),
                                        cache: CoachTemplateCache(defaults: defaults()), coachID: { self.coach })
        await model.load()
        model.query = "fartlek"
        XCTAssertTrue(model.showsNoResults)
        XCTAssertEqual(CoachTemplateCopy.noResults(model.trimmedQuery), "No templates match '\u{2068}fartlek\u{2069}'.")
        model.query = "easy"
        XCTAssertEqual(model.filtered.count, 1)
        XCTAssertFalse(model.showsNoResults)
    }

    func testDeleteRemovesAndUpdatesCache() async {
        let store = defaults()
        let doomed = template("Old tempo", type: "tempo", distance: 8)
        let service = MockCoachTemplateService(templates: [doomed, template("Easy 5 km")])
        let model = CoachTemplatesModel(service: service, cache: CoachTemplateCache(defaults: store), coachID: { self.coach })
        await model.load()
        await model.delete(doomed)
        XCTAssertEqual(service.deletes, [doomed.id])
        XCTAssertEqual(model.templates.map(\.name), ["Easy 5 km"])
        XCTAssertEqual(CoachTemplateCache(defaults: store).load(coachID: coach)?.map(\.name), ["Easy 5 km"])
    }

    func testFailedDeletePutsTheRowBack() async {
        let row = template("Keep me")
        let service = MockCoachTemplateService(templates: [row])
        let model = CoachTemplatesModel(service: service, cache: CoachTemplateCache(defaults: defaults()), coachID: { self.coach })
        await model.load()
        service.failure = URLError(.timedOut)
        await model.delete(row)
        XCTAssertEqual(model.templates, [row])
        XCTAssertEqual(model.message, CoachTemplateCopy.needsConnection)
    }

    func testOfflineIsReadOnly() async {
        let row = template("Easy")
        let service = MockCoachTemplateService(templates: [row])
        let model = CoachTemplatesModel(service: service, cache: CoachTemplateCache(defaults: defaults()), coachID: { self.coach })
        await model.load()
        model.isOnline = false
        await model.delete(row)
        XCTAssertTrue(service.deletes.isEmpty)
        XCTAssertEqual(model.templates, [row])
    }

    // MARK: Editor

    private func coachEditor(templates: MockCoachTemplateService, stepsEnabled: Bool = true) -> CoachWorkoutEditorModel {
        CoachWorkoutEditorModel(
            athleteID: UUID(), athleteName: "Yoni",
            date: calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: .now))!,
            calendar: calendar, service: MockCoachWorkoutService(),
            outbox: CoachWorkoutOutbox(defaults: defaults()), coachID: { self.coach },
            stepsEnabled: stepsEnabled, templates: templates)
    }

    func testSaveAsTemplateUsesTheSummaryAsDefaultName() async throws {
        let templates = MockCoachTemplateService()
        let editor = coachEditor(templates: templates)
        editor.draft.kind = .tempo
        editor.draft.distanceText = "8"
        XCTAssertTrue(editor.offersSaveAsTemplate)
        editor.prepareTemplateName()
        XCTAssertEqual(editor.templateName, "Tempo run · 8 km")
        let saved = await editor.saveAsTemplate()
        XCTAssertEqual(saved?.name, "Tempo run · 8 km")
        let sent = try XCTUnwrap(templates.saves.first)
        XCTAssertEqual(sent.p_type, "tempo")
        XCTAssertEqual(sent.p_distance, 8)
        XCTAssertEqual(editor.templateMessage, CoachTemplateCopy.savedAsTemplate)
        XCTAssertFalse(editor.templateFailed)
        // Saving a template never saves the workout.
        XCTAssertFalse(editor.hasChanges && editor.isSaving)
    }

    func testSaveAsTemplateOfflineSaysItNeedsAConnection() async {
        let editor = coachEditor(templates: MockCoachTemplateService(failure: URLError(.notConnectedToInternet)))
        editor.prepareTemplateName()
        let saved = await editor.saveAsTemplate()
        XCTAssertNil(saved)
        XCTAssertTrue(editor.templateFailed)
        XCTAssertEqual(editor.templateMessage, CoachTemplateCopy.needsConnection)
    }

    func testSaveAsTemplateNeedsAValidDraft() async {
        let templates = MockCoachTemplateService()
        let editor = coachEditor(templates: templates)
        editor.draft.distanceText = "0"
        XCTAssertFalse(editor.canSaveAsTemplate)
        _ = await editor.saveAsTemplate()
        XCTAssertTrue(templates.saves.isEmpty)
    }

    func testNoTemplateMenuWithFlagOffOrForOwnPlan() {
        XCTAssertFalse(coachEditor(templates: MockCoachTemplateService(), stepsEnabled: false).offersSaveAsTemplate)
        let own = CoachWorkoutEditorModel(ownPlanFrom: .now, calendar: calendar, save: { _ in .saved })
        XCTAssertFalse(own.offersSaveAsTemplate)
    }

    func testTemplateEditModeSavesTheTemplateOnly() async throws {
        let original = template("Easy 5 km", distance: 5, duration: 30)
        let templates = MockCoachTemplateService(templates: [original])
        let editor = CoachWorkoutEditorModel(template: original, calendar: calendar, service: templates)
        XCTAssertTrue(editor.isTemplate)
        XCTAssertEqual(editor.title, CoachTemplateCopy.editTemplate)
        XCTAssertEqual(editor.noteLabel, AddSheetCopy.note)
        XCTAssertFalse(editor.offersSaveAsTemplate)
        XCTAssertFalse(editor.showsTodayWarning)
        XCTAssertFalse(editor.hasChanges)

        editor.templateName = "Easy 6 km"
        editor.draft.distanceText = "6"
        XCTAssertTrue(editor.hasChanges)
        let result = await editor.save()
        XCTAssertEqual(result, .saved)
        let sent = try XCTUnwrap(templates.saves.last)
        XCTAssertEqual(sent.p_id, original.id, "an edit updates the same template")
        XCTAssertEqual(sent.p_name, "Easy 6 km")
        XCTAssertEqual(sent.p_distance, 6)
        XCTAssertEqual(editor.savedTemplate?.name, "Easy 6 km")
    }

    func testTemplateEditModeNameRules() {
        let editor = CoachWorkoutEditorModel(template: template("Easy"), calendar: calendar, service: MockCoachTemplateService())
        editor.templateName = " "
        XCTAssertEqual(editor.errors[.name], CoachTemplateCopy.nameRange)
        XCTAssertFalse(editor.canSave)
        editor.templateName = "Easy"
        XCTAssertNil(editor.errors[.name])
        XCTAssertTrue(editor.canSave)
    }

    func testTemplateEditModeKeepsStepsAndNoteFromTheTemplate() async throws {
        var draft = CoachWorkoutDraft(date: .now)
        draft.kind = .intervals
        draft.steps = .starter(.intervals)
        draft.note = "Hold back on the first rep"
        let params = CoachTemplateSaveParams(id: UUID(), name: "Track", draft: draft, calendar: calendar)
        let saved = CoachWorkoutTemplate(id: params.p_id, name: "Track", type: params.p_type, distance: params.p_distance,
                                         duration: params.p_duration, pace: params.p_pace, notes: params.p_notes,
                                         workoutStructure: params.p_workout_structure)
        let editor = CoachWorkoutEditorModel(template: saved, calendar: calendar, service: MockCoachTemplateService())
        XCTAssertEqual(editor.draft.steps?.wireJSON, draft.steps?.wireJSON)
        XCTAssertEqual(editor.draft.note, "Hold back on the first rep")
        XCTAssertTrue(editor.showsSteps)
    }

    func testTemplateEditFailureKeepsTheEditorOpen() async {
        let original = template("Easy")
        let editor = CoachWorkoutEditorModel(template: original, calendar: calendar,
                                             service: MockCoachTemplateService(failure: URLError(.notConnectedToInternet)))
        editor.templateName = "Easy plus"
        let result = await editor.save()
        XCTAssertNil(result)
        XCTAssertEqual(editor.serverMessage, CoachTemplateCopy.needsConnection)
    }

    func testCopyMatchesSpec() {
        XCTAssertEqual(CoachTemplateCopy.emptyTitle, "No templates yet")
        XCTAssertEqual(CoachTemplateCopy.emptyBody, "Save any workout as a template from its ⋯ menu.")
        XCTAssertEqual(CoachTemplateCopy.offline, "Templates can be edited when you're online")
        XCTAssertEqual(CoachTemplateCopy.loadFailed, "Couldn't load templates. Try again")
        XCTAssertEqual(CoachTemplateCopy.editFooter,
                       "Changes apply to workouts you add from now on. Workouts already given to athletes don't change.")
        XCTAssertEqual(CoachTemplateCopy.deleteTitle("Easy 5 km"),
                       "Delete '\u{2068}Easy 5 km\u{2069}'? Workouts you already added stay as they are.")
        XCTAssertTrue(CoachTemplateFeatures.assignEnabled, "C8.11: the B8 Assign swipe opens B9")
    }
}
