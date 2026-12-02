## A site is a clone of gitnim that holds a Nim installation. These are
## the operations of `git nim`: refresh, and switch to another release.

import std/[os, logging]

import process, submodules

const
  bootstrap* = staticRead("../../site/git-nim.sh")
  lockFile* = "gitnim.lock"
  script = "bin" / "git-nim"

type
  Site* = object
    git*: Git

  SiteError* = object of CatchableError

proc newSite*(root: string; config: openArray[string] = []): Site =
  Site(git: newGit(root, config))

proc root*(s: Site): string = s.git.dir

proc materialize*(s: Site) =
  ## put the binaries that the lock names into bin/
  if not fileExists(s.root / lockFile):
    return
  let o = execute("sh", [s.root / script, "--materialize"], s.root)
  if not o.ok:
    raise newException(SiteError, o.output)

proc keepBootstrap(s: Site) =
  ## a legacy branch does not track bin/git-nim; write it, so that
  ## `git nim` keeps working there
  if s.git.succeeds("ls-files", "--error-unmatch", "--", script):
    return
  createDir s.root / "bin"
  writeFile s.root / script, bootstrap
  setFilePermissions s.root / script,
    {fpUserRead, fpUserWrite, fpUserExec, fpGroupRead, fpGroupExec,
     fpOthersRead, fpOthersExec}

proc distributions(s: Site; network: bool) =
  ## update each submodule and toggle its modules; with the network, each
  ## submodule moves to the tip of its branch
  for sub in s.git.submodules:
    info "updating ", sub.path, "..."
    if network:
      s.git.git("submodule", "update", "--init", "--remote", "--", sub.path)
    else:
      s.git.git("submodule", "update", "--init", "--", sub.path)
    toggle(s.git.at(s.root / sub.path), network = network)

proc refresh*(s: Site) =
  ## fetch releases and moved tags, then update the distributions
  info "refreshing the available Nim releases..."
  s.git.git("fetch", "--all", "--prune", "--tags", "--force")
  materialize s
  distributions(s, network = true)

proc resolve(s: Site; target: string): string =
  ## a rev for `target`: itself if it names a commit, otherwise the one
  ## remote branch of that name, which `git checkout` will track
  if s.git.succeeds("rev-parse", "--verify", "--quiet", target & "^{commit}"):
    return target
  let remote = s.git.git("for-each-ref", "--format=%(refname)",
                         "refs/remotes/*/" & target)
  if remote == "" or '\n' in remote:
    raise newException(ValueError, target & " names no release")
  result = remote

proc switch*(s: Site; target: string) =
  ## check out another release with as little network use as possible
  let rev = s.resolve(target)
  # a submodule that the target does not record must give way, as the
  # target may track files at its path
  for sub in s.git.submodules:
    if not s.git.isGitlink(rev, sub.path):
      debug "deinit ", sub.path
      s.git.git("submodule", "deinit", "--force", "--quiet", "--", sub.path)
  s.git.git("checkout", "--quiet", target)
  keepBootstrap s
  materialize s
  distributions(s, network = false)
