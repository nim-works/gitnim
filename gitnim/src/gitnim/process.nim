## Run programs, and git in particular, in a given directory. Nothing here
## changes the current directory of the process.

import std/[osproc, streams, strutils, logging]

type
  Output* = object
    code*: int
    output*: string

  Git* = object
    ## git in one directory, with extra configuration for each call
    dir*: string
    config*: seq[string]     ## "key=value" pairs, passed with -c

  GitError* = object of CatchableError

proc ok*(o: Output): bool = o.code == 0

proc execute*(exe: string; args: openArray[string]; dir = ""): Output =
  ## run a program and capture its output, with stderr folded into stdout
  debug exe, " ", args.join(" "), " (in ", dir, ")"
  let p =
    try:
      startProcess(exe, workingDir = dir, args = args,
                   options = {poUsePath, poStdErrToStdOut})
    except OSError as e:
      return Output(code: -1, output: exe & ": " & e.msg)
  try:
    result.output = readAll(p.outputStream)
    result.code = waitForExit(p)
  finally:
    close p

proc interact*(exe: string; args: openArray[string]; dir = ""): int =
  ## run a program attached to our own streams; return its exit code
  debug exe, " ", args.join(" "), " (in ", dir, ")"
  let p = startProcess(exe, workingDir = dir, args = args,
                       options = {poUsePath, poParentStreams})
  try:
    result = waitForExit(p)
  finally:
    close p

proc newGit*(dir: string; config: openArray[string] = []): Git =
  Git(dir: dir, config: @config)

proc at*(g: Git; dir: string): Git =
  ## the same configuration in another directory
  newGit(dir, g.config)

proc arguments(g: Git; args: openArray[string]): seq[string] =
  for pair in g.config:
    result.add "-c"
    result.add pair
  result.add args

proc run*(g: Git; args: openArray[string]): Output =
  ## run git; failure is not an error
  execute("git", g.arguments(args), g.dir)

proc git*(g: Git; args: varargs[string]): string {.discardable.} =
  ## run git and return its output without the final line ending;
  ## raise GitError if git fails
  let o = g.run(args)
  if not o.ok:
    raise newException(GitError, "git " & args.join(" ") & " failed in " &
                       g.dir & ":\n" & o.output)
  result = o.output.strip(leading = false, chars = {'\n', '\r'})

proc succeeds*(g: Git; args: varargs[string]): bool =
  g.run(args).ok

proc show*(g: Git; args: varargs[string]): int {.discardable.} =
  ## run git attached to our own streams
  interact("git", g.arguments(args), g.dir)
