## gitnim.lock names the upstream build of a release branch and the
## binaries for each platform. docs/maintaining.md gives the format.

import std/[strutils, algorithm]

type
  Asset* = object
    platform*: string
    sha256*: string      ## lowercase hex
    url*: string

  Lock* = object
    build*: string       ## the dated upstream release
    version*: string     ## the Nim version
    assets*: seq[Asset]  ## sorted by platform

  LockError* = object of ValueError

proc fail(why: string) {.noreturn.} =
  raise newException(LockError, "gitnim.lock: " & why)

proc newLock*(build, version: string; assets: openArray[Asset]): Lock =
  ## a lock whose assets are sorted by platform; raise on a repeat
  if build == "": fail "no build"
  if version == "": fail "no version"
  if assets.len == 0: fail "no platforms"
  result = Lock(build: build, version: version, assets: @assets)
  result.assets.sort(proc (a, b: Asset): int = cmp(a.platform, b.platform))
  for i in 1 ..< result.assets.len:
    if result.assets[i].platform == result.assets[i-1].platform:
      fail "the platform " & result.assets[i].platform & " repeats"

proc parseLock*(text: string): Lock =
  var build, version: seq[string]
  var assets: seq[Asset]
  for raw in text.splitLines:
    let line = raw.strip
    if line == "" or line.startsWith "#":
      continue
    let words = line.splitWhitespace
    case words[0]
    of "build", "version":
      if words.len != 2:
        fail "bad line: " & line
      if words[0] == "build": build.add words[1]
      else: version.add words[1]
    else:
      if words.len != 3:
        fail "bad line: " & line
      assets.add Asset(platform: words[0], sha256: words[1], url: words[2])
  if build.len != 1: fail "needs exactly one build line"
  if version.len != 1: fail "needs exactly one version line"
  result = newLock(build[0], version[0], assets)

proc `$`*(lock: Lock): string =
  result = "build " & lock.build & "\nversion " & lock.version & "\n"
  for a in lock.assets:
    result.add a.platform & " " & a.sha256 & " " & a.url & "\n"

proc asset*(lock: Lock; platform: string): Asset =
  for a in lock.assets:
    if a.platform == platform:
      return a
  fail "no binaries for " & platform
