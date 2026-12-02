## Submodules: the ones that a commit records, and the modules of a
## distribution, which move to and from its attic as branches change.

import std/[os, strutils, algorithm, logging]

import process

const attic* = ".attic"

type
  Status* = enum
    Missing     ## not initialized
    OutOfDate   ## checked out at another commit
    UpToDate
    Conflict    ## a merge conflict

  Module* = object
    ## a line of `git submodule status`
    status*: Status
    sha*: string
    path*: string

  Submodule* = object
    ## an entry of .gitmodules
    name*, path*, url*, branch*: string

  AtticPlan* = object
    restore*: seq[string]    ## move back from the attic
    stash*: seq[string]      ## move into the attic

proc parseStatus*(text: string): seq[Module] =
  ## parse `git submodule status`; the result is sorted by path
  for line in text.splitLines:
    if line.strip == "":
      continue
    let status =
      case line[0]
      of '-': Missing
      of '+': OutOfDate
      of ' ': UpToDate
      of 'U': Conflict
      else:
        raise newException(ValueError, "strange submodule status: " & line)
    let rest = line[1 .. ^1]
    let space = rest.find(' ')
    if space < 0:
      raise newException(ValueError, "strange submodule status: " & line)
    var path = rest[space + 1 .. ^1]
    let describe = path.rfind(" (")
    if describe >= 0 and path.endsWith(")"):
      path.setLen describe
    result.add Module(status: status, sha: rest[0 ..< space], path: path)
  result.sort(proc (a, b: Module): int = cmp(a.path, b.path))

proc parseGitmodules*(text: string): seq[Submodule] =
  ## parse the output of `git config --list` for a .gitmodules file
  const prefix = "submodule."
  for line in text.splitLines:
    let eq = line.find('=')
    if not line.startsWith(prefix) or eq < 0:
      continue
    let full = line[prefix.len ..< eq]
    let dot = full.rfind('.')
    if dot <= 0:
      continue
    let (name, key, value) = (full[0 ..< dot], full[dot + 1 .. ^1],
                              line[eq + 1 .. ^1])
    var index = -1
    for i, s in result:
      if s.name == name:
        index = i
    if index < 0:
      result.add Submodule(name: name)
      index = result.high
    case key
    of "path": result[index].path = value
    of "url": result[index].url = value
    of "branch": result[index].branch = value
    else: discard

proc planAttic*(modules, tracked, present, attic: openArray[string]):
    AtticPlan =
  ## what to restore from the attic and what to stash in it.
  ## `present` holds the directories that are not empty.
  for m in modules:
    if m notin present and m in attic:
      result.restore.add m
  for p in present:
    if not p.startsWith(".") and p notin modules and p notin tracked:
      result.stash.add p

proc submodules*(g: Git; rev = "HEAD"): seq[Submodule] =
  ## the submodules that `rev` records; none if it has no .gitmodules
  if not g.succeeds("cat-file", "-e", rev & ":.gitmodules"):
    return
  parseGitmodules g.git("config", "--blob", rev & ":.gitmodules", "--list")

proc isGitlink*(g: Git; rev, path: string): bool =
  ## true if `rev` records a submodule at `path`
  g.git("ls-tree", rev, "--", path).startsWith "160000 "

proc directories(dir: string): seq[string] =
  ## the directories in `dir` that are not empty
  for kind, path in walkDir(dir):
    if kind == pcDir:
      for _ in walkDir(path):
        result.add lastPathPart(path)
        break

proc update(g: Git; paths: seq[string]; network: bool) =
  if paths.len == 0:
    return
  if not network:
    if g.succeeds(@["submodule", "update", "--init", "--no-fetch", "--"] &
                  paths):
      return
    notice "some modules need the network"
  g.git(@["submodule", "update", "--init", "--depth=1", "--"] & paths)

proc hideAttic(g: Git) =
  ## exclude the attic in the local configuration of the distribution, so
  ## that it is not untracked content
  let exclude = g.git("rev-parse", "--path-format=absolute", "--git-path",
                      "info/exclude")
  let line = "/" & attic & "/"
  if fileExists(exclude) and line in readFile(exclude).splitLines:
    return
  createDir parentDir(exclude)
  let f = open(exclude, fmAppend)
  try:
    f.writeLine line
  finally:
    close f

proc toggle*(g: Git; network: bool) =
  ## bring the modules of the distribution at `g.dir` in step with its
  ## commit, and hide the directories that it does not list
  if not (dirExists(g.dir / ".git") or fileExists(g.dir / ".git")):
    return
  var modules: seq[string]
  for m in parseStatus g.git("submodule", "status"):
    modules.add m.path
  let tracked = g.git("ls-tree", "--name-only", "HEAD").splitLines
  let plan = planAttic(modules, tracked, directories(g.dir),
                       directories(g.dir / attic))
  for name in plan.restore:
    debug "restore ", name, " from ", attic
    removeDir g.dir / name
    moveDir g.dir / attic / name, g.dir / name
  var missing, stale: seq[string]
  for m in parseStatus g.git("submodule", "status"):
    case m.status
    of Missing: missing.add m.path
    of OutOfDate, Conflict: stale.add m.path
    of UpToDate: discard
  update(g, missing, network = true)
  update(g, stale, network = network)
  if plan.stash.len > 0:
    hideAttic g
  for name in plan.stash:
    debug "stash ", name, " in ", attic
    createDir g.dir / attic
    removeDir g.dir / attic / name
    moveDir g.dir / name, g.dir / attic / name
