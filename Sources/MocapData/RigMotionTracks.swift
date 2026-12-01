import CryptoKit
import Foundation

public struct RigMotionTrack: Equatable, Sendable
{
    public let id: UInt64
    public let matchedDetection: Bool

    public init(id: UInt64, matchedDetection: Bool)
    {
        self.id = id
        self.matchedDetection = matchedDetection
    }
}

/// Track entries follow the frame ordinals and person order of a v3 pose archive.
public struct RigMotionTracks: Equatable, Sendable
{
    public static let fileName = "tracks.bin"
    private static let magic: UInt32 = 0x52544D43
    private static let version: UInt32 = 1
    private static let headerSize = 60
    private static let trackSize = 9

    public let captureID: UUID
    public let frames: [[RigMotionTrack]]

    public init(captureID: UUID, frames: [[RigMotionTrack]], poses: RigMotionArchive) throws
    {
        guard frames.count == poses.count
        else { throw MocapArchiveCodecError.invalidHeader("Track frame count differs from the pose archive") }
        for (tracks, poseFrame) in zip(frames, poses.frames)
        {
            try Task.checkCancellation()
            let personCount: Int
            switch poseFrame.status
            {
                case let .available(people): personCount = people.count
                case .failed: personCount = 0
            }
            guard tracks.count == personCount, Set(tracks.map(\.id)).count == tracks.count
            else { throw MocapArchiveCodecError.invalidFrame("Track entries must match distinct people at ordinal \(poseFrame.videoFrameOrdinal)") }
        }
        self.captureID = captureID
        self.frames = frames
    }

    /// Maximum file size for the given pose frame count, or zero for an unsupported count.
    public static func maximumByteCount(frameCount: Int) -> Int
    {
        guard (1 ... MocapArchiveFormat.maximumFrameCount).contains(frameCount) else { return 0 }
        return headerSize + frameCount * (1 + MocapArchiveFormat.maximumPeoplePerFrame * trackSize)
    }

    /// `poseData` is the v3 payload paired with the poses used to construct these tracks.
    public func encode(poseData: Data) throws -> Data
    {
        var data = Data()
        func append<T: FixedWidthInteger>(_ word: T)
        {
            withUnsafeBytes(of: word.littleEndian) { data.append(contentsOf: $0) }
        }
        append(Self.magic)
        append(Self.version)
        withUnsafeBytes(of: captureID.uuid) { data.append(contentsOf: $0) }
        data.append(contentsOf: SHA256.hash(data: poseData))
        append(UInt32(frames.count))
        for tracks in frames
        {
            try Task.checkCancellation()
            append(UInt8(tracks.count))
            for track in tracks
            {
                append(track.id)
                data.append(track.matchedDetection ? 1 : 0)
            }
        }
        return data
    }

    /// `poses` is the decoded v3 payload in `poseData`.
    public static func decode(_ data: Data, poseData: Data, poses: RigMotionArchive) throws -> Self
    {
        guard data.count <= maximumByteCount(frameCount: poses.count)
        else { throw MocapArchiveCodecError.exceedsSizeLimit }
        guard data.count >= headerSize + poses.count
        else { throw MocapArchiveCodecError.truncated }
        return try data.withUnsafeBytes
        { bytes in
            let storedMagic = UInt32(littleEndian: bytes.loadUnaligned(as: UInt32.self))
            let storedVersion = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
            let frameCount = Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 56, as: UInt32.self)))
            guard storedMagic == magic, storedVersion == version, frameCount == poses.count
            else { throw MocapArchiveCodecError.invalidHeader("Unsupported track companion or frame count") }
            guard bytes[24 ..< 56].elementsEqual(SHA256.hash(data: poseData))
            else { throw MocapArchiveCodecError.invalidHeader("Track companion belongs to another pose archive") }

            var frames: [[RigMotionTrack]] = []
            frames.reserveCapacity(frameCount)
            var offset = headerSize
            for _ in 0 ..< frameCount
            {
                try Task.checkCancellation()
                guard offset < bytes.count else { throw MocapArchiveCodecError.truncated }
                let trackCount = Int(bytes[offset])
                offset += 1
                guard trackCount <= MocapArchiveFormat.maximumPeoplePerFrame,
                      trackCount * trackSize <= bytes.count - offset
                else { throw MocapArchiveCodecError.invalidFrame("Invalid track count") }

                var tracks: [RigMotionTrack] = []
                for _ in 0 ..< trackCount
                {
                    let id = UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
                    let matchedDetection = bytes[offset + 8]
                    guard matchedDetection <= 1
                    else { throw MocapArchiveCodecError.invalidFrame("Invalid track detection match") }
                    tracks.append(RigMotionTrack(id: id, matchedDetection: matchedDetection == 1))
                    offset += trackSize
                }
                frames.append(tracks)
            }
            guard offset == bytes.count
            else { throw MocapArchiveCodecError.invalidFrame("Unexpected data after the track entries") }
            let captureID = UUID(uuid: bytes.loadUnaligned(fromByteOffset: 8, as: uuid_t.self))
            return try RigMotionTracks(captureID: captureID, frames: frames, poses: poses)
        }
    }
}
