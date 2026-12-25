/// One notification shown on the device at once: never pushed, as nothing leaves the device (charter
/// D5).
package struct LocalNotification: Hashable, Sendable {
    /// What tells it from the app's other notifications; a new one with the same identifier replaces
    /// it.
    package let identifier: String
    /// The notification's title.
    package let title: String
    /// The notification's text.
    package let body: String
    /// The category whose actions it offers, such as Yes and No, or `nil` for none.
    package let categoryIdentifier: String?
    /// What the app reads back when the person answers it, such as which question it asked.
    package let userInfo: [String: String]

    /// The notification `identifier` of `title` over `body`, offering the actions of the category
    /// `categoryIdentifier` (none unless given) and carrying `userInfo` (nothing unless given).
    package init(identifier: String, title: String, body: String, categoryIdentifier: String? = nil, userInfo: [String: String] = [:]) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.categoryIdentifier = categoryIdentifier
        self.userInfo = userInfo
    }
}
