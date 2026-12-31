import Foundation
import Testing
@testable import Decant

@Suite("Rating pop-up")
struct RatingAskTests {
    @Test func asksAfterThreeSavesThenWaits() throws {
        let name = "rating-ask-\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        RatingAsk.countSave(store); RatingAsk.countSave(store)
        #expect(!RatingAsk.take(store, now: start))
        RatingAsk.countSave(store)
        #expect(RatingAsk.take(store, now: start))
        #expect(!RatingAsk.take(store, now: start.addingTimeInterval(119 * 86_400)))
        #expect(RatingAsk.take(store, now: start.addingTimeInterval(120 * 86_400)))
    }
}
