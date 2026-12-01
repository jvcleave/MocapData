import Foundation

public enum RigMotionArchiveCodec
{
    public static let version: UInt32 = 3
    public static let personSchemaVersion: UInt32 = 2
    private static let headerSize = 128
    static let personSize = (1 + RigMotionPerson.valueCount) * 4
    private static let magic: UInt32 = 0x434D5343

    public static func encode(_ archive: RigMotionArchive) throws -> Data
    {
        var data = Data()
        func append<T: FixedWidthInteger>(_ word: T)
        {
            withUnsafeBytes(of: word.littleEndian) { data.append(contentsOf: $0) }
        }
        let metadata = archive.metadata
        var nextOffset = headerSize + 8 * archive.count
        var offsets = [Int]()
        var capacity = MocapArchiveFormat.originalPeopleCapacity
        for frame in archive.frames
        {
            try Task.checkCancellation()
            offsets.append(nextOffset)
            switch frame.status
            {
                case let .available(people):
                    nextOffset += 28 + people.count * personSize
                    if people.count > capacity { capacity = MocapArchiveFormat.maximumPeoplePerFrame }
                case .failed: nextOffset += 32
            }
            guard nextOffset <= MocapArchiveFormat.maximumArchiveByteCount else { throw MocapArchiveCodecError.exceedsSizeLimit }
        }
        data.reserveCapacity(nextOffset)
        for word in [magic, version, UInt32(headerSize), 2] { append(word) }
        for id in [metadata.videoSourceID, metadata.encodedArtifactGeneration]
        { withUnsafeBytes(of: id.uuid) { data.append(contentsOf: $0) } }
        for word in [UInt32(metadata.encodedWidth), UInt32(metadata.encodedHeight), metadata.encodedFrameRate.bitPattern, UInt32(archive.count)] { append(word) }
        append(metadata.resizingModeIdentifier)
        append(metadata.frameRateConversionModeIdentifier)
        for word: UInt32 in [
            personSchemaVersion, metadata.modelCompatibilityVersion, MocapArchiveFormat.rigConventionVersion,
            UInt32(capacity), UInt32(archive.count), UInt32(archive.failedFrameCount)
        ] { append(word) }
        append(UInt64(headerSize))
        append(UInt64(headerSize + 8 * archive.count))
        append(UInt64(0))
        for offset in offsets { append(UInt64(offset)) }
        for frame in archive.frames
        {
            try Task.checkCancellation()
            append(UInt32(frame.videoFrameOrdinal))
            append(UInt64(frame.sourceFrameIndex))
            switch frame.status
            {
                case let .failed(code):
                    append(UInt32(1))
                    append(UInt32(0))
                    append(UInt64(4))
                    append(code.rawValue)
                case let .available(people):
                    append(UInt32(0))
                    append(UInt32(people.count))
                    append(UInt64(people.count * personSize))
                    for person in people
                    {
                        append(person.confidence.bitPattern)
                        let words = person.values.map { $0.bitPattern.littleEndian }
                        words.withUnsafeBytes { data.append(contentsOf: $0) }
                    }
            }
        }
        return data
    }

    public static func decode(_ data: Data) throws -> (archive: RigMotionArchive, version: UInt32)
    {
        let layout = try RigMotionArchiveLayout(data)
        var frames: [RigMotionFrame] = []
        frames.reserveCapacity(layout.count)
        for ordinal in 0 ..< layout.count
        {
            try Task.checkCancellation()
            frames.append(try layout.frame(ordinal))
        }
        let archive = try RigMotionArchive(metadata: layout.metadata, frames: frames)
        guard archive.failedFrameCount == layout.failedFrameCount
        else { throw MocapArchiveCodecError.invalidFrame("Invalid failure count") }
        return (archive, version)
    }
}
