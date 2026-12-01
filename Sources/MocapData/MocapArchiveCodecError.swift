import Foundation

public enum MocapArchiveCodecError: LocalizedError, Equatable, Sendable
{
    case invalidHeader(String)
    case invalidMetadata(String)
    case invalidFrame(String)
    case invalidPerson(String)
    case truncated
    case exceedsSizeLimit

    public var errorDescription: String?
    {
        switch self
        {
            case let .invalidHeader(description):
                return "Invalid motion archive header: \(description)."
            case let .invalidMetadata(description):
                return "Invalid motion archive metadata: \(description)."
            case let .invalidFrame(description):
                return "Invalid motion archive frame: \(description)."
            case let .invalidPerson(description):
                return "Invalid motion archive person: \(description)."
            case .truncated:
                return "The motion archive is truncated."
            case .exceedsSizeLimit:
                return "The motion archive exceeds its size limit."
        }
    }
}
