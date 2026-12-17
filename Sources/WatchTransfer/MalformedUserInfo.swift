/// User info that holds no migraine, or no receipt for one: a key is missing, or its value doesn't
/// decode as one.
public struct MalformedUserInfo: Error, Sendable, Hashable {}
