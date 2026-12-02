## A fake gitnim site: an upstream with two lock-based release branches
## (9.9.1 and 9.9.2), one legacy branch (1.0.0), a community distribution
## with real submodules, and a clone of the upstream at 9.9.1.

import std/[os, strutils]

import fixtures

const
  build1* = "2026-11-28-devel-" & shaA
  build2* = "2026-11-29-devel-" & shaB
  siteIgnore* = "/bin/*\n!/bin/git-nim\n/build/\n"

type
  Fixture* = object
    root*: string       ## the temporary directory
    upstream*: string   ## the origin of the site
    community*: string  ## the origin of the distribution
    site*: string       ## a clone of upstream at 9.9.1
    tarball1*, tarball2*: string
    c1*, c2*: string    ## community commits for 9.9.1 and 9.9.2

proc moduleRepo(root, name: string): string =
  result = initRepo(root / "mods" / name)
  writeTree result, [(name & ".nim", "# " & name & "\n")]
  discard commitAll(result, name)

proc makeCommunity(f: var Fixture) =
  let alpha = moduleRepo(f.root, "alpha")
  let beta = moduleRepo(f.root, "beta")
  let gamma = moduleRepo(f.root, "gamma")
  let c = initRepo(f.root / "community")
  f.community = c
  writeTree c, [("vendored/v.nim", "# vendored\n")]
  discard git(c, "add", "-A")
  addGitlink c, "alpha", git(alpha, "rev-parse", "HEAD"), alpha, ""
  addGitlink c, "beta", git(beta, "rev-parse", "HEAD"), beta, ""
  f.c1 = commitIndex(c, "community 9.9.1")
  discard git(c, "branch", "9.9.1")
  discard git(c, "branch", "1.0.0")
  discard git(c, "rm", "-q", "-r", "vendored")
  discard git(c, "rm", "-q", "--cached", "beta")
  discard git(c, "config", "-f", ".gitmodules", "--remove-section",
              "submodule.beta")
  addGitlink c, "gamma", git(gamma, "rev-parse", "HEAD"), gamma, ""
  f.c2 = commitIndex(c, "community 9.9.2")
  discard git(c, "branch", "9.9.2")

proc clearWorkTree(dir: string) =
  for kind, path in walkDir(dir):
    if lastPathPart(path) != ".git":
      if kind in {pcDir, pcLinkToDir}:
        removeDir path
      else:
        removeFile path

proc lockBranch(f: Fixture; branch, version, build, tarball, community,
                tool: string) =
  let u = f.upstream
  clearWorkTree u
  discard git(u, "rm", "-q", "-r", "--cached", "--ignore-unmatch", ".")
  writeTree u, [
    ("lib/system.nim", "# system " & version & "\n"),
    ("compiler/nim.nim", "# compiler\n"),
    ("dist/checksums/checksums.nimble", "# checksums\n"),
    ("gitnim/gitnim.nim", tool),
    ("gitnim.lock", lockText(build, version, tarball)),
    (".gitignore", siteIgnore),
    ("bin/git-nim", readFile bootstrapPath)]
  makeExecutable u / "bin" / "git-nim"
  discard git(u, "add", "-A")
  addGitlink u, "community", community, f.community, version
  discard commitIndex(u, "release " & version)

proc makeUpstream(f: var Fixture) =
  let u = initRepo(f.root / "upstream")
  f.upstream = u
  writeTree u, [("README.md", "# tools\n")]
  discard commitAll(u, "master")
  discard git(u, "checkout", "-q", "-b", "9.9.1")
  lockBranch f, "9.9.1", "9.9.1", build1, f.tarball1, f.c1, "# tool 1\n"
  discard git(u, "checkout", "-q", "-b", "9.9.2")
  lockBranch f, "9.9.2", "9.9.2", build2, f.tarball2, f.c2, "# tool 1\n"
  # a legacy branch carries its binary and a dist submodule
  discard git(u, "checkout", "-q", "--orphan", "1.0.0")
  clearWorkTree u
  discard git(u, "rm", "-q", "-r", "--cached", "--ignore-unmatch", ".")
  writeTree u, [
    ("lib/system.nim", "# system 1.0.0\n"),
    ("gitnim/gitnim.nim", "# old tool\n"),
    (".gitignore", "bin/git-nim\n"),
    ("bin/nim", fakeNim("1.0.0"))]
  makeExecutable u / "bin" / "nim"
  discard git(u, "add", "-A")
  addGitlink u, "dist", f.c1, f.community, "1.0.0"
  discard commitIndex(u, "legacy 1.0.0")
  discard git(u, "tag", "-a", "devel", "-m", "devel", "9.9.1")
  discard git(u, "checkout", "-q", "master")

proc newFixture*(root: string): Fixture =
  result.root = root
  createDir root / "dl"
  result.tarball1 = makeTarball(root / "dl", "9.9.1", "linux_x64",
                                extra = [("bin/oldtool", "#!/bin/sh\n")])
  result.tarball2 = makeTarball(root / "dl", "9.9.2", "linux_x64")
  makeCommunity result
  makeUpstream result
  result.site = root / "site"
  discard git(root, "clone", "-q", "-b", "9.9.1", result.upstream,
              result.site)

proc nimVersion*(f: Fixture): string =
  ## the version that bin/nim of the site reports
  strip cmd(f.site / "bin" / "nim", ["--version"], f.site).output

proc status*(f: Fixture): string =
  git(f.site, "status", "--porcelain")

proc materialize*(f: Fixture; args: varargs[string]): tuple[output: string;
                                                         code: int] =
  cmd("sh", @[f.site / "bin" / "git-nim", "--materialize"] & @args, f.site,
      allowFailure = true)
