import DesignSystem
import SwiftUI

/// The settings list: a row a page, parted by hairlines, each with where its setting stands, so the
/// list answers most questions without opening one.
struct SettingsRows: View {
    /// What each row shows of its page's setting now.
    let values: SettingsRowValues
    /// Pushes the page of the row tapped.
    let open: (SettingsPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(SettingsPage.allCases.enumerated()), id: \.element) { index, page in
                if index > 0 {
                    Hairline()
                }
                SettingsRow(page, value: values.value(of: page), spokenValue: values.spokenValue(of: page)) {
                    open(page)
                }
            }
        }
    }
}
