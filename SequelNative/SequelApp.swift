import BackgroundTasks
import SwiftUI

@MainActor enum AppSession {
  static let store = Workspace(
    archive: Archive(folder: URL.applicationSupportDirectory.appending(path: "Conversations")))
  static let identifier = "app.sequel.nativechat.jobs"
  static func refresh(_ items: [Schedule]) {
    #if !SWIFT_PACKAGE
      let scheduler = BGTaskScheduler.shared
      scheduler.cancel(taskRequestWithIdentifier: identifier)
      guard !UserDefaults.standard.bool(forKey: "lockApp") else { return }
      var dates = items.filter { $0.active && $0.auto }.map(\.due)
      if DeviceSync.shared.enabled { dates.append(Date().addingTimeInterval(15 * 60)) }
      guard let next = dates.min() else { return }
      let request = BGAppRefreshTaskRequest(identifier: identifier)
      request.earliestBeginDate = max(Date().addingTimeInterval(60), next)
      try? scheduler.submit(request)
    #endif
  }
  static func run() async {
    guard UIApplication.shared.isProtectedDataAvailable,
      !UserDefaults.standard.bool(forKey: "lockApp")
    else { return }
    guard store.storageIssue == nil else { return }
    await ScheduleRunner.shared.check(store)
    await DeviceSync.shared.run(store, once: true)
    refresh(store.library.tasks)
  }
}

@main struct SequelApp: App {
  var body: some Scene {
    WindowGroup { ContentView() }
      #if !SWIFT_PACKAGE
        .backgroundTask(.appRefresh(AppSession.identifier)) { await AppSession.run() }
      #endif
  }
}
