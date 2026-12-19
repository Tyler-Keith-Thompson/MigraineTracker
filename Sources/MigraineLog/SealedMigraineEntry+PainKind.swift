import Foundation

// The kind's part of a sealed entry, apart from SealedMigraineEntry.swift as the triggers' is.
extension PainKind {
    // A byte per kind and per joint location, never reused; the name as its UTF-8 bytes, which
    // PainName holds to the slot's 64.
    /// The kind as a sealed entry lays it out: its code, the joint location's code, the name's
    /// length, and the name padded with zeros to its slot.
    var bytes: Data {
        let name = Data(nameBytes)
        return Data([code, location?.code ?? 0, UInt8(name.count)]) + name + Data(count: PainName.maximumByteCount - name.count)
    }

    /// The byte a sealed entry names the kind by.
    private var code: UInt8 {
        switch self {
        case .migraine: 1
        case .headache: 2
        case .jointPain: 3
        case .backPain: 4
        case .other: 5
        }
    }

    /// Where joint pain is, or nil for joint pain anywhere and every other kind.
    private var location: JointLocation? {
        guard case .jointPain(let location) = self else { return nil }
        return location
    }

    /// The name the person gave the kind as UTF-8, or none for a kind with a name of the app's.
    private var nameBytes: String.UTF8View {
        guard case .other(let name) = self else { return "".utf8 }
        return name.description.utf8
    }

    /// The kind a sealed entry's `code`, joint `location` code and `name` slot lay out.
    ///
    /// - Throws: ``MigraineLogError/damagedEntry`` for a code this version doesn't know, a location
    ///   on a kind other than joint pain, or a name slot that doesn't hold a name where one goes,
    ///   holds one where none does, or isn't padded with zeros.
    init(code: UInt8, location: UInt8, name slot: ArraySlice<UInt8>) throws(MigraineLogError) {
        let length = Int(slot[slot.startIndex])
        let name = slot.dropFirst().prefix(length)
        guard length <= PainName.maximumByteCount, slot.dropFirst(1 + length).allSatisfy({ $0 == 0 }) else {
            throw .damagedEntry
        }
        guard code == 3 || location == 0, code == 5 || length == 0 else { throw .damagedEntry }
        switch code {
        case 1: self = .migraine
        case 2: self = .headache
        case 3: self = .jointPain(try JointLocation(code: location))
        case 4: self = .backPain
        case 5:
            guard let text = String(bytes: name, encoding: .utf8), let name = try? PainName(text), name.description == text else {
                throw .damagedEntry
            }
            self = .other(name: name)
        default: throw .damagedEntry
        }
    }
}

extension JointLocation {
    /// The byte a sealed entry names the location by; 0 is none.
    fileprivate var code: UInt8 {
        switch self {
        case .hands: 1
        case .knees: 2
        case .hips: 3
        case .back: 4
        case .other: 5
        }
    }

    /// The location `code` names, or nil for 0.
    ///
    /// - Throws: ``MigraineLogError/damagedEntry`` for a code this version doesn't know.
    fileprivate init?(code: UInt8) throws(MigraineLogError) {
        switch code {
        case 0: return nil
        case 1: self = .hands
        case 2: self = .knees
        case 3: self = .hips
        case 4: self = .back
        case 5: self = .other
        default: throw .damagedEntry
        }
    }
}
