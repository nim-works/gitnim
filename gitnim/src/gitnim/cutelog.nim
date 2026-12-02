## A console logger that writes to stderr, in color when stderr is a
## terminal, so that stdout carries only the output of commands.

import std/[logging, terminal, strutils]

export logging

type
  CuteConsoleLogger* = ref object of Logger

proc color(level: Level): ForegroundColor =
  case level
  of lvlFatal, lvlError: fgRed
  of lvlWarn: fgYellow
  of lvlNotice: fgCyan
  of lvlInfo: fgGreen
  of lvlDebug: fgBlue
  of lvlAll, lvlNone: fgDefault

method log*(logger: CuteConsoleLogger; level: Level;
            args: varargs[string, `$`]) {.gcsafe.} =
  if level < logger.levelThreshold:
    return
  let line = args.join("")
  try:
    if stderr.isatty:
      stderr.styledWriteLine(color(level), line)
    else:
      stderr.writeLine line
  except IOError:
    discard

proc newCuteConsoleLogger*(levelThreshold = lvlAll): CuteConsoleLogger =
  CuteConsoleLogger(levelThreshold: levelThreshold)
