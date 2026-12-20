import DesignSystem
import SwiftUI
import Testing
import UIKit

@Suite
struct DeviceNameTests {
    @Test func anIPadIsNamedIPad() {
        let expected = "iPad"

        let actual = UIUserInterfaceIdiom.pad.deviceName

        #expect(actual == expected)
    }

    @Test(arguments: [UIUserInterfaceIdiom.phone, .unspecified, .tv, .carPlay, .mac, .vision])
    func anyOtherDeviceIsNamedIPhone(idiom: UIUserInterfaceIdiom) {
        let expected = "iPhone"

        let actual = idiom.deviceName

        #expect(actual == expected)
    }

    @Test func theEnvironmentNamesAnIPhoneUntilTheAppSetsIt() {
        let expected = "iPhone"

        let actual = EnvironmentValues().deviceName

        #expect(actual == expected)
    }
}
