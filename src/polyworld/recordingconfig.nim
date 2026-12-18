## A recording's destination is part of its local queue identity.
import tapes

const
  DefaultReceiver* = "https://polyworld-recordings.softmax.com/next/recordings"
  LegacyReceiver* = "https://polyworld.gg/next/recordings"
  MaxUploadBytes* = DefaultMaxReplayBytes + 64 * 1024
