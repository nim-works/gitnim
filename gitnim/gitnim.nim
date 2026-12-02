## git-nim: list the Nim releases of a gitnim site and switch between
## them. bin/git-nim builds this program as bin/.git-nim and runs it.

import std/[os, logging]

import gitnim/[cutelog, process, site]

const usage = """usage: git nim [REF]

Without REF, fetch the releases, update the community distribution, and
list the branches and tags. With REF, switch to that release.
"""

proc main(args: seq[string]): int =
  if args.len > 1:
    stderr.write usage
    return 1
  if args.len == 1 and args[0] in ["-h", "--help"]:
    stdout.write usage
    return 0
  # the program lives in the bin/ directory of the site
  let root = parentDir getAppDir()
  if not (dirExists(root / ".git") or fileExists(root / ".git")):
    error root, " is not a git repository"
    return 1
  let s = newSite(root)
  if args.len == 0:
    refresh s
    info "specify a branch or a tag; eg. `git nim 2.4.3` or `git nim devel`:"
    s.git.show("branch", "--all", "--sort=version:refname", "--verbose")
    s.git.show("tag", "--list", "-n1", "--sort=version:refname")
  else:
    switch s, args[0]
    result = interact(root / "bin" / "nim", ["--version"], root)

when isMainModule:
  addHandler newCuteConsoleLogger(when defined(debug): lvlDebug else: lvlInfo)
  try:
    quit main(commandLineParams())
  except CatchableError as e:
    error e.msg
    quit 1
