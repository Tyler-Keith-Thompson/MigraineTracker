import DesignSystem
import Foundation
import Testing

@Suite
struct ColorTokenTests {
    // WCAG 2.2's relative luminance of an sRGB color written 0xRRGGBB.
    static func luminance(_ hex: UInt32) -> Double {
        func linear(_ channel: UInt32) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear((hex >> 16) & 0xFF) + 0.7152 * linear((hex >> 8) & 0xFF) + 0.0722 * linear(hex & 0xFF)
    }

    // WCAG 2.2's contrast ratio of two colors, from 1 to 21.
    static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        let lighter = max(luminance(first), luminance(second))
        let darker = min(luminance(first), luminance(second))
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// A color drawn on a background, and the least contrast WCAG AA asks of it.
    struct Pairing: CustomTestStringConvertible, Sendable {
        let name: String
        let foreground: ColorToken
        let background: ColorToken
        let minimum: Double
        var testDescription: String { name }
    }

    static let text = 4.5
    static let graphic = 3.0

    static let pairings: [Pairing] = [
        Pairing(name: "ink on surface", foreground: .ink, background: .surface, minimum: text),
        Pairing(name: "ink on raised", foreground: .ink, background: .raised, minimum: text),
        Pairing(name: "ink on front tint", foreground: .ink, background: .frontTint, minimum: text),
        Pairing(name: "ink muted on surface", foreground: .inkMuted, background: .surface, minimum: text),
        Pairing(name: "ink muted on raised", foreground: .inkMuted, background: .raised, minimum: text),
        Pairing(name: "ink muted on front tint", foreground: .inkMuted, background: .frontTint, minimum: text),
        Pairing(name: "front on surface", foreground: .front, background: .surface, minimum: text),
        Pairing(name: "front on raised", foreground: .front, background: .raised, minimum: text),
        Pairing(name: "front on front tint", foreground: .front, background: .frontTint, minimum: text),
        Pairing(name: "on front on front", foreground: .onFront, background: .front, minimum: text),
        Pairing(name: "signal on surface", foreground: .signal, background: .surface, minimum: text),
        Pairing(name: "signal on raised", foreground: .signal, background: .raised, minimum: text),
        Pairing(name: "signal on signal tint", foreground: .signal, background: .signalTint, minimum: text),
        Pairing(name: "amber on surface", foreground: .amber, background: .surface, minimum: text),
        Pairing(name: "amber on raised", foreground: .amber, background: .raised, minimum: text),
        Pairing(name: "amber on amber tint", foreground: .amber, background: .amberTint, minimum: text),
        Pairing(name: "front line on the forecast span", foreground: .front, background: .chartForecastSpan, minimum: graphic),
        Pairing(name: "ink muted on the forecast span", foreground: .inkMuted, background: .chartForecastSpan, minimum: text),
        Pairing(name: "signal mark on the forecast span", foreground: .signal, background: .chartForecastSpan, minimum: graphic),
        Pairing(name: "barometer line on surface", foreground: .chartBarometer, background: .surface, minimum: graphic),
        Pairing(name: "barometer line on raised", foreground: .chartBarometer, background: .raised, minimum: graphic),
        Pairing(name: "barometer line on front tint", foreground: .chartBarometer, background: .frontTint, minimum: graphic),
        Pairing(name: "barometer line on the forecast span", foreground: .chartBarometer, background: .chartForecastSpan, minimum: graphic),
        Pairing(name: "temperature line on surface", foreground: .chartTemperature, background: .surface, minimum: graphic),
        Pairing(name: "temperature line on raised", foreground: .chartTemperature, background: .raised, minimum: graphic),
        Pairing(name: "temperature line on front tint", foreground: .chartTemperature, background: .frontTint, minimum: graphic),
        Pairing(name: "temperature line on the forecast span", foreground: .chartTemperature, background: .chartForecastSpan, minimum: graphic),
        Pairing(name: "humidity line on surface", foreground: .chartHumidity, background: .surface, minimum: graphic),
        Pairing(name: "humidity line on raised", foreground: .chartHumidity, background: .raised, minimum: graphic),
        Pairing(name: "humidity line on front tint", foreground: .chartHumidity, background: .frontTint, minimum: graphic),
        Pairing(name: "humidity line on the forecast span", foreground: .chartHumidity, background: .chartForecastSpan, minimum: graphic),
        Pairing(name: "air quality line on surface", foreground: .chartAirQuality, background: .surface, minimum: graphic),
        Pairing(name: "air quality line on raised", foreground: .chartAirQuality, background: .raised, minimum: graphic),
        Pairing(name: "air quality line on front tint", foreground: .chartAirQuality, background: .frontTint, minimum: graphic),
        Pairing(name: "air quality line on the forecast span", foreground: .chartAirQuality, background: .chartForecastSpan, minimum: graphic),
        Pairing(name: "sleep bar on surface", foreground: .chartSleep, background: .surface, minimum: graphic),
        Pairing(name: "sleep bar on raised", foreground: .chartSleep, background: .raised, minimum: graphic),
        Pairing(name: "sleep bar on front tint", foreground: .chartSleep, background: .frontTint, minimum: graphic),
        Pairing(name: "sleep bar on the forecast span", foreground: .chartSleep, background: .chartForecastSpan, minimum: graphic),
        Pairing(name: "heart rate variability level on surface", foreground: .chartHeartRateVariability, background: .surface, minimum: graphic),
        Pairing(name: "heart rate variability level on raised", foreground: .chartHeartRateVariability, background: .raised, minimum: graphic),
        Pairing(name: "heart rate variability level on front tint", foreground: .chartHeartRateVariability, background: .frontTint, minimum: graphic),
        Pairing(
            name: "heart rate variability level on the forecast span",
            foreground: .chartHeartRateVariability, background: .chartForecastSpan, minimum: graphic
        ),
        Pairing(name: "headache mark on surface", foreground: .chartMarkerHeadache, background: .surface, minimum: text),
        Pairing(name: "joint pain mark on surface", foreground: .chartMarkerJointPain, background: .surface, minimum: text),
        Pairing(name: "back pain mark on surface", foreground: .chartMarkerBackPain, background: .surface, minimum: text),
        Pairing(name: "other pain mark on surface", foreground: .chartMarkerOther, background: .surface, minimum: text),
        Pairing(name: "headache mark on raised", foreground: .chartMarkerHeadache, background: .raised, minimum: text),
        Pairing(name: "joint pain mark on raised", foreground: .chartMarkerJointPain, background: .raised, minimum: text),
        Pairing(name: "back pain mark on raised", foreground: .chartMarkerBackPain, background: .raised, minimum: text),
        Pairing(name: "other pain mark on raised", foreground: .chartMarkerOther, background: .raised, minimum: text)
    ]

    @Test(arguments: pairings)
    func everyPairingPassesWCAGAAInLightMode(pairing: Pairing) {
        let actual = Self.contrast(pairing.foreground.light, pairing.background.light)

        #expect(actual >= pairing.minimum)
    }

    @Test(arguments: pairings)
    func everyPairingPassesWCAGAAInDarkMode(pairing: Pairing) {
        let actual = Self.contrast(pairing.foreground.dark, pairing.background.dark)

        #expect(actual >= pairing.minimum)
    }

    // Hand-worked: WCAG's own extremes, and a pairing worked out by hand from the formula.
    @Test func blackOnWhiteIs21To1() {
        let expected = 21.0

        let actual = Self.contrast(0x000000, 0xFFFFFF)

        #expect(abs(actual - expected) < 0.0001)
    }

    @Test func aColorOnItselfIs1To1() {
        let expected = 1.0

        let actual = Self.contrast(0x1F5FA8, 0x1F5FA8)

        #expect(abs(actual - expected) < 0.0001)
    }

    @Test func middleGreyOnWhiteIsAbout4Point5To1() {
        // 0x777777: each channel 119/255 = 0.4667, linear ((0.4667 + 0.055) / 1.055)^2.4 = 0.1845,
        // so (1.05) / (0.1845 + 0.05) = 4.48.
        let expected = 4.48

        let actual = Self.contrast(0x777777, 0xFFFFFF)

        #expect(abs(actual - expected) < 0.01)
    }
}
