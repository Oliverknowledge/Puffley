import Foundation

/// Builds the shared action services over the **real default containers** —
/// the same SwiftData store files the app UI uses. Every App Intent calls this
/// so an action taken while the app is closed writes into exactly the storage
/// the app reads on next launch (contract §3, §6).
///
/// The three services share one `VapeSessionStore` and one `PuffStore` instance
/// so a puff logged through `PuffLoggingService` is stamped with the session
/// `SessionService` opened. Each container is opened once per `make()`; the
/// intent process is short-lived, so this is created and torn down per action.
public enum ActionServices {
    public static func make() throws -> (PuffLoggingService, SessionService, CravingActionService) {
        let puffStore = SwiftDataPuffStore(container: try SwiftDataPuffStore.makeDefaultContainer())
        let sessionStore = SwiftDataVapeSessionStore(container: try SwiftDataVapeSessionStore.makeDefaultContainer())
        let cravingStore = SwiftDataCravingStore(container: try SwiftDataCravingStore.makeDefaultContainer())

        let puffLogging = PuffLoggingService(puffStore: puffStore, sessionStore: sessionStore)
        let session = SessionService(sessionStore: sessionStore, puffStore: puffStore)
        let craving = CravingActionService(cravingStore: cravingStore)
        return (puffLogging, session, craving)
    }

    /// The last delay duration the user picked, in minutes, from the real
    /// craving store — used by the one-tap `ReportCravingIntent` so a reported
    /// craving matches the duration they last chose (rule 7). Falls back to the
    /// standard preset when nothing has been picked yet.
    public static func lastUsedDelayMinutes() throws -> Int {
        let cravingStore = SwiftDataCravingStore(container: try SwiftDataCravingStore.makeDefaultContainer())
        return (try cravingStore.lastUsedDuration())?.minutes ?? DelayDuration.standard.minutes
    }
}
