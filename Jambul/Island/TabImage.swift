import ImageIO
import SwiftUI

/// Keep the decoded PNG in the view that draws it. The asset catalog kept a surface for each landscape
/// long after its tab closed. The inputs here stay the same across countdown ticks and animation frames.
struct TabImage: View {
    enum Art: String, CaseIterable {
        case homeMorning = "HomeMorning@2x", homeDay = "HomeDay@2x", homeSunset = "HomeSunset@2x", homeNight = "HomeNight@2x"
        case perched = "Perched@2x", crouching = "Crouching@2x", hopping = "Hopping@2x"
        case daybreak = "Daybreak@1x", nightSky = "NightSky@1x", lakeshore = "Lakeshore@2x", ripple = "Ripple@2x"
        case sleepingMoon = "SleepingMoon@2x", wakingSun = "WakingSun@2x"
        case timerValley = "TimerValley@2x", timerBalloon = "TimerBalloon@2x"
        case railBridge = "RailBridge@2x", station = "Station@2x", train = "Train@2x"
        case prayerDawn = "PrayerDawn@1x", prayerDay = "PrayerDay@1x", prayerDusk = "PrayerDusk@1x"
        case prayerNight = "PrayerNight@1x", mosque = "Mosque@2x"

        var scale: CGFloat { rawValue.hasSuffix("@2x") ? 2 : 1 }

        func load() -> CGImage? {
            guard let url = Bundle.main.url(forResource: rawValue, withExtension: "png"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
    }

    private let art: Art
    private var stretches = false

    nonisolated init(_ art: Art) {
        self.art = art
    }

    func resizable() -> Self {
        var copy = self
        copy.stretches = true
        return copy
    }

    var body: some View {
        if let bitmap = art.load() {
            let image = Image(decorative: bitmap, scale: art.scale)
            stretches ? image.resizable() : image
        }
    }
}
