# MocapData

MocapData is a Swift package for reading and writing compact rig-motion archives
and their companion track files. It runs on macOS 15 or later, requires Swift
6.2 or later, and uses only Apple SDK modules.

Add the `MocapData` Swift package product to your target. Use
`RigMotionArchiveReader` for random frame access or `RigMotionArchiveCodec` to
decode the entire archive. MocapData reads and writes compact v3 poses.

```swift
import Foundation
import MocapData

let reader = try RigMotionArchiveReader(Data(contentsOf: archiveURL, options: .mappedIfSafe))
let firstFrame = try reader.frame(at: 0)
```

A pose frame contains either rig poses or a recorded failure. Each v3 pose
contains 24 joint rotations, root offset, camera translation, and confidence.
An archive can declare capacity for eight or 48 people per frame.
`RigMotionTracks.decode(_:poseData:poses:)` validates the track companion
against the original pose bytes and associates persistent IDs with people in
each frame.

Run the archive and track tests with `swift test`.
