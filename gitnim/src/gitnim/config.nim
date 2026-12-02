## release.ini: what a release fetches, what it copies onto the release
## branch, and which tags follow which upstream channel.

import std/[parsecfg, streams, strutils, tables, json]

type
  Channel* = object
    name*: string          ## an upstream branch, such as devel
    tags*: seq[string]     ## the tags that follow it; the first is primary

  Overlay* = object
    dest*: string          ## a path on the release branch
    source*: string        ## a path in the tools tree

  ReleaseConfig* = object
    api*: string           ## the releases API of the nightlies
    source*: string        ## the platform whose tarball supplies the files
    communityPath*: string
    communityUrl*: string
    overlay*: seq[Overlay]
    channels*: seq[Channel]
    messages*: Table[string, string]

proc primary*(c: Channel): string = c.tags[0]

proc parseReleaseConfig*(text: string): ReleaseConfig =
  let dict = loadConfig(newStringStream(text), "release.ini")
  proc required(section, key: string): string =
    result = dict.getSectionValue(section, key)
    if result == "":
      raise newException(ValueError,
                         "release.ini needs " & section & "." & key)
  result.api = required("nightlies", "api")
  result.source = required("nightlies", "source")
  result.communityPath = required("community", "path")
  result.communityUrl = required("community", "url")
  if dict.hasKey "overlay":
    for dest, source in dict["overlay"].pairs:
      result.overlay.add Overlay(dest: dest, source: source)
  if dict.hasKey "channels":
    for name, tags in dict["channels"].pairs:
      let list = tags.splitWhitespace
      if list.len == 0:
        raise newException(ValueError, "the channel " & name & " has no tags")
      result.channels.add Channel(name: name, tags: list)
  if result.channels.len == 0:
    raise newException(ValueError, "release.ini names no channels")
  if dict.hasKey "tags":
    for tag, message in dict["tags"].pairs:
      result.messages[tag] = message

proc channel*(cfg: ReleaseConfig; name: string): Channel =
  for c in cfg.channels:
    if c.name == name:
      return c
  raise newException(ValueError, "release.ini has no channel " & name)

proc message*(cfg: ReleaseConfig; tag: string): string =
  cfg.messages.getOrDefault(tag, tag)

proc channelsJson*(cfg: ReleaseConfig): string =
  var list = newJArray()
  for c in cfg.channels:
    list.add %c.name
  result = $list
