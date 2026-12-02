import std/[unittest, os]

import gitnim/config
import fixtures

const sample = """
[nightlies]
api = "https://api.example.invalid/repos/x/nightlies"
source = "linux_x64"

[community]
path = "community"
url = "https://example.invalid/dist"

[overlay]
README.md = "README.md"
.gitignore = "site/gitignore"
bin/git-nim = "site/git-nim.sh"

[channels]
devel = "devel"
version-2-4 = "version-2-4 stable latest"

[tags]
stable = "stable production release"
"""

suite "release configuration":
  test "parse every section":
    let cfg = parseReleaseConfig sample
    check cfg.api == "https://api.example.invalid/repos/x/nightlies"
    check cfg.source == "linux_x64"
    check cfg.communityPath == "community"
    check cfg.communityUrl == "https://example.invalid/dist"
    check cfg.overlay == @[
      Overlay(dest: "README.md", source: "README.md"),
      Overlay(dest: ".gitignore", source: "site/gitignore"),
      Overlay(dest: "bin/git-nim", source: "site/git-nim.sh")]
    check cfg.channels.len == 2
    check cfg.channels[0].name == "devel"
    check cfg.channels[1].tags == @["version-2-4", "stable", "latest"]

  test "channels by name, with a primary tag":
    let cfg = parseReleaseConfig sample
    check cfg.channel("version-2-4").primary == "version-2-4"
    expect ValueError:
      discard cfg.channel("version-9-9")

  test "tag messages default to the tag name":
    let cfg = parseReleaseConfig sample
    check cfg.message("stable") == "stable production release"
    check cfg.message("devel") == "devel"

  test "missing settings are errors":
    expect ValueError:
      discard parseReleaseConfig "[channels]\ndevel = \"devel\"\n"

  test "a channel needs a tag":
    expect ValueError:
      discard parseReleaseConfig(sample & "\n[channels]\nempty = \"\"\n")

  test "the channels make a JSON array":
    check channelsJson(parseReleaseConfig sample) ==
      """["devel","version-2-4"]"""

  test "the release.ini of this repository parses":
    let cfg = parseReleaseConfig readFile(repoRoot / "release.ini")
    check cfg.channels.len > 0
    check cfg.communityPath == "community"
