## Tests of the release side: gitnim-admin release, publish, verify.

import std/[unittest, os, strutils]

import gitnim/[release, config, lock]
import fixtures

const
  dated1 = "2026-11-28-version-9-9-" & shaA
  dated2 = "2026-11-29-version-9-9-" & shaB
  dated3 = "2026-11-30-version-9-9-" & "c".repeat(40)

type
  Env = object
    root, tools, origin, community, api, dl, rel: string

proc releaseIni(e: Env): string =
  """
[nightlies]
api = "$1"
source = "linux_x64"

[community]
path = "community"
url = "$2"

[overlay]
README.md = "README.md"
LICENSE = "LICENSE"
.gitignore = "site/gitignore"
bin/git-nim = "site/git-nim.sh"

[channels]
devel = "devel"
version-9-9 = "version-9-9 stable"

[tags]
stable = "stable production release"
""" % [fileUrl(e.api), e.community]

proc publishApi(e: Env; channel, dated: string; tarballs: openArray[string]) =
  ## make the API answer for `latest-<channel>` name `dated`
  writeTree e.api, [
    ("releases/tags/latest-" & channel, aliasJson(dated)),
    ("releases/tags/" & dated, datedJson(dated, tarballs))]

proc tarballs(e: Env; version, sub: string;
              without: openArray[string] = [];
              nimVersion = ""): seq[string] =
  let dir = e.dl / sub
  createDir dir
  for platform in ["linux_x64", "macosx_arm64"]:
    result.add makeTarball(dir, version, platform, without = without,
                           nimVersion = nimVersion)

proc newEnv(root: string): Env =
  result.root = root
  result.api = root / "api"
  result.dl = root / "dl"
  # the community distribution has one branch, which is its default
  result.community = initRepo(root / "community.git", bare = true)
  let work = initRepo(root / "community-work")
  writeTree work, [("README.md", "# dist\n")]
  discard commitAll(work, "dist")
  discard git(work, "push", "-q", result.community, "master:9.9.0")
  discard git(result.community, "symbolic-ref", "HEAD", "refs/heads/9.9.0")
  # the tools
  result.origin = initRepo(root / "origin.git", bare = true)
  result.tools = initRepo(root / "tools")
  writeTree result.tools, [
    ("release.ini", releaseIni(result)),
    ("README.md", "# gitnim\n"),
    ("LICENSE", "MIT\n"),
    ("site/gitignore", "/bin/*\n!/bin/git-nim\n/build/\n"),
    ("site/git-nim.sh", readFile bootstrapPath),
    ("gitnim.nim", "# tool\n")]
  makeExecutable result.tools / "site" / "git-nim.sh"
  discard commitAll(result.tools, "tools")
  discard git(result.tools, "push", "-q", result.origin, "master")
  result.publishApi("version-9-9", dated1, result.tarballs("9.9.1", "one"))
  result.rel = root / "rel"
  discard git(root, "clone", "-q", result.origin, result.rel)

proc options(e: Env): Options = newOptions(e.rel, config = testConfig)

proc changeTools(e: Env; path, content: string) =
  writeTree e.tools, [(path, content)]
  discard commitAll(e.tools, "change " & path)
  discard git(e.tools, "push", "-q", e.origin, "master")

proc tagTarget(dir, tag: string): string =
  git(dir, "rev-parse", tag & "^{commit}")

suite "release":
  test "the first release of a channel":
    withTempDir tmp:
      let e = newEnv(tmp)
      let report = release(e.options, "version-9-9")
      check report.outcome == Released
      check report.branch == "9.9.1"
      let r = e.rel
      check git(r, "symbolic-ref", "--short", "HEAD") == "9.9.1"
      check report.commit == git(r, "rev-parse", "HEAD")
      # no base: the branch starts a new history
      check git(r, "rev-list", "--count", "HEAD") == "1"
      # the tarball without its binaries
      check git(r, "cat-file", "-p", "HEAD:lib/system.nim") == "# system 9.9.1"
      check git(r, "ls-tree", "HEAD", "dist/checksums/checksums.nimble") != ""
      check git(r, "ls-tree", "--name-only", "HEAD", "bin/") == "bin/git-nim"
      check git(r, "ls-tree", "HEAD", "bin/git-nim").startsWith "100755 "
      check git(r, "cat-file", "-p", "HEAD:bin/git-nim") ==
        readFile(bootstrapPath).strip
      # the overlay
      check git(r, "cat-file", "-p", "HEAD:README.md") == "# gitnim"
      check git(r, "cat-file", "-p", "HEAD:LICENSE") == "MIT"
      check git(r, "cat-file", "-p", "HEAD:.gitignore") ==
        "/bin/*\n!/bin/git-nim\n/build/"
      # the lock
      let lock = parseLock git(r, "cat-file", "-p", "HEAD:gitnim.lock")
      check lock.build == dated1
      check lock.version == "9.9.1"
      check lock.assets.len == 2
      check lock.asset("linux_x64").sha256 ==
        sha256sum(e.dl / "one" / "nim-9.9.1-linux_x64.tar.xz")
      # the tools, exactly
      check git(r, "rev-parse", "HEAD:gitnim") ==
        git(e.tools, "rev-parse", "HEAD^{tree}")
      # the community submodule
      let tip = git(e.community, "rev-parse", "9.9.0")
      check git(r, "ls-tree", "HEAD", "community") ==
        "160000 commit " & tip & "\tcommunity"
      check git(r, "config", "--blob", "HEAD:.gitmodules",
                "submodule.community.path") == "community"
      check git(r, "config", "--blob", "HEAD:.gitmodules",
                "submodule.community.url") == e.community
      check git(r, "config", "--blob", "HEAD:.gitmodules",
                "submodule.community.branch") == "9.9.1"
      check git(r, "rev-parse", "refs/gitnim/community/9.9.1") == tip
      # the commit and the tags
      check git(r, "log", "-1", "--format=%s") == "nightly 2026-11-28"
      check git(r, "log", "-1", "--format=%(trailers:key=Nightly,valueonly)") ==
        dated1
      check tagTarget(r, "version-9-9") == report.commit
      check tagTarget(r, "stable") == report.commit
      check git(r, "tag", "-l", "--format=%(contents:subject)", "stable") ==
        "stable production release"
      check git(r, "tag", "-l", "--format=%(contents:subject)",
                "version-9-9") == "version-9-9"
      check git(r, "status", "--porcelain") == ""

  test "nothing changed, so nothing happens":
    withTempDir tmp:
      let e = newEnv(tmp)
      let first = release(e.options, "version-9-9")
      publish(e.options, "version-9-9")
      let second = release(e.options, "version-9-9")
      check second.outcome == Unchanged
      check second.commit == first.commit
      check git(e.rel, "rev-parse", "HEAD") == first.commit

  test "a new build of the same version":
    withTempDir tmp:
      let e = newEnv(tmp)
      let first = release(e.options, "version-9-9")
      publish(e.options, "version-9-9")
      e.publishApi("version-9-9", dated2,
                   e.tarballs("9.9.1", "two", without = ["lib/stale.nim"]))
      let second = release(e.options, "version-9-9")
      check second.outcome == Released
      check second.branch == "9.9.1"
      check git(e.rel, "rev-parse", "HEAD^") == first.commit
      check gitCode(e.rel, "cat-file", "-e", "HEAD:lib/stale.nim") != 0
      check parseLock(git(e.rel, "cat-file", "-p", "HEAD:gitnim.lock")).build ==
        dated2
      check git(e.rel, "log", "-1", "--format=%s") == "nightly 2026-11-29"

  test "a change to the tools makes a release":
    withTempDir tmp:
      let e = newEnv(tmp)
      let first = release(e.options, "version-9-9")
      publish(e.options, "version-9-9")
      e.changeTools("gitnim.nim", "# tool 2\n")
      let second = release(e.options, "version-9-9")
      check second.outcome == Released
      check git(e.rel, "rev-parse", "HEAD^") == first.commit
      check git(e.rel, "cat-file", "-p", "HEAD:gitnim/gitnim.nim") == "# tool 2"

  test "a new version forks from the primary tag":
    withTempDir tmp:
      let e = newEnv(tmp)
      let first = release(e.options, "version-9-9")
      publish(e.options, "version-9-9")
      e.publishApi("version-9-9", dated3, e.tarballs("9.9.2", "three"))
      let second = release(e.options, "version-9-9")
      check second.branch == "9.9.2"
      check git(e.rel, "rev-parse", "HEAD^") == first.commit
      check git(e.rel, "config", "--blob", "HEAD:.gitmodules",
                "submodule.community.branch") == "9.9.2"
      # the community branch of the base is the start of the new one
      check git(e.rel, "rev-parse", "refs/gitnim/community/9.9.2") ==
        git(e.community, "rev-parse", "9.9.1")

  test "a work tree with changes is an error":
    withTempDir tmp:
      let e = newEnv(tmp)
      writeFile e.rel / "README.md", "changed"
      expect ReleaseError:
        discard release(e.options, "version-9-9")
      check git(e.rel, "symbolic-ref", "--short", "HEAD") == "master"
      check readFile(e.rel / "README.md") == "changed"

  test "an unknown channel is an error":
    withTempDir tmp:
      let e = newEnv(tmp)
      expect ValueError:
        discard release(e.options, "version-0-1")

  test "a shallow clone can release":
    withTempDir tmp:
      let e = newEnv(tmp)
      discard release(e.options, "version-9-9")
      publish(e.options, "version-9-9")
      e.publishApi("version-9-9", dated2, e.tarballs("9.9.1", "two"))
      let shallow = tmp / "shallow"
      discard git(tmp, "clone", "-q", "--depth=1", fileUrl(e.origin), shallow)
      let report = release(newOptions(shallow, config = testConfig),
                           "version-9-9")
      check report.outcome == Released
      check git(shallow, "rev-parse", "--is-shallow-repository") == "true"
      check git(shallow, "rev-parse", "HEAD^") ==
        git(e.origin, "rev-parse", "9.9.1")

  test "the channels of the configuration":
    withTempDir tmp:
      let e = newEnv(tmp)
      check channelsJson(readConfig e.options) == """["devel","version-9-9"]"""

suite "publish":
  test "push the branch, the tags and the community branch":
    withTempDir tmp:
      let e = newEnv(tmp)
      let report = release(e.options, "version-9-9")
      publish(e.options, "version-9-9")
      check git(e.origin, "rev-parse", "9.9.1") == report.commit
      check tagTarget(e.origin, "version-9-9") == report.commit
      check tagTarget(e.origin, "stable") == report.commit
      check git(e.community, "rev-parse", "9.9.1") ==
        git(e.community, "rev-parse", "9.9.0")
      # a second publish changes nothing and succeeds
      publish(e.options, "version-9-9")
      check git(e.origin, "rev-parse", "9.9.1") == report.commit

  test "moved tags replace the old ones":
    withTempDir tmp:
      let e = newEnv(tmp)
      discard release(e.options, "version-9-9")
      publish(e.options, "version-9-9")
      e.publishApi("version-9-9", dated3, e.tarballs("9.9.2", "three"))
      let second = release(e.options, "version-9-9")
      publish(e.options, "version-9-9")
      check tagTarget(e.origin, "stable") == second.commit
      check git(e.community, "rev-parse", "9.9.2") ==
        git(e.community, "rev-parse", "9.9.1")

  test "tags that do not point at HEAD are an error":
    withTempDir tmp:
      let e = newEnv(tmp)
      discard release(e.options, "version-9-9")
      discard git(e.rel, "commit", "-q", "--allow-empty", "-m", "stray")
      expect ReleaseError:
        publish(e.options, "version-9-9")
      check gitCode(e.origin, "rev-parse", "--verify", "-q", "9.9.1") != 0

suite "verify":
  test "a good release passes":
    withTempDir tmp:
      let e = newEnv(tmp)
      discard release(e.options, "version-9-9")
      verify(e.options)

  test "a compiler of another version fails":
    withTempDir tmp:
      let e = newEnv(tmp)
      e.publishApi("version-9-9", dated2,
                   e.tarballs("9.9.1", "two", nimVersion = "9.9.0"))
      discard release(e.options, "version-9-9")
      expect ReleaseError:
        verify(e.options)

  test "a release without the compiler sources fails":
    withTempDir tmp:
      let e = newEnv(tmp)
      e.publishApi("version-9-9", dated2,
                   e.tarballs("9.9.1", "two", without = ["compiler/nim.nim"]))
      discard release(e.options, "version-9-9")
      expect ReleaseError:
        verify(e.options)
