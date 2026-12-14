import SwiftUI
import Testing
@testable import Jambul

@MainActor
struct TabImageTests {
    /// The illustrations ship as separate files, not named images retained by the asset catalog.
    @Test(arguments: TabImage.Art.allCases)
    func eachLayerLoadsAtItsOriginalSize(_ art: TabImage.Art) throws {
        let size: CGSize = switch art {
        case .homeMorning, .homeDay, .homeSunset, .homeNight: CGSize(width: 352, height: 120)
        case .perched, .crouching, .hopping: CGSize(width: 64, height: 64)
        case .daybreak, .nightSky, .timerValley: CGSize(width: 340, height: 120)
        case .lakeshore: CGSize(width: 340, height: 72)
        case .ripple: CGSize(width: 40, height: 30)
        case .sleepingMoon, .wakingSun: CGSize(width: 96, height: 96)
        case .timerBalloon: CGSize(width: 44, height: 56)
        case .railBridge: CGSize(width: 240, height: 120)
        case .station: CGSize(width: 76, height: 52)
        case .train: CGSize(width: 46, height: 22)
        case .prayerDawn, .prayerDay, .prayerDusk, .prayerNight, .mosque: CGSize(width: 240, height: 66)
        }
        let bitmap = try #require(art.load())
        #expect(CGFloat(bitmap.width) == size.width * art.scale)
        #expect(CGFloat(bitmap.height) == size.height * art.scale)
        let renderer = ImageRenderer(content: TabImage(art))
        #expect(try #require(renderer.nsImage).size == size)
    }
}
