import Foundation
import SharingRecord
import SwiftUI
import Testing
import UIKit
@testable import SettingsFeature

// Each row is offered no height at all, less than any layout would leave it, so what is measured is the
// least it can be, in an iPhone SE's 335 points between the margins.
@MainActor
@Suite(.serialized)
struct SettingsRowHeightTests {
    enum Row: CaseIterable {
        case page
        case toggle
        case sharedItem

        @MainActor @ViewBuilder var view: some View {
            switch self {
            case .page: SettingsRow(.units, value: "inHg") {}
            case .toggle: SwitchRow(title: "Sync", isOn: true, identifier: "sync") {}
            case .sharedItem:
                SharedItemRow(
                    item: SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(timeIntervalSince1970: 0), json: Data("{}".utf8)),
                    time: "3:44 PM"
                ) {}
            }
        }
    }

    @Test(
        "No row of the settings gets less than 44 points of height, whatever the text size",
        arguments: Row.allCases,
        [DynamicTypeSize.xSmall, .small, .medium, .large, .xxxLarge]
    )
    func noRowGetsLessThan44Points(row: Row, textSize: DynamicTypeSize) {
        let sut = UIHostingController(rootView: row.view.dynamicTypeSize(textSize))

        let actual = sut.sizeThatFits(in: CGSize(width: 335, height: 0))

        #expect(actual.height >= 44)
    }
}
