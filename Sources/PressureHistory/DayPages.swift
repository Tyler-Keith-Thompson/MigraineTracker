// Pages so that a read of years, or a compaction of them, neither holds the model actor for the
// whole of it nor builds the whole history in memory before anything is checked: each page is one
// call on the actor, so other work goes through between pages, and a cancelled caller stops at the
// next page. A day of hours rather than a count of rows: rows are filed by hour, so a page is one
// indexed range, and a day of the barometer at one reading a minute is at most 1,440 rows.
// Pages start at the next hour anything is filed in, found through the index, so years with
// nothing kept cost one lookup rather than a page a day.
/// Walks a range of hours a day at a time, skipping the hours nothing is filed in.
enum DayPages {
    /// How many hours a page spans.
    static let hoursPerPage = 24

    /// Calls `page` with each day of `hours` that something is filed in, oldest first, and returns
    /// what each call returned, in order.
    ///
    /// Each page starts at the first hour `firstFiledHour` finds from where the last page ended,
    /// and spans ``hoursPerPage`` hours, or to the range's end when that comes first.
    ///
    /// - Parameters:
    ///   - hours: The hours to visit, counted from 1970.
    ///   - firstFiledHour: The earliest hour in a range that something is filed in, or nil when
    ///     nothing is.
    ///   - page: The work of one page of hours.
    /// - Throws: `CancellationError` when the task is cancelled before a page, and whatever
    ///   `firstFiledHour` or `page` throws.
    static func visit<Page>(
        _ hours: ClosedRange<Int>,
        firstFiledHour: (ClosedRange<Int>) async throws -> Int?,
        page: (ClosedRange<Int>) async throws -> Page
    ) async throws -> [Page] {
        var pages: [Page] = []
        var next = try await firstFiledHour(hours)
        while let start = next {
            try Task.checkCancellation()
            let end = start.dayOfHoursEnd(within: hours)
            pages.append(try await page(start ... end))
            next = end < hours.upperBound ? try await firstFiledHour(end + 1 ... hours.upperBound) : nil
        }
        return pages
    }
}

extension Int {
    // The span is worked out with overflow reported: an hour at either end of Int's range (a
    // clamped date) is still a page.
    /// The last hour of the page starting at this hour: a day on, or the end of `hours` when that
    /// comes first.
    fileprivate func dayOfHoursEnd(within hours: ClosedRange<Int>) -> Int {
        let (span, overflow) = hours.upperBound.subtractingReportingOverflow(self)
        return !overflow && span < DayPages.hoursPerPage ? hours.upperBound : self + (DayPages.hoursPerPage - 1)
    }
}
