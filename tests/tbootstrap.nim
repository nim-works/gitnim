## Tests of the bootstrap script, bin/git-nim, which the site fixture
## copies from site/git-nim.sh.

import std/[unittest, os, strutils]

import fixtures, sitefixture

proc cacheBin(f: Fixture; build, platform: string): string =
  f.site / ".git" / "gitnim" / "builds" / build / platform / "bin"

proc builds(f: Fixture): int =
  ## how many times the fake nim compiled the program
  let log = f.site / "bin" / ".fake-builds"
  if fileExists log:
    result = readFile(log).strip.splitLines.len

proc gitNim(f: Fixture; args: varargs[string]): tuple[output: string;
                                                     code: int] =
  cmd("sh", @[f.site / "bin" / "git-nim"] & @args, f.site,
      allowFailure = true)

suite "materialize":
  test "a checkout without a lock changes nothing":
    withTempDir tmp:
      let f = newFixture(tmp)
      discard git(f.site, "rm", "-q", "gitnim.lock")
      discard commitIndex(f.site, "no lock")
      let (output, code) = f.materialize()
      check code == 0
      check not fileExists(f.site / "bin" / "nim")
      check not dirExists(f.site / ".git" / "gitnim")
      check output.strip == ""

  test "fetch, verify, cache and install the binaries":
    withTempDir tmp:
      let f = newFixture(tmp)
      let (output, code) = f.materialize()
      check code == 0
      if code != 0: echo output
      check f.nimVersion == "Nim Compiler Version 9.9.1 [Linux: amd64]"
      check fileExists(f.site / "bin" / "nimble")
      check fileExists(f.site / "bin" / "oldtool")
      check readFile(f.site / "bin" / ".git-nim.build").strip.startsWith(build1)
      let files = readFile(f.site / "bin" / ".git-nim.files").splitWhitespace
      check "nim" in files and "nimble" in files and "oldtool" in files
      check "git-nim" notin files
      # the cache holds the extracted bin/ and no tarball
      var cached = 0
      for kind, path in walkDir(f.site / ".git" / "gitnim" / "builds" /
                                build1):
        if kind == pcDir:
          inc cached
          check fileExists(path / "bin" / "nim")
          for _, leftover in walkDir(path):
            check not leftover.endsWith ".tar.xz"
      check cached == 1
      check f.status == ""

  test "the platform option chooses the lock line":
    withTempDir tmp:
      let f = newFixture(tmp)
      check f.materialize("--platform", "macosx_arm64").code == 0
      check dirExists f.cacheBin(build1, "macosx_arm64")

  test "a platform without a lock line is an error":
    withTempDir tmp:
      let f = newFixture(tmp)
      let (output, code) = f.materialize("--platform", "plan9_mips")
      check code != 0
      check "plan9_mips" in output
      check not fileExists(f.site / "bin" / "nim")

  test "a wrong digest is an error and leaves nothing behind":
    withTempDir tmp:
      let f = newFixture(tmp)
      let lock = readFile(f.site / "gitnim.lock")
      writeFile f.site / "gitnim.lock",
        lock.replace(sha256sum(f.tarball1), "0".repeat(64))
      let (output, code) = f.materialize()
      check code != 0
      check "digest" in output.toLowerAscii
      check not fileExists(f.site / "bin" / "nim")
      check not dirExists f.cacheBin(build1, "linux_x64")
      for _, path in walkDir(f.site / ".git" / "gitnim" / "builds" / build1 /
                             "linux_x64"):
        check false   # no partial download may remain

  test "a second run uses the stamp, then the cache":
    withTempDir tmp:
      let f = newFixture(tmp)
      check f.materialize().code == 0
      removeFile f.tarball1          # the network is gone
      check f.materialize().code == 0
      removeFile f.site / "bin" / "nim"
      check f.materialize().code == 0
      check f.nimVersion.contains "9.9.1"

  test "files of the previous build go away":
    withTempDir tmp:
      let f = newFixture(tmp)
      check f.materialize().code == 0
      discard git(f.site, "checkout", "-q", "9.9.2")
      check f.materialize().code == 0
      check f.nimVersion.contains "9.9.2"
      check not fileExists(f.site / "bin" / "oldtool")
      check "oldtool" notin readFile(f.site / "bin" / ".git-nim.files")

suite "trampoline":
  test "build the program once, then run it":
    withTempDir tmp:
      let f = newFixture(tmp)
      let first = f.gitNim("hello", "world")
      check first.code == 0
      check "tool 9.9.1 hello world" in first.output
      check f.builds == 1
      check readFile(f.site / "bin" / ".git-nim.tree").strip ==
        git(f.site, "rev-parse", "HEAD:gitnim")
      let second = f.gitNim("again")
      check "tool 9.9.1 again" in second.output
      check f.builds == 1
      check f.status == ""

  test "a change to gitnim/ builds the program again":
    withTempDir tmp:
      let f = newFixture(tmp)
      check f.gitNim().code == 0
      writeFile f.site / "gitnim" / "gitnim.nim", "# tool 2\n"
      discard commitAll(f.site, "new tool")
      check f.gitNim().code == 0
      check f.builds == 2

  test "a legacy checkout runs the program that exists":
    withTempDir tmp:
      let f = newFixture(tmp)
      check f.gitNim().code == 0
      # a plain checkout of the legacy branch replaces the ignored binaries
      discard git(f.site, "checkout", "-q", "1.0.0")
      writeFile f.site / "bin" / "git-nim", readFile(bootstrapPath)
      let (output, code) = f.gitNim("x")
      check code == 0
      check "tool 9.9.1 x" in output
      check f.builds == 1
      check f.nimVersion.contains "1.0.0"

  test "install the hook, so that a plain checkout materializes":
    withTempDir tmp:
      let f = newFixture(tmp)
      check f.gitNim().code == 0
      let hook = f.site / ".git" / "hooks" / "post-checkout"
      check fileExists hook
      check fpUserExec in getFilePermissions(hook)
      discard git(f.site, "checkout", "-q", "9.9.2")
      check f.nimVersion.contains "9.9.2"
      check f.status == ""

  test "do not replace a hook that exists":
    withTempDir tmp:
      let f = newFixture(tmp)
      let hook = f.site / ".git" / "hooks" / "post-checkout"
      writeFile hook, "#!/bin/sh\nexit 0\n"
      makeExecutable hook
      check f.gitNim().code == 0
      check readFile(hook) == "#!/bin/sh\nexit 0\n"
