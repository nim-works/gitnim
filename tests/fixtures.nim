## Shared fixtures for the tests: throwaway git repositories, fake Nim
## tarballs and fake answers from the releases API. Nothing here uses the
## network, and everything lives under the temporary directory.

import std/[os, osproc, streams, strutils, tempfiles, json, algorithm]

const
  testConfig* = [
    "user.name=gitnim tests", "user.email=tests@example.invalid",
    "commit.gpgsign=false", "tag.gpgsign=false",
    "protocol.file.allow=always", "init.defaultBranch=master",
    "advice.detachedHead=false",
  ]
  platforms* = ["linux_x64", "linux_arm64", "linux_armv7l", "linux_x32",
                "macosx_x64", "macosx_arm64"]
  repoRoot* = currentSourcePath().parentDir.parentDir
  bootstrapPath* = repoRoot / "site" / "git-nim.sh"
  shaA* = "a".repeat(40)
  shaB* = "b".repeat(40)

proc cmd*(exe: string; args: openArray[string]; dir = "";
          allowFailure = false): tuple[output: string; code: int] =
  ## run a program; raise unless it succeeds or `allowFailure` is set
  let p = startProcess(exe, workingDir = dir, args = args,
                       options = {poUsePath, poStdErrToStdOut})
  defer: close p
  result.output = readAll(p.outputStream)
  result.code = waitForExit(p)
  if result.code != 0 and not allowFailure:
    raise newException(OSError, "$1 $2 failed in $3 ($4):\n$5" %
      [exe, args.join(" "), dir, $result.code, result.output])

proc configArgs*(): seq[string] =
  for pair in testConfig:
    result.add "-c"
    result.add pair

proc git*(dir: string; args: varargs[string]): string =
  ## run git with the test configuration; return trimmed output
  strip cmd("git", configArgs() & @args, dir).output

proc gitCode*(dir: string; args: varargs[string]): int =
  cmd("git", configArgs() & @args, dir, allowFailure = true).code

proc writeTree*(root: string; files: openArray[(string, string)]) =
  ## write each (relative path, content) pair under `root`
  for (path, content) in files:
    createDir parentDir(root / path)
    writeFile root / path, content

proc makeExecutable*(path: string) =
  setFilePermissions path, {fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpGroupExec, fpOthersRead,
                            fpOthersExec}

proc initRepo*(dir: string; bare = false): string =
  createDir dir
  if bare:
    discard git(dir, "init", "-q", "--bare", "-b", "master")
  else:
    discard git(dir, "init", "-q", "-b", "master")
  result = dir

proc commitIndex*(dir, message: string): string =
  ## commit what is staged; return the commit id
  discard git(dir, "commit", "-q", "--allow-empty", "-m", message)
  result = git(dir, "rev-parse", "HEAD")

proc commitAll*(dir, message: string): string =
  ## stage everything and commit; return the commit id. Do not use this
  ## after `addGitlink`: `git add -A` drops a gitlink without a directory.
  discard git(dir, "add", "-A")
  result = commitIndex(dir, message)

proc addGitlink*(dir, path, sha, url, branch: string) =
  ## record and stage a submodule without cloning it
  discard git(dir, "config", "-f", ".gitmodules",
              "submodule." & path & ".path", path)
  discard git(dir, "config", "-f", ".gitmodules",
              "submodule." & path & ".url", url)
  if branch != "":
    discard git(dir, "config", "-f", ".gitmodules",
                "submodule." & path & ".branch", branch)
  discard git(dir, "add", ".gitmodules")
  discard git(dir, "update-index", "--add", "--cacheinfo",
              "160000," & sha & "," & path)

proc fakeNim*(version: string): string =
  ## a shell script that acts enough like nim for the tests
  result = """#!/bin/sh
case "$1" in
--version) echo "Nim Compiler Version VERSION [Linux: amd64]" ;;
check) shift
  for a in "$@"; do case "$a" in -*) ;; *) test -f "$a" || exit 1 ;; esac; done ;;
c) out=""
  for a in "$@"; do case "$a" in --out:*) out="${a#--out:}" ;; esac; done
  test -n "$out" || exit 1
  printf '#!/bin/sh\necho "tool VERSION $*"\n' > "$out"
  chmod +x "$out"
  echo "$out" >> "$(dirname "$0")/.fake-builds" ;;
*) exit 2 ;;
esac
""".replace("VERSION", version)

proc sha256sum*(path: string): string =
  splitWhitespace(cmd("sha256sum", [path]).output)[0]

proc makeTarball*(dir, version, platform: string;
                  extra: openArray[(string, string)] = [];
                  without: openArray[string] = [];
                  nimVersion = ""): string =
  ## make `nim-<version>-<platform>.tar.xz` in `dir`; return its path.
  ## `extra` adds files; `without` drops default files.
  let stage = createTempDir("gitnim-stage-", "", dir)
  defer: removeDir stage
  let root = stage / ("nim-" & version)
  var files = @[
    ("bin/nimble", "#!/bin/sh\necho nimble\n"),
    ("lib/system.nim", "# system " & version & "\n"),
    ("lib/stale.nim", "# stale\n"),
    ("compiler/nim.nim", "# compiler\n"),
    ("dist/checksums/checksums.nimble", "# checksums\n"),
    ("koch.nim", "# koch\n"),
  ]
  for (path, content) in extra:
    files.add (path, content)
  var kept: seq[(string, string)]
  for (path, content) in files:
    if path notin without:
      kept.add (path, content)
  writeTree root, kept
  writeFile root / "bin" / "nim",
    fakeNim(if nimVersion == "": version else: nimVersion)
  for kind, path in walkDir(root / "bin"):
    makeExecutable path
  result = dir / ("nim-" & version & "-" & platform & ".tar.xz")
  discard cmd("tar", ["-cJf", result, "nim-" & version], stage)

proc fileUrl*(path: string): string = "file://" & path

proc lockText*(build, version, tarball: string): string =
  ## a lock that names `tarball` for every platform
  let digest = sha256sum tarball
  result = "build " & build & "\nversion " & version & "\n"
  for platform in sorted(@platforms):
    result.add platform & " " & digest & " " & fileUrl(tarball) & "\n"

proc aliasJson*(dated: string): string =
  $ %*{"tag_name": "latest-whatever",
       "body": "Latest successful build\n\nThis release is an alias for " &
               "https://github.com/nim-lang/nightlies/releases/tag/" &
               dated & "\n\nEach `latest-` alias is guaranteed..."}

proc datedJson*(dated: string; assets: openArray[string]): string =
  ## the API answer for a dated release whose assets are local files
  var list = newJArray()
  for path in assets:
    list.add %*{"name": extractFilename(path),
                "digest": "sha256:" & sha256sum(path),
                "browser_download_url": fileUrl(path)}
  $ %*{"tag_name": dated, "assets": list}

template withTempDir*(name: untyped; body: untyped) =
  ## run `body` with a fresh temporary directory that is always deleted
  block:
    let name {.inject.} = createTempDir("gitnim-test-", "")
    try:
      body
    finally:
      removeDir name
