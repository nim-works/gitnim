import std/unittest

import gitnim/lock

const sample = """
# a comment
build 2026-11-29-version-2-4-ba8bda074a9383e6c5f60b93f787765b035d36e7
version 2.4.3

macosx_arm64 f0e87b39 https://example.invalid/nim-2.4.3-macosx_arm64.tar.xz
linux_x64 67784e86 https://example.invalid/nim-2.4.3-linux_x64.tar.xz
"""

suite "lock":
  test "parse a lock":
    let lock = parseLock sample
    check lock.build ==
      "2026-11-29-version-2-4-ba8bda074a9383e6c5f60b93f787765b035d36e7"
    check lock.version == "2.4.3"
    check lock.assets.len == 2
    check lock.asset("linux_x64").sha256 == "67784e86"
    check lock.asset("linux_x64").url ==
      "https://example.invalid/nim-2.4.3-linux_x64.tar.xz"

  test "render sorts platforms and round-trips":
    let lock = parseLock sample
    check $lock == """build 2026-11-29-version-2-4-ba8bda074a9383e6c5f60b93f787765b035d36e7
version 2.4.3
linux_x64 67784e86 https://example.invalid/nim-2.4.3-linux_x64.tar.xz
macosx_arm64 f0e87b39 https://example.invalid/nim-2.4.3-macosx_arm64.tar.xz
"""
    check parseLock($lock) == lock

  test "an unknown platform is an error":
    expect LockError:
      discard parseLock(sample).asset("windows_x64")

  test "a lock needs one build, one version and a platform":
    expect LockError:
      discard parseLock "version 1.0.0\nlinux_x64 aa https://x\n"
    expect LockError:
      discard parseLock "build b\nlinux_x64 aa https://x\n"
    expect LockError:
      discard parseLock "build b\nversion 1.0.0\n"
    expect LockError:
      discard parseLock "build b\nbuild c\nversion 1\nlinux_x64 aa https://x\n"

  test "a platform must not repeat":
    expect LockError:
      discard parseLock "build b\nversion 1\nlinux_x64 aa https://x\nlinux_x64 bb https://y\n"

  test "a platform line needs a digest and a url":
    expect LockError:
      discard parseLock "build b\nversion 1\nlinux_x64 aa\n"
