#!/usr/bin/env bash
set -euo pipefail

# Compile the previous receiver's actual simulation. A version number alone
# cannot make current rules reproduce an older match.
previous=c7df119244e5276864fe37146d38def2820f35c9
archive=$(mktemp -d)
trap 'rm -rf "$archive"' EXIT
root=$(git rev-parse --show-toplevel)
git -C "$root" archive "$previous" config.nims nimby.lock src games tools/recordings |
  tar -xf - -C "$archive"

# Keep both adapters on the same pinned dependency set or stop the release.
cmp "$root/nimby.lock" "$archive/nimby.lock"
if [[ -z ${POLYWORLD_DEPS:-} ]]; then
  for path in "$root/.deps" "$HOME/p" "$root/tmp/coworld/deps" "$root/.."; do
    if [[ -d "$path" ]]; then
      export POLYWORLD_DEPS="$path"
      break
    fi
  done
fi
flags=(-d:release -d:headless -d:emscripten)
nim c "${flags[@]}" --nimcache:"$archive/cache" -o:lvd163.wasm "$archive/tools/recordings/replay.nim"
nim c "${flags[@]}" -o:replay.wasm replay.nim
