import std/[unittest, strutils]

import gitnim/submodules

proc repeatSha(digit: string): string = digit.repeat(40)

suite "submodule status":
  test "parse each status":
    let text = "-" & "1".repeatSha & " zeta\n" &
               "+" & "2".repeatSha & " alpha (heads/master)\n" &
               " " & "3".repeatSha & " beta (v1.0)\n" &
               "U" & "4".repeatSha & " gamma\n"
    let modules = parseStatus text
    check modules.len == 4
    # sorted by path
    check modules[0] == Module(status: OutOfDate, sha: "2".repeatSha,
                               path: "alpha")
    check modules[1].status == UpToDate
    check modules[2].status == Conflict
    check modules[3] == Module(status: Missing, sha: "1".repeatSha,
                               path: "zeta")

  test "ignore empty output":
    check parseStatus("").len == 0
    check parseStatus("\n").len == 0

  test "reject a strange line":
    expect ValueError:
      discard parseStatus "?abc zeta\n"

suite "gitmodules":
  test "parse git config --list output":
    let text = """submodule.community.path=community
submodule.community.url=https://example.invalid/dist
submodule.community.branch=2.4.3
submodule.odd name.path=odd/path
submodule.odd name.url=../odd
"""
    let subs = parseGitmodules text
    check subs.len == 2
    check subs[0] == Submodule(name: "community", path: "community",
                               url: "https://example.invalid/dist",
                               branch: "2.4.3")
    check subs[1] == Submodule(name: "odd name", path: "odd/path",
                               url: "../odd", branch: "")

  test "ignore other keys":
    check parseGitmodules("core.bare=false\n").len == 0

suite "attic":
  test "restore listed modules from the attic":
    let plan = planAttic(modules = ["alpha", "beta"], tracked = ["alpha",
                         "beta"], present = ["alpha"], attic = ["beta",
                         "gamma"])
    check plan.restore == @["beta"]
    check plan.stash.len == 0

  test "stash what the distribution does not track":
    let plan = planAttic(modules = ["alpha"], tracked = ["alpha", "vendored"],
                         present = ["alpha", "beta", "vendored", ".attic",
                                    ".github"], attic = [])
    check plan.restore.len == 0
    check plan.stash == @["beta"]

  test "a module that is neither present nor in the attic needs no plan":
    let plan = planAttic(modules = ["alpha"], tracked = ["alpha"],
                         present = [], attic = [])
    check plan.restore.len == 0
    check plan.stash.len == 0
