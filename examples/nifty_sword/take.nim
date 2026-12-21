## Read the 30 Hz Kimodo take in the same format as nifty_impact.
## Rotations are absolute, in the +Z facing, Y up T-pose frame.
import std/[os, strutils], vmath

const Bones* = ["C_Hips", "C_Spine", "C_Chest", "C_UpperChest", "C_Neck", "C_Head",
  "L_Shoulder", "L_UpperArm", "L_LowerArm", "L_Hand",
  "R_Shoulder", "R_UpperArm", "R_LowerArm", "R_Hand",
  "L_UpperLeg", "L_LowerLeg", "L_Foot", "L_ToeBase",
  "R_UpperLeg", "R_LowerLeg", "R_Foot", "R_ToeBase"]

type
  Pose* = object
    root*: Vec3
    rotation*: array[Bones.len, Quat]
  Take* = seq[Pose]

proc loadTake*(name = "spin"): Take =
  for line in lines(currentSourcePath().parentDir / (name & ".txt")):
    let fields = line.splitWhitespace
    doAssert fields.len == 4 + Bones.len * 4
    doAssert parseInt(fields[0]) == result.len
    var pose: Pose
    for j in 0 .. 2:
      pose.root[j] = parseInt(fields[j+1]).float32 / 1000
    for i, q in pose.rotation.mpairs:
      for j in 0 .. 3:
        q[j] = parseInt(fields[4 + i*4 + j]).float32 / 10000
      doAssert abs(length(q)-1) < 0.001
      q = normalize(q)
      if result.len > 0 and dot(q, result[^1].rotation[i]) < 0: q = -q
    result.add pose
  doAssert result.len == 72

func sample*(take: Take, frame: float32): Pose =
  # A quadratic B-spline smooths the 30 Hz source between samples. The
  # quaternion signs were aligned on import so the weighted sum stays local.
  let
    mid = clamp(int(frame + 0.5), 0, take.high)
    t = clamp(frame - mid.float32 + 0.5'f, 0'f, 1'f)
    a = take[max(0, mid-1)]
    b = take[mid]
    c = take[min(mid+1, take.high)]
    left = 0.5'f * (1-t) * (1-t)
    right = 0.5'f * t*t
    center = 1 - left - right
  result.root = a.root*left + b.root*center + c.root*right
  for i, q in result.rotation.mpairs:
    for j in 0 .. 3:
      q[j] = a.rotation[i][j]*left + b.rotation[i][j]*center + c.rotation[i][j]*right
    q = normalize(q)
