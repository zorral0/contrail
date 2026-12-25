import ActivityKit
import BackgroundTasks
import FlightCore
import SwiftUI
import WidgetKit

/// The parts only a phone has: the Lock Screen, the Dynamic Island, widgets and checks while the app is closed.
@MainActor final class Phone {
    static let shared = Phone()
    private static let check = "local.contrail.phone.check"
    private weak var model: AppModel?
    private var showing: Activity<FlightActivity>? { Activity<FlightActivity>.activities.first }

    func start(_ m: AppModel) {
        model = m; m.changed = { [weak self] in self?.update() }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.check, using: .main) { t in MainActor.assumeIsolated { Phone.shared.background(t) } }
        update()
    }
    /// Passes the latest on to the widgets and the Lock Screen.
    func update() {
        guard let model else { return }
        let now = Date.now, own = model.flights.filter { !$0.isOver(now.addingTimeInterval(-2 * 3600)) }.sorted { $0.scheduledDeparture < $1.scheduledDeparture }.prefix(6).map(NextUp.init)
        if Shelf.write(Array(own)) { WidgetCenter.shared.reloadAllTimelines() }
        let on = own.first { $0.stage(now) != .arrived && $0.leaves.timeIntervalSince(now) < 8 * 3600 } ?? own.first { $0.id == showing?.attributes.id && now < $0.lands.addingTimeInterval(3600) }
        Task { await show(on, now) }
    }
    private func show(_ f: NextUp?, _ now: Date) async {
        for a in Activity<FlightActivity>.activities where a.attributes.id != f?.id { await a.end(nil, dismissalPolicy: .immediate) }
        guard let f else { return }
        // It may be some time before the next look, so it says when it stops being sure.
        let c = ActivityContent(state: FlightActivity.ContentState(flight: f), staleDate: f.stage(now) == .waiting ? f.takeoff.addingTimeInterval(1800) : f.lands.addingTimeInterval(1800), relevanceScore: 100)
        if let a = showing { if a.content.state != c.state { await a.update(c) } }
        else if ActivityAuthorizationInfo().areActivitiesEnabled, UIApplication.shared.applicationState != .background, f.stage(now) != .cancelled { _ = try? Activity.request(attributes: FlightActivity(id: f.id), content: c) }
    }

    // MARK: While the app is closed

    /// Asks iOS for a moment to look again. iOS decides when it comes.
    func plan() {
        guard let f = model?.next else { return }
        let r = BGAppRefreshTaskRequest(identifier: Self.check); r.earliestBeginDate = f.estimatedDeparture.timeIntervalSinceNow > 6 * 3600 ? .now + 2 * 3600 : .now + 900
        try? BGTaskScheduler.shared.submit(r)
    }
    private func background(_ t: BGTask) {
        plan(); let work = Task { await model?.look(); update(); t.setTaskCompleted(success: !Task.isCancelled) }
        t.expirationHandler = { work.cancel() }
    }
}
