import AppKit
import SwiftUI
import Testing
@testable import Jambul

@MainActor
struct IllustratedTabTests {
    private func render(_ view: some View) throws -> NSBitmapImageRep {
        let image = ImageRenderer(content: view.environment(\.colorScheme, .dark).background(.black))
        image.scale = 2
        return NSBitmapImageRep(cgImage: try #require(image.cgImage))
    }

    @Test func theSailStaysVisibleAtBothEndsOfTheTide() throws {
        func sailTop(_ fraction: Double) throws -> Int {
            let bitmap = try render(UsageTide(fraction: fraction, tint: .cyan, shown: true))
            // Follow the cream sail, not the water or the white hull.
            return try #require((0..<bitmap.pixelsHigh).first { y in
                guard let c = bitmap.colorAt(x: 37, y: y)?.usingColorSpace(.sRGB) else { return false }
                return c.redComponent > 0.9 && c.greenComponent > 0.8 && c.blueComponent < 0.9
            })
        }
        let low = try sailTop(0), middle = try sailTop(0.5), high = try sailTop(1)
        #expect(high > 0 && high < middle && middle < low)
        #expect(abs(high + low - 2 * middle) <= 1)
    }

    @Test func onlyAWaitingTowerHasAnOuterSignal() throws {
        func signalPixels(_ waiting: Bool) throws -> Int {
            let bitmap = try render(SessionTower(waiting: waiting))
            return (0..<bitmap.pixelsWide).count { x in
                guard let c = bitmap.colorAt(x: x, y: 26)?.usingColorSpace(.sRGB) else { return false }
                return c.redComponent > 0.6 && c.greenComponent > 0.6
            }
        }
        let working = try signalPixels(false)
        #expect(working > 0)
        #expect(try signalPixels(true) > working)
    }

    @Test func theVolcanoFollowsSystemHeatNotTheTemperatureReading() throws {
        func summit(_ heat: SystemActivity.Heat, celsius: Double) throws -> NSColor {
            let system = SystemActivity(activities: ActivityCenter(), readTicks: { nil })
            system.warns = false
            system.update(heat: heat)
            let bitmap = try render(SystemTab(activity: system, snapshot: SystemSnapshot(temperature: celsius))
                .frame(width: 408, height: 88).environment(\.islandIsVisible, false))
            return try #require(bitmap.colorAt(x: 94, y: 24)?.usingColorSpace(.sRGB))
        }
        let normal = try summit(.nominal, celsius: 90)
        let hot = try summit(.serious, celsius: 60)
        #expect(normal.blueComponent > normal.redComponent)
        #expect(hot.redComponent > hot.blueComponent)
    }

    @Test(arguments: [SystemMeter.Style.memory, .cpu, .disk])
    func gaugesFillWithTheReportedFraction(style: SystemMeter.Style) throws {
        func litPixels(_ fraction: Double?) throws -> Int {
            let bitmap = try render(SystemMeter(style: style, fraction: fraction).foregroundStyle(.mint))
            var count = 0
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
                    guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if c.greenComponent > 0.6 && c.redComponent < 0.5 { count += 1 }
                }
            }
            return count
        }
        #expect(try litPixels(nil) == 0)
        #expect(try litPixels(0) == 0)
        let half = try litPixels(0.5), full = try litPixels(1)
        #expect(half > 0 && full > half)
    }
}
