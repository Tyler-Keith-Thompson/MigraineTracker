/// User info that holds no migraine, no receipt for one, or none of what else it was read as: a key
/// is missing, or its value doesn't decode as one.
public struct MalformedUserInfo: Error, Sendable, Hashable {}
