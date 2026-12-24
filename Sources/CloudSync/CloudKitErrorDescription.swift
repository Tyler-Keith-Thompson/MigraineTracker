import CloudKit
import Foundation

// The same file is in KeySharing (CloudKitErrorDescription.swift there): the two modules share no
// CloudKit code, and a module of its own for these few dozen lines would couple them for less
// than the copy costs. Change both together.
//
// Only codes, names, domains and counts: a CKError's userInfo and localized description can name
// a record, a zone or the server's own words about the request, which stay out of every log line.
/// What a log line may say of an error CloudKit threw: its code and name, a partial failure's
/// items' codes counted, or another error's domain and code, and nothing else.
package struct CloudKitErrorDescription: CustomStringConvertible, Sendable, Hashable {
    /// The most kinds of item error a partial failure's description lists; the rest are counted.
    package static let itemCodesListed = 3

    package let description: String

    /// The description of `error`: "CKError 15 serverRejectedRequest", "CKError 2 partialFailure:
    /// 3x CKError 22 batchRequestFailed, 1x CKError 14 serverRecordChanged", or
    /// "NSCocoaErrorDomain 4" for an error that isn't a CKError.
    package init(_ error: any Error) {
        guard let error = error as? CKError else {
            description = Self.domainAndCode(of: error)
            return
        }
        let code = Self.codeAndName(of: error.code)
        guard error.code == .partialFailure, let items = error.partialErrorsByItemID, !items.isEmpty else {
            description = code
            return
        }
        description = "\(code): \(Self.counted(Array(items.values)))"
    }

    /// The description of the errors of a request's items, each kind counted: "3x CKError 22
    /// batchRequestFailed, 1x CKError 14 serverRecordChanged"; "no errors" for none.
    package init(items errors: [any Error]) {
        description = errors.isEmpty ? "no errors" : Self.counted(errors)
    }

    /// Each kind of error in `errors` with how many there are, the most first (then by name), the
    /// first ``itemCodesListed`` alone and how many more kinds there are.
    private static func counted(_ errors: [any Error]) -> String {
        let counts = Dictionary(errors.map { (item(of: $0), 1) }, uniquingKeysWith: +)
        let kinds = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        let listed = kinds.prefix(itemCodesListed).map { "\($0.value)x \($0.key)" }
        let others = kinds.count - listed.count
        return (listed + (others > 0 ? ["\(others) more"] : [])).joined(separator: ", ")
    }

    /// An item's error: its code and name, or its domain and code.
    private static func item(of error: any Error) -> String {
        (error as? CKError).map { codeAndName(of: $0.code) } ?? domainAndCode(of: error)
    }

    private static func codeAndName(of code: CKError.Code) -> String {
        "CKError \(code.rawValue) \(names[code.rawValue] ?? "unknown")"
    }

    private static func domainAndCode(of error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    // By raw value rather than a switch over the cases, so a code an SDK adds, or one only a newer
    // system has, reads as "unknown" with its number instead of needing an availability check.
    /// CKError.Code's case names, which Swift can't print for an imported enum.
    private static let names: [Int: String] = [
        1: "internalError", 2: "partialFailure", 3: "networkUnavailable", 4: "networkFailure",
        5: "badContainer", 6: "serviceUnavailable", 7: "requestRateLimited", 8: "missingEntitlement",
        9: "notAuthenticated", 10: "permissionFailure", 11: "unknownItem", 12: "invalidArguments",
        13: "resultsTruncated", 14: "serverRecordChanged", 15: "serverRejectedRequest",
        16: "assetFileNotFound", 17: "assetFileModified", 18: "incompatibleVersion",
        19: "constraintViolation", 20: "operationCancelled", 21: "changeTokenExpired",
        22: "batchRequestFailed", 23: "zoneBusy", 24: "badDatabase", 25: "quotaExceeded",
        26: "zoneNotFound", 27: "limitExceeded", 28: "userDeletedZone", 29: "tooManyParticipants",
        30: "alreadyShared", 31: "referenceViolation", 32: "managedAccountRestricted",
        33: "participantMayNeedVerification", 34: "serverResponseLost", 35: "assetNotAvailable",
        36: "accountTemporarilyUnavailable", 37: "participantAlreadyInvited"
    ]
}
