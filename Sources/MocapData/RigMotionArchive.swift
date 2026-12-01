import Foundation
import simd

/// One detected pose on a 24-joint rig.
public struct RigMotionPerson: Equatable, Sendable
{
    public static let jointCount = 24
    public static let valueCount = jointCount * 9 + 3 + 3
    public let confidence: Float
    public let values: [Float]

    public init(confidence: Float, values: [Float]) throws
    {
        guard confidence.isFinite, (0 ... 1).contains(confidence),
              values.count == Self.valueCount, values.allSatisfy(\.isFinite)
        else { throw MocapArchiveCodecError.invalidPerson("Invalid rig motion or confidence") }
        for start in stride(from: 0, to: 216, by: 9)
        {
            let rotation = simd_float3x3(rows: (0 ..< 3).map
            { row in
                let index = start + row * 3
                return SIMD3(values[index], values[index + 1], values[index + 2])
            })
            let basis = rotation.transpose * rotation
            guard abs(simd_determinant(rotation) - 1) < 0.01,
                  (0 ..< 3).allSatisfy({ all(abs(basis[$0] - matrix_identity_float3x3[$0]) .< SIMD3(repeating: 0.01)) })
            else { throw MocapArchiveCodecError.invalidPerson("A joint rotation is not rigid") }
        }
        self.confidence = confidence
        self.values = values
    }

    public init(confidence: Float, skinningTransforms matrices: [Float], translation: SIMD3<Float>) throws
    {
        guard matrices.count == 384, matrices.allSatisfy(\.isFinite) else { throw MocapArchiveCodecError.invalidPerson("Invalid joint transforms") }
        var values: [Float] = []
        values.reserveCapacity(Self.valueCount)
        for start in stride(from: 0, to: matrices.count, by: 16)
        {
            guard abs(matrices[start + 12]) < 0.001, abs(matrices[start + 13]) < 0.001,
                  abs(matrices[start + 14]) < 0.001, abs(matrices[start + 15] - 1) < 0.001
            else { throw MocapArchiveCodecError.invalidPerson("A projective joint cannot drive a rigged model") }
            for row in 0 ..< 3
            {
                let index = start + row * 4
                values.append(contentsOf: matrices[index ..< index + 3])
            }
        }
        values.append(contentsOf: [matrices[3], matrices[7], matrices[11]])
        values.append(contentsOf: [translation.x, translation.y, translation.z])
        try self.init(confidence: confidence, values: values)
    }

    public var translation: SIMD3<Float> { SIMD3(values[219], values[220], values[221]) }

    public var skinningTransforms: [Float]
    {
        var matrices = [Float](repeating: 0, count: 384)
        for joint in 0 ..< 24
        {
            for row in 0 ..< 3
            {
                let source = joint * 9 + row * 3
                let target = joint * 16 + row * 4
                matrices[target] = values[source]
                matrices[target + 1] = values[source + 1]
                matrices[target + 2] = values[source + 2]
            }
            matrices[joint * 16 + 15] = 1
        }
        matrices[3] = values[216]
        matrices[7] = values[217]
        matrices[11] = values[218]
        return matrices
    }
}

public struct RigMotionFrame: Equatable, Sendable
{
    public enum Status: Equatable, Sendable
    {
        case available([RigMotionPerson])
        case failed(MocapFrameFailureCode)
    }

    public let videoFrameOrdinal: Int
    public let sourceFrameIndex: Int
    public let status: Status

    public init(videoFrameOrdinal: Int, sourceFrameIndex: Int, status: Status)
    {
        self.videoFrameOrdinal = videoFrameOrdinal
        self.sourceFrameIndex = sourceFrameIndex
        self.status = status
    }
}

public struct RigMotionArchive: Sendable
{
    public let metadata: MocapArchiveMetadata
    public let frames: [RigMotionFrame]
    public let failedFrameCount: Int
    public var count: Int { frames.count }

    public func frameAtOrdinal(_ ordinal: Int) -> RigMotionFrame?
    {
        frames.indices.contains(ordinal) ? frames[ordinal] : nil
    }

    public init(metadata: MocapArchiveMetadata, frames: [RigMotionFrame]) throws
    {
        try metadata.validate()
        guard (1 ... MocapArchiveFormat.maximumFrameCount).contains(frames.count)
        else { throw MocapArchiveCodecError.invalidFrame("Invalid frame count") }
        var failed = 0
        var previousSource = 0
        for (index, frame) in frames.enumerated()
        {
            guard frame.videoFrameOrdinal == index, frame.sourceFrameIndex >= previousSource
            else { throw MocapArchiveCodecError.invalidFrame("Invalid frame order") }
            previousSource = frame.sourceFrameIndex
            switch frame.status
            {
                case let .available(people):
                    guard people.count <= MocapArchiveFormat.maximumPeoplePerFrame
                    else { throw MocapArchiveCodecError.invalidFrame("Too many people") }
                case .failed: failed += 1
            }
        }
        self.metadata = metadata
        self.frames = frames
        failedFrameCount = failed
    }
}
