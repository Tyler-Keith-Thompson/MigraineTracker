import CloudKit
import Foundation

extension CloudRecord {
    /// The CloudKit record type every record of ours is.
    package static let recordType = "SealedRecord"

    /// The record `record` holds, or nil when it isn't one of ours or lacks a field.
    package init?(_ record: CKRecord) {
        guard record.recordType == Self.recordType,
              let layout = record["layout"] as? Int64,
              let keyIdentifier = record["keyIdentifier"] as? Data,
              let payload = record["payload"] as? Data
        else { return nil }
        self.init(name: record.recordID.recordName, layout: Int(layout), keyIdentifier: keyIdentifier, payload: payload)
    }

    /// The record as CloudKit holds it in `zone`, carrying `systemFields` (from a version iCloud
    /// holds) when there are some, so it goes in that version's place.
    ///
    /// - Parameters:
    ///   - zone: The zone it goes in.
    ///   - systemFields: The system fields of the version iCloud holds, as `CKRecord` encodes
    ///     them, or nil for a record iCloud holds no version of that this device knows.
    package func record(in zone: CKRecordZone.ID, systemFields: Data?) -> CKRecord {
        let record = systemFields.flatMap(Self.record(fromSystemFields:)) ?? CKRecord(
            recordType: Self.recordType,
            recordID: CKRecord.ID(recordName: name, zoneID: zone)
        )
        record["layout"] = Int64(layout)
        record["keyIdentifier"] = keyIdentifier
        record["payload"] = payload
        return record
    }

    /// The record `systemFields` describe, or nil when they don't decode to one of ours.
    private static func record(fromSystemFields systemFields: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: systemFields) else { return nil }
        unarchiver.requiresSecureCoding = true
        defer { unarchiver.finishDecoding() }
        guard let record = CKRecord(coder: unarchiver), record.recordType == recordType else { return nil }
        return record
    }
}
