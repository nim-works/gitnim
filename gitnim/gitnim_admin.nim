## gitnim-admin: make, check and publish the release branches of gitnim.
## docs/maintaining.md describes the commands.

import std/[os, parseopt, logging, strutils]

import gitnim/[cutelog, release]

const usage = """usage: gitnim-admin COMMAND [options]

commands:
  channels           print the channels as a JSON array
  release CHANNEL    commit the latest nightly of CHANNEL and move its tags;
                     print "released" or "unchanged"
  verify             check the release that is checked out
  publish CHANNEL    push the release, its tags and its community branch

options:
  --repo:DIR         the release clone (default: the current directory)
  --remote:NAME      the remote of the release branches (default: origin)
  --source:REF       the tools tree (default: <remote>/master)
"""

proc main(): int =
  var repo = "."
  var remote = "origin"
  var source = ""
  var words: seq[string]
  for kind, key, value in getopt():
    case kind
    of cmdArgument:
      words.add key
    of cmdLongOption, cmdShortOption:
      case key
      of "repo": repo = value
      of "remote": remote = value
      of "source": source = value
      of "help", "h":
        stdout.write usage
        return 0
      else:
        error "unknown option: ", key
        return 1
    of cmdEnd:
      discard
  let o = newOptions(absolutePath(repo), remote = remote, source = source)
  let command = if words.len > 0: words[0] else: ""
  let arity = if command in ["release", "publish"]: 2 else: 1
  if command notin ["channels", "release", "verify", "publish"] or
      words.len != arity:
    stderr.write usage
    return 1
  case command
  of "channels":
    echo channelsJson(readConfig o)
  of "release":
    echo toLowerAscii($release(o, words[1]).outcome)
  of "verify":
    verify o
  of "publish":
    publish o, words[1]

when isMainModule:
  addHandler newCuteConsoleLogger(when defined(debug): lvlDebug else: lvlInfo)
  try:
    quit main()
  except CatchableError as e:
    error e.msg
    quit 1
