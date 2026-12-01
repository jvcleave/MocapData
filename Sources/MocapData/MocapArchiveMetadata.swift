import Foundation

public enum MocapFrameFailureCode: UInt32, Equatable, Sendable
{
    case videoDecode = 1
    case prediction = 2
    case invalidPredictionOutput = 3
}

public struct MocapArchiveMetadata: Equatable, Sendable
{
    public let videoSourceID: UUID
    public let encodedArtifactGeneration: UUID
    public let encodedWidth: Int
    public let encodedHeight: Int
    public let encodedFrameRate: Float
    public let resizingModeIdentifier: UInt64
    public let frameRateConversionModeIdentifier: UInt64
    public let modelCompatibilityVersion: UInt32

    public init(
        videoSourceID: UUID,
        encodedArtifactGeneration: UUID,
        encodedWidth: Int,
        encodedHeight: Int,
        encodedFrameRate: Float,
        resizingMode: String,
        frameRateConversionMode: String,
        modelCompatibilityVersion: UInt32
    )
    {
        self.videoSourceID = videoSourceID
        self.encodedArtifactGeneration = encodedArtifactGeneration
        self.encodedWidth = encodedWidth
        self.encodedHeight = encodedHeight
        self.encodedFrameRate = encodedFrameRate
        resizingModeIdentifier = MocapArchiveFormat.stableIdentifier(resizingMode)
        frameRateConversionModeIdentifier = MocapArchiveFormat.stableIdentifier(
            frameRateConversionMode
        )
        self.modelCompatibilityVersion = modelCompatibilityVersion
    }

    public init(
        videoSourceID: UUID,
        encodedArtifactGeneration: UUID,
        encodedWidth: Int,
        encodedHeight: Int,
        encodedFrameRate: Float,
        resizingModeIdentifier: UInt64,
        frameRateConversionModeIdentifier: UInt64,
        modelCompatibilityVersion: UInt32
    )
    {
        self.videoSourceID = videoSourceID
        self.encodedArtifactGeneration = encodedArtifactGeneration
        self.encodedWidth = encodedWidth
        self.encodedHeight = encodedHeight
        self.encodedFrameRate = encodedFrameRate
        self.resizingModeIdentifier = resizingModeIdentifier
        self.frameRateConversionModeIdentifier = frameRateConversionModeIdentifier
        self.modelCompatibilityVersion = modelCompatibilityVersion
    }

    func validate() throws
    {
        guard (1 ... MocapArchiveFormat.maximumDimension).contains(encodedWidth),
              (1 ... MocapArchiveFormat.maximumDimension).contains(encodedHeight),
              encodedFrameRate.isFinite, encodedFrameRate > 0,
              encodedFrameRate <= MocapArchiveFormat.maximumFrameRate,
              modelCompatibilityVersion == MocapArchiveFormat.modelCompatibilityVersion
        else { throw MocapArchiveCodecError.invalidMetadata("Unsupported rig motion metadata") }
    }
}

public enum MocapArchiveFormat
{
    public static let modelCompatibilityVersion: UInt32 = 2
    // The v3 header identifies the 24-joint source rig convention with this value.
    static let rigConventionVersion: UInt32 = 1
    static let originalPeopleCapacity = 8
    public static let maximumPeoplePerFrame = 48
    public static let maximumFrameCount = 10_000_000
    public static let maximumDimension = 16_384
    public static let maximumFrameRate: Float = 1_000
    public static let maximumArchiveByteCount = 16 * 1_024 * 1_024 * 1_024

    public static func stableIdentifier(_ value: String) -> UInt64
    {
        var identifier: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8
        {
            identifier ^= UInt64(byte)
            identifier &*= 1_099_511_628_211
        }
        return identifier
    }
}
