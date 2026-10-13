import Database

struct DFTTestWallClock: WallClock {
    var now: Timestamp {
        Timestamp(secondsSinceUnixEpoch: 1_700_000_000)
    }
}
