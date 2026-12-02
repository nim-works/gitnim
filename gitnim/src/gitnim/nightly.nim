## The upstream nightlies: their release tags, the answers of the releases
## API, and the download, digest and extraction of their tarballs.

import std/[json, os, strutils]

import process, lock

type
  Build* = object
    ## a dated upstream release, such as 2026-11-29-devel-<sha>
    tag*: string
    date*: string        ## YYYY-MM-DD
    branch*: string      ## the upstream branch, such as version-2-4
    sha*: string         ## the upstream commit

proc parseBuild*(tag: string): Build =
  const shaLen = 40
  proc bad() {.noreturn.} =
    raise newException(ValueError, "not a dated nightly release: " & tag)
  if tag.len < 10 + 1 + 1 + 1 + shaLen: bad()
  let date = tag[0 ..< 10]
  for i, c in date:
    if i in [4, 7]:
      if c != '-': bad()
    elif c notin Digits: bad()
  let sha = tag[^shaLen .. ^1]
  for c in sha:
    if c notin HexDigits or c in {'A'..'F'}: bad()
  if tag[10] != '-' or tag[^(shaLen + 1)] != '-': bad()
  let branch = tag[11 ..< tag.len - shaLen - 1]
  if branch == "": bad()
  result = Build(tag: tag, date: date, branch: branch, sha: sha)

proc aliasTarget*(releaseJson: string): Build =
  ## the dated release that a `latest-` alias names in its body
  const marker = "/releases/tag/"
  let body = parseJson(releaseJson){"body"}.getStr
  var at = body.find(marker)
  while at >= 0:
    var tag = ""
    for c in body[at + marker.len .. ^1]:
      if c in Whitespace or c in {')', ']', '"', '\''}:
        break
      tag.add c
    try:
      return parseBuild tag
    except ValueError:
      at = body.find(marker, at + 1)
  raise newException(ValueError, "the alias names no dated release")

proc lockFrom*(releaseJson: string; build: Build): Lock =
  ## a lock from the assets named nim-<version>-<platform>.tar.xz
  var version = ""
  var assets: seq[Asset]
  for asset in parseJson(releaseJson){"assets"}.getElems:
    let name = asset{"name"}.getStr
    if not (name.startsWith("nim-") and name.endsWith(".tar.xz")):
      continue
    let stem = name["nim-".len ..< name.len - ".tar.xz".len]
    let dash = stem.rfind('-')
    if dash < 0:
      continue                         # the source tarball
    let (v, platform) = (stem[0 ..< dash], stem[dash + 1 .. ^1])
    if version == "":
      version = v
    elif v != version:
      raise newException(ValueError, "the assets disagree on the version: " &
                         version & " and " & v)
    let digest = asset{"digest"}.getStr
    if not digest.startsWith "sha256:":
      raise newException(ValueError, name & " has no sha256 digest")
    assets.add Asset(platform: platform, sha256: digest["sha256:".len .. ^1],
                     url: asset{"browser_download_url"}.getStr)
  if assets.len == 0:
    raise newException(ValueError, build.tag & " has no tarballs")
  result = newLock(build.tag, version, assets)

proc curl(args: openArray[string]): string =
  let o = execute("curl", @["-fsSL"] & @args)
  if not o.ok:
    raise newException(IOError, "curl " & args.join(" ") & ": " & o.output)
  result = o.output

proc fetchText*(url: string): string =
  curl [url]

proc download*(url, dest: string) =
  try:
    discard curl(["-o", dest, url])
  except IOError:
    removeFile dest
    raise

proc sha256*(path: string): string =
  ## the sha256 digest of a file in lowercase hex
  let o =
    if findExe("sha256sum") != "": execute("sha256sum", [path])
    else: execute("shasum", ["-a", "256", path])
  if not o.ok:
    raise newException(IOError, "unable to digest " & path & ": " & o.output)
  result = o.output.splitWhitespace[0].toLowerAscii

proc versionOf*(root: string): string =
  ## the version in the name of an unpacked nim-<version> directory
  let name = lastPathPart root
  if not name.startsWith("nim-") or name.len == "nim-".len:
    raise newException(ValueError, root & " is not a nim-<version> directory")
  result = name["nim-".len .. ^1]

proc unpack*(tarball, dest: string): string =
  ## extract a tarball that holds one nim-<version> directory; return it
  createDir dest
  let o = execute("tar", ["-xJf", tarball, "-C", dest])
  if not o.ok:
    raise newException(IOError, "unable to extract " & tarball & ": " &
                       o.output)
  var found: seq[string]
  for kind, path in walkDir(dest):
    found.add path
  if found.len != 1 or not dirExists(found[0]):
    raise newException(ValueError, tarball &
                       " must hold exactly one nim-<version> directory")
  result = found[0]
  discard versionOf result
