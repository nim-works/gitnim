version = "2.0.0"
author = "disruptek"
description = "choosenim for choosey nimions"
license = "MIT"

namedBin = {"gitnim": "git-nim", "gitnim_admin": "gitnim-admin"}.toTable

requires "nim >= 2.2.0"

task test, "run unit tests":
  for file in listFiles("tests"):
    let name = file.extractFilename
    if name.startsWith("t") and name.endsWith(".nim"):
      exec "nim c -r --hints:off " & file

task demo, "generate examples":
  exec """demo docs/gitnim.svg "git nim""""
  exec """demo docs/gitnim143.svg "git nim 1.4.3""""
  exec """demo docs/gitnimdevel.svg "git nim devel""""
  exec """demo docs/gitnimstable.svg "git nim stable""""
