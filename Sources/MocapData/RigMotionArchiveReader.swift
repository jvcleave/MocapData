import Foundation

/// Validates the entire index and payload once. Keeps the original bytes for random access.
public struct RigMotionArchiveReader: Sendable
{
    private let layout: RigMotionArchiveLayout
    public var metadata: MocapArchiveMetadata { layout.metadata }
    public var version: UInt32 { RigMotionArchiveCodec.version }
    public var count: Int { layout.count }
    public var failedFrameCount: Int { layout.failedFrameCount }

    public init(_ data: Data) throws
    {
        let layout = try RigMotionArchiveLayout(data)
        var previousSourceIndex = 0
        var failures = 0
        for ordinal in 0 ..< layout.count
        {
            try Task.checkCancellation()
            let frame = try layout.frame(ordinal)
            guard frame.sourceFrameIndex >= previousSourceIndex else { throw MocapArchiveCodecError.invalidFrame("Invalid source frame order") }
            previousSourceIndex = frame.sourceFrameIndex
            if case .failed = frame.status { failures += 1 }
        }
        guard failures == layout.failedFrameCount else { throw MocapArchiveCodecError.invalidFrame("Invalid failure count") }
        self.layout = layout
    }

    public func frame(at ordinal: Int) throws -> RigMotionFrame { try layout.frame(ordinal) }
}

struct RigMotionArchiveLayout: Sendable
{
    let data: Data
    let metadata: MocapArchiveMetadata
    let count: Int
    let failedFrameCount: Int
    let peopleCapacity: Int

    init(_ data: Data) throws
    {
        guard data.count >= 128 else { throw MocapArchiveCodecError.truncated }
        guard data.count <= MocapArchiveFormat.maximumArchiveByteCount else { throw MocapArchiveCodecError.exceedsSizeLimit }
        self.data = data
        (metadata, count, failedFrameCount, peopleCapacity) = try data.withUnsafeBytes
        { bytes in
            func u32(_ offset: Int) -> UInt32 { UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
            func u64(_ offset: Int) -> UInt64 { UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self)) }
            let capacity = Int(u32(92))
            guard u32(0) == 0x434D5343, u32(4) == RigMotionArchiveCodec.version,
                  u32(8) == 128, u32(12) == 2,
                  u32(80) == RigMotionArchiveCodec.personSchemaVersion,
                  capacity == MocapArchiveFormat.originalPeopleCapacity || capacity == MocapArchiveFormat.maximumPeoplePerFrame,
                  u64(104) == 128, u64(120) == 0
            else { throw MocapArchiveCodecError.invalidHeader("Unsupported rig motion version or schema") }
            let count = Int(u32(60))
            let start = 128 + 8 * count
            guard (1 ... MocapArchiveFormat.maximumFrameCount).contains(count), u32(96) == count, u32(100) <= count,
                  start + 28 * count <= bytes.count, u64(112) == UInt64(start), u64(128) == UInt64(start)
            else { throw MocapArchiveCodecError.invalidHeader("Invalid frame index") }
            guard u32(88) == MocapArchiveFormat.rigConventionVersion
            else { throw MocapArchiveCodecError.invalidMetadata("Unsupported rig motion metadata") }
            let metadata = MocapArchiveMetadata(
                videoSourceID: UUID(uuid: bytes.loadUnaligned(fromByteOffset: 16, as: uuid_t.self)),
                encodedArtifactGeneration: UUID(uuid: bytes.loadUnaligned(fromByteOffset: 32, as: uuid_t.self)),
                encodedWidth: Int(u32(48)), encodedHeight: Int(u32(52)), encodedFrameRate: Float(bitPattern: u32(56)),
                resizingModeIdentifier: u64(64), frameRateConversionModeIdentifier: u64(72),
                modelCompatibilityVersion: u32(84)
            )
            try metadata.validate()
            return (metadata, count, Int(u32(100)), capacity)
        }
    }

    func frame(_ ordinal: Int) throws -> RigMotionFrame
    {
        guard (0 ..< count).contains(ordinal) else { throw MocapArchiveCodecError.invalidFrame("Frame ordinal outside the archive") }
        return try data.withUnsafeBytes
        { bytes in
            func u32(_ offset: Int) -> UInt32 { UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
            func u64(_ offset: Int) -> UInt64 { UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self)) }
            let next = ordinal + 1 < count ? u64(128 + 8 * (ordinal + 1)) : UInt64(bytes.count)
            let first = u64(128 + 8 * ordinal)
            guard first >= UInt64(128 + count * 8), next <= UInt64(bytes.count), next >= first, next - first >= 28
            else { throw MocapArchiveCodecError.invalidFrame("Invalid frame offsets") }
            let offset = Int(first)
            let size = u64(offset + 20)
            guard size == next - first - 28, u32(offset) == ordinal, let source = Int(exactly: u64(offset + 4))
            else { throw MocapArchiveCodecError.invalidFrame("Invalid frame size or ordinal") }
            let peopleCount = Int(u32(offset + 16))
            let status: RigMotionFrame.Status
            switch u32(offset + 12)
            {
                case 0:
                    let stride = RigMotionArchiveCodec.personSize
                    guard peopleCount <= peopleCapacity, size == UInt64(peopleCount * stride)
                    else { throw MocapArchiveCodecError.invalidFrame("Invalid person count or payload") }
                    var people: [RigMotionPerson] = []
                    for index in 0 ..< peopleCount
                    {
                        let start = offset + 28 + index * stride
                        func scalar(_ word: Int) -> Float { Float(bitPattern: u32(start + 4 * word)) }
                        let person = try RigMotionPerson(
                            confidence: scalar(0), values: (1 ... RigMotionPerson.valueCount).map(scalar)
                        )
                        people.append(person)
                    }
                    status = .available(people)
                case 1:
                    guard peopleCount == 0, size == 4, let code = MocapFrameFailureCode(rawValue: u32(offset + 28))
                    else { throw MocapArchiveCodecError.invalidFrame("Invalid failure record") }
                    status = .failed(code)
                default: throw MocapArchiveCodecError.invalidFrame("Unknown frame status")
            }
            return RigMotionFrame(videoFrameOrdinal: ordinal, sourceFrameIndex: source, status: status)
        }
    }
}
