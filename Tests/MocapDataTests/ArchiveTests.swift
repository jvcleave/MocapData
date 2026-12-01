import MocapData
import Foundation
import XCTest

final class ArchiveTests: XCTestCase
{
    func testTrackCompanionPreservesSlotsAndRejectsAnotherPoseArchive() throws
    {
        let metadata = MocapArchiveMetadata(videoSourceID: UUID(), encodedArtifactGeneration: UUID(),
            encodedWidth: 640, encodedHeight: 480, encodedFrameRate: 30, resizingModeIdentifier: 0,
            frameRateConversionModeIdentifier: 0, modelCompatibilityVersion: 2)
        let joint: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
        let matrices = Array(repeating: joint, count: 24).flatMap { $0 }
        let first = try RigMotionPerson(confidence: 0.7, skinningTransforms: matrices, translation: SIMD3(1, 0, 3))
        let second = try RigMotionPerson(confidence: 0.9, skinningTransforms: matrices, translation: SIMD3(2, 0, 3))
        let archive = try RigMotionArchive(metadata: metadata, frames: [
            RigMotionFrame(videoFrameOrdinal: 0, sourceFrameIndex: 4, status: .available([first, second])),
            RigMotionFrame(videoFrameOrdinal: 1, sourceFrameIndex: 7, status: .failed(.videoDecode)),
            RigMotionFrame(videoFrameOrdinal: 2, sourceFrameIndex: 7, status: .available([second]))
        ])
        let firstTrack = RigMotionTrack(id: 15, matchedDetection: true)
        let secondTrack = RigMotionTrack(id: 47, matchedDetection: true)
        let predicted = RigMotionTrack(id: 47, matchedDetection: false)
        let tracks = try RigMotionTracks(captureID: UUID(), frames: [[firstTrack, secondTrack], [], [predicted]], poses: archive)
        let poseData = try RigMotionArchiveCodec.encode(archive)
        let trackData = try tracks.encode(poseData: poseData)
        XCTAssertEqual(try RigMotionTracks.decode(trackData, poseData: poseData, poses: archive), tracks)

        let otherFirstFrame = RigMotionFrame(videoFrameOrdinal: 0, sourceFrameIndex: 4, status: .available([second, first]))
        let otherArchive = try RigMotionArchive(metadata: metadata, frames: [otherFirstFrame] + Array(archive.frames.dropFirst()))
        let otherPoseData = try RigMotionArchiveCodec.encode(otherArchive)
        XCTAssertThrowsError(try RigMotionTracks.decode(trackData, poseData: otherPoseData, poses: otherArchive))
        XCTAssertThrowsError(try RigMotionTracks.decode(trackData.dropLast(), poseData: poseData, poses: archive))
        XCTAssertThrowsError(try RigMotionTracks(captureID: tracks.captureID, frames: [[firstTrack], [], [predicted]], poses: archive))
        XCTAssertThrowsError(try RigMotionTracks(captureID: tracks.captureID, frames: [[firstTrack, firstTrack], [], [predicted]], poses: archive))
    }

    func testWideRecordingAndTrackCompanion() throws
    {
        let metadata = MocapArchiveMetadata(videoSourceID: UUID(), encodedArtifactGeneration: UUID(),
            encodedWidth: 640, encodedHeight: 480, encodedFrameRate: 30, resizingModeIdentifier: 0,
            frameRateConversionModeIdentifier: 0, modelCompatibilityVersion: 2)
        let joint: [Float] = [1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1]
        let matrices = Array(repeating: joint, count: 24).flatMap { $0 }
        let people = try (0 ..< 48).map { try RigMotionPerson(confidence: 0.9, skinningTransforms: matrices, translation: SIMD3(Float($0), 0, 2)) }
        func archive(_ people: [RigMotionPerson]) throws -> RigMotionArchive
        {
            try RigMotionArchive(metadata: metadata, frames: [RigMotionFrame(videoFrameOrdinal: 0, sourceFrameIndex: 0, status: .available(people))])
        }
        let poses = try archive(people)
        var data = try RigMotionArchiveCodec.encode(poses)
        XCTAssertEqual(data[92], 48)
        XCTAssertEqual(try RigMotionArchiveReader(data).frame(at: 0), poses.frames[0])
        let tracks = try RigMotionTracks(captureID: metadata.videoSourceID, frames: [people.indices.map {
            RigMotionTrack(id: UInt64($0 + 1), matchedDetection: true)
        }], poses: poses)
        let companion = try tracks.encode(poseData: data)
        XCTAssertEqual(try RigMotionTracks.decode(companion, poseData: data, poses: poses), tracks)
        data[92] = 8
        XCTAssertThrowsError(try RigMotionArchiveCodec.decode(data))
        XCTAssertThrowsError(try archive(people + [people[0]]))
    }

    func testCompactArchivePreservesPoseTimingAndGaps() throws
    {
        let metadata = MocapArchiveMetadata(videoSourceID: UUID(), encodedArtifactGeneration: UUID(),
            encodedWidth: 640, encodedHeight: 480, encodedFrameRate: 30, resizingModeIdentifier: 0,
            frameRateConversionModeIdentifier: 0, modelCompatibilityVersion: 2)
        let joint: [Float] = [0,-1,0,4, 1,0,0,5, 0,0,1,6, 0,0,0,1]
        let matrices = Array(repeating: joint, count: 24).flatMap { $0 }
        let person = try RigMotionPerson(confidence: 0.7, skinningTransforms: matrices, translation: SIMD3(7,8,9))
        let frames = [
            RigMotionFrame(videoFrameOrdinal: 0, sourceFrameIndex: 4, status: .available([])),
            RigMotionFrame(videoFrameOrdinal: 1, sourceFrameIndex: 7, status: .failed(.videoDecode)),
            RigMotionFrame(videoFrameOrdinal: 2, sourceFrameIndex: 7, status: .available([person]))
        ]
        let data = try RigMotionArchiveCodec.encode(RigMotionArchive(metadata: metadata, frames: frames))
        XCTAssertEqual(Array(data[88 ..< 92]), [1, 0, 0, 0])
        XCTAssertEqual(data[92], 8)
        let reader = try RigMotionArchiveReader(data)
        XCTAssertEqual(reader.metadata, metadata)
        XCTAssertEqual(reader.failedFrameCount, 1)
        XCTAssertEqual(reader.version, 3)
        XCTAssertEqual(try [2, 0, 1].map { try reader.frame(at: $0) }, [frames[2], frames[0], frames[1]])
        XCTAssertThrowsError(try reader.frame(at: -1))
        XCTAssertThrowsError(try RigMotionArchiveReader(data.dropLast()))
        let decoded = try RigMotionArchiveCodec.decode(data)
        XCTAssertEqual(decoded.version, 3)
        XCTAssertEqual(decoded.archive.frames, frames)
        XCTAssertEqual(try RigMotionArchiveCodec.encode(decoded.archive), data)

        var corrupt = data
        corrupt[128] = 0
        XCTAssertThrowsError(try RigMotionArchiveReader(corrupt))

        var unsupportedRig = data
        unsupportedRig[88] = 2
        XCTAssertThrowsError(try RigMotionArchiveReader(unsupportedRig)) { error in
            XCTAssertEqual(error as? MocapArchiveCodecError, .invalidMetadata("Unsupported rig motion metadata"))
        }

        var olderHeader = data
        olderHeader[4] = 2
        olderHeader[12] = 1
        olderHeader[80] = 1
        let unsupportedHeader = MocapArchiveCodecError.invalidHeader("Unsupported rig motion version or schema")
        XCTAssertThrowsError(try RigMotionArchiveReader(olderHeader)) { error in
            XCTAssertEqual(error as? MocapArchiveCodecError, unsupportedHeader)
        }
        XCTAssertThrowsError(try RigMotionArchiveCodec.decode(olderHeader)) { error in
            XCTAssertEqual(error as? MocapArchiveCodecError, unsupportedHeader)
        }
    }
}
