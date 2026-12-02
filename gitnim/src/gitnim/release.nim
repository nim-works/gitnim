## The commands of gitnim-admin: make a release branch from an upstream
## nightly, check it, and publish it. docs/maintaining.md is the spec.

import std/[os, strutils, tempfiles, logging]

import process, config, lock, nightly, submodules

export config.channelsJson

type
  Options* = object
    git*: Git              ## the release clone
    remote*: string        ## the remote of the release branches
    source*: string        ## the rev of the tools tree

  Outcome* = enum
    Released
    Unchanged

  Report* = object
    outcome*: Outcome
    branch*: string
    commit*: string
    build*: Build

  ReleaseError* = object of CatchableError

proc newOptions*(repo: string; remote = "origin"; source = "";
                 config: openArray[string] = []): Options =
  Options(git: newGit(repo, config), remote: remote,
          source: if source == "": remote & "/master" else: source)

proc fail(why: string) {.noreturn.} =
  raise newException(ReleaseError, why)

proc root(o: Options): string = o.git.dir

proc readConfig*(o: Options): ReleaseConfig =
  parseReleaseConfig o.git.git("cat-file", "blob", o.source & ":release.ini")

proc blob(o: Options; path: string): string =
  ## the exact content of a file in the tools tree
  let found = o.git.run(["cat-file", "blob", o.source & ":" & path])
  if not found.ok:
    fail "the tools have no " & path
  result = found.output

proc fetch(o: Options; url: string; refspecs: varargs[string]) =
  var args = @["fetch", "--quiet", "--no-tags"]
  if url == o.remote and
      o.git.git("rev-parse", "--is-shallow-repository") == "true":
    args.add "--depth=1"
  o.git.git(args & @[url] & @refspecs)

proc remoteRef(o: Options; url, name: string): string =
  ## the commit of a ref at `url`, or "" if it has no such ref
  for line in o.git.git("ls-remote", url, name).splitLines:
    let words = line.splitWhitespace
    if words.len == 2 and words[1] == name:
      return words[0]

proc defaultBranch(o: Options; url: string): string =
  for line in o.git.git("ls-remote", "--symref", url, "HEAD").splitLines:
    if line.startsWith "ref: refs/heads/":
      return line["ref: refs/heads/".len .. ^1].splitWhitespace[0]
  fail url & " has no default branch"

proc fetchSource(o: Options) =
  let prefix = o.remote & "/"
  if o.source.startsWith prefix:
    let branch = o.source[prefix.len .. ^1]
    o.fetch(o.remote, "+refs/heads/" & branch & ":refs/remotes/" &
            o.remote & "/" & branch)

proc clearWorkTree(o: Options) =
  for kind, path in walkDir(o.root):
    if lastPathPart(path) == ".git":
      continue
    if kind == pcDir:
      removeDir path
    else:
      removeFile path

proc base(o: Options; branch, primary: string): tuple[commit: string;
                                                     isBranch: bool] =
  ## the commit that the release builds upon, if any
  if o.remoteRef(o.remote, "refs/heads/" & branch) != "":
    o.fetch(o.remote, "+refs/heads/" & branch & ":refs/remotes/" & o.remote &
            "/" & branch)
    return (o.git.git("rev-parse", o.remote & "/" & branch), true)
  if o.remoteRef(o.remote, "refs/tags/" & primary) != "":
    o.fetch(o.remote, "+refs/tags/" & primary & ":refs/tags/" & primary)
    return (o.git.git("rev-parse", primary & "^{commit}"), false)

proc communityCommit(o: Options; cfg: ReleaseConfig; branch,
                     base: string): string =
  ## fetch the community branch for the release to a local ref
  let url = cfg.communityUrl
  var source = ""
  if o.remoteRef(url, "refs/heads/" & branch) != "":
    source = branch
  elif base != "":
    for sub in o.git.submodules(base):
      if sub.url == url and sub.branch != "":
        source = sub.branch
  if source == "":
    source = o.defaultBranch(url)
  let local = "refs/gitnim/community/" & branch
  o.git.git("fetch", "--quiet", "--no-tags", url,
            "+refs/heads/" & source & ":" & local)
  result = o.git.git("rev-parse", local)

proc writeOverlay(o: Options; cfg: ReleaseConfig) =
  for item in cfg.overlay:
    let dest = o.root / item.dest
    createDir parentDir(dest)
    writeFile dest, o.blob(item.source)
    let mode = o.git.git("ls-tree", o.source, "--", item.source)
    if mode.startsWith "100755 ":
      setFilePermissions dest, getFilePermissions(dest) +
        {fpUserExec, fpGroupExec, fpOthersExec}

proc unpackSource(cfg: ReleaseConfig; lock: Lock; temp: string): string =
  ## download, check and unpack the tarball that supplies the files
  let asset = lock.asset(cfg.source)
  let tarball = temp / "source.tar.xz"
  info "downloading ", asset.url
  download asset.url, tarball
  if sha256(tarball) != asset.sha256:
    fail "the digest of " & asset.url & " differs from the release"
  result = unpack(tarball, temp / "unpacked")
  if versionOf(result) != lock.version:
    fail asset.url & " holds " & lastPathPart(result) & ", not nim-" &
         lock.version
  removeDir result / "bin"

proc release*(o: Options; channel: string): Report =
  if o.git.git("status", "--porcelain") != "":
    fail o.root & " has changes; release from a clean clone"
  o.fetchSource()
  let cfg = o.readConfig()
  let ch = cfg.channel(channel)
  let build = aliasTarget fetchText(cfg.api & "/releases/tags/latest-" &
                                    channel)
  let lock = lockFrom(fetchText(cfg.api & "/releases/tags/" & build.tag),
                      build)
  let branch = lock.version
  info channel, " is ", build.tag, ", nim-", branch
  result = Report(branch: branch, build: build)

  let temp = createTempDir("gitnim-release-", "")
  defer: removeDir temp
  let files = unpackSource(cfg, lock, temp)
  let (base, isBranch) = o.base(branch, ch.primary)
  let community = o.communityCommit(cfg, branch, base)
  let tools = o.git.git("rev-parse", o.source & "^{tree}")

  # point the branch at its base, or make it an orphan, without a checkout
  if base != "":
    o.git.git("update-ref", "refs/heads/" & branch, base)
  else:
    discard o.git.run(["update-ref", "-d", "refs/heads/" & branch])
  o.git.git("symbolic-ref", "HEAD", "refs/heads/" & branch)
  o.git.git("read-tree", "--empty")
  o.clearWorkTree()

  # the tarball, the overlay, the lock, the tools and the community
  let copied = execute("cp", ["-a", files & "/.", o.root])
  if not copied.ok:
    fail "unable to copy the release files: " & copied.output
  o.writeOverlay(cfg)
  writeFile o.root / "gitnim.lock", $lock
  let path = cfg.communityPath
  o.git.git("config", "-f", ".gitmodules", "submodule." & path & ".path",
            path)
  o.git.git("config", "-f", ".gitmodules", "submodule." & path & ".url",
            cfg.communityUrl)
  o.git.git("config", "-f", ".gitmodules", "submodule." & path & ".branch",
            branch)
  o.git.git("add", "--all")
  o.git.git("read-tree", "--prefix=gitnim/", "-u", tools)
  o.git.git("update-index", "--add", "--cacheinfo",
            "160000," & community & "," & path)
  # an uninitialized submodule is an empty directory, as after a checkout
  createDir o.root / path

  let tree = o.git.git("write-tree")
  if isBranch and tree == o.git.git("rev-parse", base & "^{tree}"):
    info branch, " has not changed"
    result.outcome = Unchanged
    result.commit = base
    return
  o.git.git("commit", "--quiet", "--no-verify",
            "--message=nightly " & build.date,
            "--message=Nightly: " & build.tag)
  result.outcome = Released
  result.commit = o.git.git("rev-parse", "HEAD")
  for tag in ch.tags:
    o.git.git("tag", "--force", "--annotate", tag,
              "--message=" & cfg.message(tag), result.commit)
  info "released ", branch, " as ", result.commit

proc publish*(o: Options; channel: string) =
  let cfg = o.readConfig()
  let ch = cfg.channel(channel)
  let head = o.git.git("rev-parse", "HEAD")
  if not o.git.succeeds("symbolic-ref", "--quiet", "HEAD"):
    fail "HEAD is not a branch"
  let branch = o.git.git("symbolic-ref", "--short", "HEAD")
  for tag in ch.tags:
    if not o.git.succeeds("rev-parse", "--verify", "--quiet",
                          tag & "^{commit}") or
        o.git.git("rev-parse", tag & "^{commit}") != head:
      fail "the tag " & tag & " does not point at HEAD; release first"
  for sub in o.git.submodules("HEAD"):
    if sub.url != cfg.communityUrl:
      continue
    if o.remoteRef(sub.url, "refs/heads/" & sub.branch) == "":
      let sha = o.git.git("ls-tree", "HEAD", "--", sub.path).splitWhitespace[2]
      info "creating the branch ", sub.branch, " of ", sub.url
      o.git.git("push", "--quiet", sub.url, sha & ":refs/heads/" & sub.branch)
  o.git.git("push", "--quiet", o.remote, "HEAD:refs/heads/" & branch)
  var tags: seq[string]
  for tag in ch.tags:
    tags.add "refs/tags/" & tag
  o.git.git(@["push", "--quiet", "--force", o.remote] & tags)
  info "published ", branch, " and ", ch.tags.join(", ")

proc verify*(o: Options) =
  let root = o.root
  let script = root / "bin" / "git-nim"
  proc check(what: string; o: Output) =
    if not o.ok:
      fail what & " failed:\n" & o.output
  check "materialize", execute("sh", [script, "--materialize"], root)
  let lock = parseLock readFile(root / "gitnim.lock")
  let version = execute(root / "bin" / "nim", ["--version"], root)
  check "nim --version", version
  if lock.version notin version.output.splitLines[0].splitWhitespace:
    fail "the compiler is not version " & lock.version & ": " &
         version.output.splitLines[0]
  check "nim check", execute(root / "bin" / "nim",
                             ["check", "--hints:off", "compiler/nim.nim"],
                             root)
  check "git-nim --help", execute("sh", [script, "--help"], root)
  info "verified ", lock.version
