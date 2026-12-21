import Foundation
import Testing
@testable import NanobotDesign

@Suite struct ThemeTests {
    @Test func presetsKeepTheValuesSavedOnDevices() {
        #expect(ThemePreset.allCases.map(\.rawValue) == ["default", "paper", "sunset"])
        #expect(ThemePreset.storageKey == "nanobot.themeStyle")
    }

    @Test func eachPresetComposesItsParts() {
        #expect(ThemePreset.default.theme == Theme(colors: .neutral, scene: nil, surfaces: .plain))
        #expect(ThemePreset.paper.theme == Theme(colors: .warm, scene: .paper, surfaces: .frosted))
        #expect(ThemePreset.sunset.theme == Theme(colors: .warm, scene: .sunset, surfaces: .frosted))
    }

    @MainActor
    @Test func theSceneSlowsWithoutJumping() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        let clock = SceneClock(now: start)
        #expect(clock.time(at: start.addingTimeInterval(10)) == 1_010)

        clock.setRate(0.5, at: start.addingTimeInterval(10))
        #expect(clock.time(at: start.addingTimeInterval(10)) == 1_010, "the picture stays where it was")
        #expect(clock.time(at: start.addingTimeInterval(20)) == 1_015, "then moves at half speed")

        clock.setRate(1, at: start.addingTimeInterval(20))
        #expect(clock.time(at: start.addingTimeInterval(22)) == 1_017)
    }
}
