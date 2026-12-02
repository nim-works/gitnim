# Maintaining gitnim

This document describes how the release branches are made and how the tools
that make them behave. The tests in `tests/` check what it says.

## Repository layout

The `master` branch holds the tools and nothing else:

- `gitnim.nim` is the user program, `git-nim`.
- `gitnim_admin.nim` is the maintainer program, `gitnim-admin`. Nothing commits
  its binary.
- `src/gitnim/` holds the modules that both programs share.
- `site/` holds files that a release copies onto each release branch.
- `release.ini` configures releases.

A release branch is named for the Nim version that it carries, for example
`2.4.3`. A release branch holds:

- the contents of the upstream nightly tarball, except `bin/`;
- `bin/git-nim`, the bootstrap script, from `site/git-nim.sh`;
- `gitnim.lock`, which names the build and its binaries;
- `gitnim/`, a copy of the `master` tree that made the release;
- `community`, a submodule of https://github.com/nim-works/dist;
- the overlay files that `release.ini` names, such as `README.md`.

Upstream's `dist/` directory stays exactly as the tarball has it. The compiler
needs it; for example, it imports `dist/checksums`.

Tags such as `devel`, `stable` and `version-2-4` are aliases. A release moves
them with force, so users fetch them with `--force`.

Branches up to `2.2.2` are legacy branches. They carry `linux_x64` binaries in
`bin/`, and their distribution submodule is at `dist/`. Nothing changes them
now, and `git-nim` still switches to and from them.

## The lock file

`gitnim.lock` is plain text. Each line holds words that are separated by
spaces. Empty lines and lines that start with `#` have no meaning.

```
build 2026-11-29-version-2-4-ba8bda074a9383e6c5f60b93f787765b035d36e7
version 2.4.3
linux_x64 67784e86...cf29a https://github.com/.../nim-2.4.3-linux_x64.tar.xz
macosx_arm64 f0e87b39...844d https://github.com/.../nim-2.4.3-macosx_arm64.tar.xz
```

- `build` names the dated upstream release.
- `version` is the Nim version.
- Every other line names a platform, the sha256 digest of its tarball in
  lowercase hex, and the URL of the tarball.

A lock must have exactly one `build` line, exactly one `version` line and at
least one platform line. A platform must not appear twice.

## The bootstrap script

`bin/git-nim` is a POSIX shell script. Git finds it on the `PATH` and runs it
for `git nim`. It needs `git`, `curl`, `tar` with xz support, and `sha256sum`
or `shasum`.

### Platform

The script maps `uname -s` and `uname -m` to a platform name:

| `uname -s` | `uname -m`         | platform       |
|------------|--------------------|----------------|
| `Linux`    | `x86_64`           | `linux_x64`    |
| `Linux`    | `aarch64`, `arm64` | `linux_arm64`  |
| `Linux`    | `armv7l`           | `linux_armv7l` |
| `Linux`    | `i386`, `i686`     | `linux_x32`    |
| `Darwin`   | `x86_64`           | `macosx_x64`   |
| `Darwin`   | `arm64`            | `macosx_arm64` |

The `--platform NAME` option replaces the detected name.

### `bin/git-nim --materialize`

This puts the binaries that `gitnim.lock` names into `bin/`.

1. If the checkout has no `gitnim.lock`, stop with success and change nothing.
2. If `bin/.git-nim.build` holds the build and platform of the lock, and every
   file that `bin/.git-nim.files` lists exists, stop with success.
3. The cache directory is `gitnim/builds/<build>/<platform>/` under the common
   git directory. If it has no `bin/`, download the tarball for the platform to
   a temporary file in the cache directory. Compare its sha256 digest with the
   lock. If they differ, delete the file and fail. Otherwise, extract the
   `bin/` of the tarball into the cache directory and delete the tarball.
4. Delete from `bin/` each file that `bin/.git-nim.files` lists.
5. Copy each file of the cached `bin/` into `bin/`. Write their names to
   `bin/.git-nim.files`, and write the build and platform to
   `bin/.git-nim.build`.

The script fails if the lock has no line for the platform.

### `bin/git-nim [arguments]`

1. Install the `post-checkout` hook if the repository has no such hook.
2. If the checkout has a `gitnim.lock`, materialize. Then, if `bin/.git-nim` is
   missing, or `bin/.git-nim.tree` does not hold the tree id of `HEAD:gitnim`,
   build `bin/.git-nim` from `gitnim/gitnim.nim` with `bin/nim`, and write the
   tree id to `bin/.git-nim.tree`.
3. Run `bin/.git-nim` with the arguments.

On a legacy branch, step 2 does nothing; the script runs the program that a
newer branch built.

### The hook

The hook runs `bin/git-nim --materialize` after each branch checkout, if
`bin/git-nim` exists. Thus `bin/` follows the lock after a plain
`git checkout`. A switch to a legacy branch with plain `git checkout` works too:
the binaries are ignored files, and git replaces them with the tracked ones.

## The `git-nim` program

The site is the parent of the directory that holds the running program.

### `git nim`

1. Run `git fetch --all --prune --tags --force`.
2. For each submodule in `.gitmodules`, run
   `git submodule update --init --remote` on it, then toggle its modules with
   the network.
3. Materialize.
4. Show the branches and the tags.

### `git nim REF`

1. Fail if `REF` names no commit, and no single remote has a branch named
   `REF`. In the second case, `git checkout` makes a local branch that tracks
   the remote one, so `git nim 2.4.3` works in a fresh clone.
2. Deinitialize each submodule of `HEAD` whose path is not a submodule in
   `REF`. This lets a legacy `dist` submodule give way to the tracked `dist/`
   of a newer branch.
3. Run `git checkout REF`.
4. Materialize. If `REF` does not track `bin/git-nim`, write the bootstrap
   script there; legacy branches ignore that path.
5. For each submodule in `.gitmodules`, run `git submodule update --init` on
   it, then toggle its modules without the network where possible.
6. Show the output of `bin/nim --version`.

### Toggling modules

A distribution, such as `community/`, is a repository of submodules. Each
branch of it lists the modules that work with one Nim version.

1. Move each listed module that is absent or empty back from `.attic/`, if it
   is there.
2. Initialize each missing module with `--depth=1`; this needs the network.
   Update each out-of-date module, with `--no-fetch` when the network is not
   wanted.
3. Move each directory to `.attic/` if its name does not start with a period
   and the distribution does not track it. A tracked directory never moves.
   The local `info/exclude` of the distribution lists `/.attic/`, so the
   attic is not untracked content.

## `release.ini`

The file uses the syntax of `std/parsecfg`.

```ini
[nightlies]
api = "https://api.github.com/repos/nim-lang/nightlies"
source = "linux_x64"

[community]
path = "community"
url = "https://github.com/nim-works/dist"

[overlay]
README.md = "README.md"
bin/git-nim = "site/git-nim.sh"

[channels]
version-2-4 = "version-2-4 stable"

[tags]
stable = "stable production release"
```

- `nightlies.api` is the base URL of the releases API of the nightlies.
- `nightlies.source` is the platform whose tarball supplies the files.
- `community` names the path and the URL of the community submodule.
- Each `overlay` key is a path on the release branch. Its value is a path in
  the `master` tree. The file keeps its mode.
- Each `channels` key is an upstream branch, such as `devel`. Its value lists
  the tags that follow the channel. The first tag is the primary tag.
- Each `tags` key gives the message of an annotated tag. A tag with no entry
  uses its own name as the message.

## The `gitnim-admin` program

Run it in a clone that you keep for releases, never in a site that you use. A
release deletes every file in the work tree except `.git`.

All commands accept `--repo:DIR`, which defaults to the current directory, and
`--remote:NAME`, which defaults to `origin`. `release` and `channels` read
`release.ini` from `--source:REF`, which defaults to `<remote>/master`.

### `gitnim-admin channels`

Print the channel names as a JSON array, for a CI matrix.

### `gitnim-admin release CHANNEL`

1. Fail if the work tree has changes.
2. Fetch the source branch from the remote. Fetches use `--depth=1` when the
   repository is shallow.
3. Read `<api>/releases/tags/latest-<channel>`. Its body names the dated
   release. Read `<api>/releases/tags/<dated>`. The assets named
   `nim-<version>-<platform>.tar.xz` make the lock.
4. Download the tarball of the source platform and check its digest.
5. Choose the base. If the remote has the branch `<version>`, fetch it; it is
   the base. Otherwise, if the remote has the primary tag, fetch it; its commit
   is the base. Otherwise, the release has no base.
6. Find the community branch. If the community repository has the branch
   `<version>`, use it. Otherwise, use the branch that the base gives to the
   submodule with the community URL. Without a base, use the default branch of
   the community repository. Fetch it to `refs/gitnim/community/<version>`.
7. Point the branch `<version>` at the base, or make it an orphan. Replace the
   work tree with the tarball without `bin/`, the overlay, the lock, the
   `gitnim/` copy of the source tree, `.gitmodules` and the gitlink.
8. If the base is the branch `<version>` and the new tree equals its tree, stop
   and print `unchanged`.
9. Commit with the subject `nightly <date>` and the trailer
   `Nightly: <dated release>`. Move each tag of the channel to the commit, and
   print `released`.

Only the outcome goes to stdout; the log goes to stderr.

### `gitnim-admin verify`

Check the release that is checked out:

1. `bin/git-nim --materialize` succeeds.
2. The first line of `bin/nim --version` contains the version of the lock.
3. `bin/nim check compiler/nim.nim` succeeds, which shows that `dist/` is
   complete.
4. `bin/git-nim --help` succeeds, which builds the program with this compiler.

### `gitnim-admin publish CHANNEL`

1. Fail if a tag of the channel does not point at `HEAD`.
2. If the community repository does not have the branch of the submodule,
   push the commit that the gitlink records to that branch.
3. Push `HEAD` to the branch, then push the tags of the channel with force.

## Continuous integration

`.github/workflows/ci.yml` builds both programs and runs the tests on Linux
with the `version-2-2`, `version-2-4` and `devel` nightlies. It runs for each
pull request and each push to `master`.

GitHub Pages serves gitnim.com from the root of `master`. It renders
`README.md` with the theme in `_config.yml`.

`.github/workflows/release.yml` runs each week and on demand. For each channel,
it runs `release`. If that prints `released`, it runs `verify`, then
`publish`. The workflow needs the secret `COMMUNITY_TOKEN` to create branches
in nim-works/dist; without the secret, `publish` fails when a new branch is
necessary.

Both programs build with `nim.cfg` at the root, which puts `src/` on the path.

## Tests

```bash
$ nimble test
```

The tests make git repositories, tarballs and API answers under the temporary
directory, and they do not use the network.
