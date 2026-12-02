## Tests of the git-nim program against the fake site.

import std/[unittest, os, strutils]

import gitnim/site
import fixtures, sitefixture

proc open(f: Fixture): Site = newSite(f.site, testConfig)

proc installed(f: Fixture): string =
  ## the community submodule of the site, not its origin
  f.site / "community"

proc head(dir: string): string = git(dir, "rev-parse", "HEAD")

suite "switch":
  test "switch between lock branches":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.1"
      check f.nimVersion.contains "9.9.1"
      check fileExists(f.site / "bin" / "oldtool")
      s.switch "9.9.2"
      check f.nimVersion.contains "9.9.2"
      check not fileExists(f.site / "bin" / "oldtool")
      check readFile(f.site / "lib" / "system.nim").contains "9.9.2"
      check f.status == ""

  test "switch back without the network":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.1"
      s.switch "9.9.2"
      removeFile f.tarball1
      removeFile f.tarball2
      s.switch "9.9.1"
      check f.nimVersion.contains "9.9.1"

  test "the community follows the recorded commit":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.1"
      check head(f.installed) == f.c1
      check fileExists(f.installed / "alpha" / "alpha.nim")
      check fileExists(f.installed / "beta" / "beta.nim")
      s.switch "9.9.2"
      check head(f.installed) == f.c2
      check fileExists(f.installed / "gamma" / "gamma.nim")
      check not dirExists(f.installed / "beta")
      check fileExists(f.installed / ".attic" / "beta" / "beta.nim")

  test "a module comes back from the attic":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.1"
      writeFile f.installed / "beta" / "marker", "here"
      s.switch "9.9.2"
      s.switch "9.9.1"
      check fileExists(f.installed / "beta" / "marker")
      check not dirExists(f.installed / ".attic" / "beta")

  test "a tracked directory never goes to the attic":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.1"
      check fileExists(f.installed / "vendored" / "v.nim")
      check not dirExists(f.installed / ".attic" / "vendored")
      check git(f.installed, "status", "--porcelain") == ""

  test "cross to a legacy branch and back":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.1"
      s.switch "1.0.0"
      check f.nimVersion.contains "1.0.0"
      # the legacy dist submodule replaces the tracked dist/
      check fileExists(f.site / "dist" / ".git")
      check head(f.site / "dist") == f.c1
      # legacy branches ignore bin/git-nim; it must still exist
      check readFile(f.site / "bin" / "git-nim") == readFile(bootstrapPath)
      check git(f.site, "status", "--porcelain", "--untracked-files=no") == ""
      s.switch "9.9.1"
      check f.nimVersion.contains "9.9.1"
      check not fileExists(f.site / "dist" / ".git")
      check fileExists(f.site / "dist" / "checksums" / "checksums.nimble")
      check head(f.installed) == f.c1
      check f.status == ""

  test "a tag names a release":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.2"
      s.switch "devel"
      check f.nimVersion.contains "9.9.1"

  test "an unknown ref is an error and changes nothing":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.1"
      let before = head(f.site)
      expect ValueError:
        s.switch "nonesuch"
      check head(f.site) == before
      check f.nimVersion.contains "9.9.1"

suite "refresh":
  test "fetch moved tags and move the community to its branch":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      s.switch "9.9.1"
      # upstream moves a tag and the distribution grows
      discard git(f.upstream, "tag", "-f", "-a", "devel", "-m", "devel",
                  "9.9.2")
      discard git(f.community, "checkout", "-q", "9.9.1")
      writeFile f.community / "new.txt", "new"
      discard git(f.community, "add", "new.txt")
      let tip = commitIndex(f.community, "grow")
      s.refresh()
      check git(f.site, "rev-parse", "devel^{commit}") ==
        git(f.upstream, "rev-parse", "9.9.2")
      check head(f.installed) == tip
      check fileExists(f.installed / "new.txt")
      check f.nimVersion.contains "9.9.1"

  test "refresh materializes the binaries":
    withTempDir tmp:
      let f = newFixture(tmp)
      let s = f.open
      check not fileExists(f.site / "bin" / "nim")
      s.refresh()
      check f.nimVersion.contains "9.9.1"
