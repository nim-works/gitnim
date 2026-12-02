import std/[unittest, os, strutils, json]

import gitnim/[nightly, lock]
import fixtures

const
  sha = "ba8bda074a9383e6c5f60b93f787765b035d36e7"
  dated = "2026-11-29-version-2-4-" & sha

suite "builds":
  test "parse a dated release tag":
    let build = parseBuild dated
    check build.tag == dated
    check build.date == "2026-11-29"
    check build.branch == "version-2-4"
    check build.sha == sha

  test "parse a devel release tag":
    let build = parseBuild("2026-11-30-devel-" & sha)
    check build.branch == "devel"

  test "reject a malformed tag":
    for bad in ["latest-devel", "2026-11-29-devel", "2026-11-29-" & sha,
                "20261129-devel-" & sha, "2026-11-29-devel-" & sha[0..38]]:
      expect ValueError:
        discard parseBuild bad

  test "the alias names its dated release":
    check aliasTarget(aliasJson(dated)) == parseBuild(dated)

  test "an alias without a dated release is an error":
    expect ValueError:
      discard aliasTarget($ %*{"body": "nothing here"})

suite "locks from releases":
  test "assets make the lock":
    withTempDir tmp:
      var paths: seq[string]
      for platform in ["linux_x64", "macosx_arm64"]:
        paths.add makeTarball(tmp, "2.4.3", platform)
      # neither the source tarball nor windows archives belong in a lock
      let source = tmp / "nim-2.4.3.tar.xz"
      let zip = tmp / "nim-2.4.3-windows_x64.zip"
      writeFile source, "source"
      writeFile zip, "zip"
      let lock = lockFrom(datedJson(dated, paths & @[source, zip]),
                          parseBuild dated)
      check lock.build == dated
      check lock.version == "2.4.3"
      check lock.assets.len == 2
      check lock.asset("linux_x64").sha256 == sha256sum(paths[0])
      check lock.asset("linux_x64").url == fileUrl(paths[0])
      check lock.asset("macosx_arm64").url == fileUrl(paths[1])

  test "assets that disagree on the version are an error":
    withTempDir tmp:
      let a = makeTarball(tmp, "2.4.3", "linux_x64")
      let b = makeTarball(tmp, "2.4.4", "macosx_arm64")
      expect ValueError:
        discard lockFrom(datedJson(dated, [a, b]), parseBuild dated)

  test "a release without tarballs is an error":
    expect ValueError:
      discard lockFrom(datedJson(dated, []), parseBuild dated)

suite "downloads":
  test "fetch text from a url":
    withTempDir tmp:
      writeFile tmp / "answer", "forty-two"
      check fetchText(fileUrl(tmp / "answer")) == "forty-two"

  test "download, digest and unpack a tarball":
    withTempDir tmp:
      let tarball = makeTarball(tmp, "9.9.1", "linux_x64")
      let copy = tmp / "copy.tar.xz"
      download fileUrl(tarball), copy
      check sha256(copy) == sha256sum(tarball)
      let root = unpack(copy, tmp / "out")
      check root == tmp / "out" / "nim-9.9.1"
      check fileExists(root / "lib" / "system.nim")
      check versionOf(root) == "9.9.1"

  test "a failed download is an error":
    withTempDir tmp:
      expect IOError:
        download fileUrl(tmp / "missing"), tmp / "copy"

  test "a tarball must hold exactly one nim directory":
    withTempDir tmp:
      createDir tmp / "stage" / "nim-1.0.0"
      createDir tmp / "stage" / "other"
      writeFile tmp / "stage" / "other" / "x", "x"
      writeFile tmp / "stage" / "nim-1.0.0" / "x", "x"
      discard cmd("tar", ["-cJf", tmp / "two.tar.xz", "nim-1.0.0", "other"],
                  tmp / "stage")
      expect ValueError:
        discard unpack(tmp / "two.tar.xz", tmp / "out")
