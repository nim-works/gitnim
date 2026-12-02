# [gitnim](https://gitnim.com/)

[![tests](https://github.com/nim-works/gitnim/workflows/CI/badge.svg?branch=master)](https://github.com/nim-works/gitnim/actions?query=workflow%3ACI)
![version-1-0](https://img.shields.io/badge/nim-1.0.11-informational?style=flat&logo=nim)
![version-1-2](https://img.shields.io/badge/nim-1.2.13-informational?style=flat&logo=nim)
![version-1-4](https://img.shields.io/badge/nim-1.4.9-informational?style=flat&logo=nim)
![version-1-6](https://img.shields.io/badge/nim-1.6.11-informational?style=flat&logo=nim)
![version-2-0](https://img.shields.io/badge/nim-2.0.3-informational?style=flat&logo=nim)
![devel](https://img.shields.io/badge/nim-2.1.1-informational?style=flat&logo=nim)
[![License](https://img.shields.io/badge/license-MIT-brightgreen)](#license)
[![Matrix](https://img.shields.io/badge/chat-on%20matrix-brightgreen)](https://matrix.to/#/#disruptek:matrix.org)

choosenim for choosey nimions

## What Is It?

The aim of this tool is two-fold:

- Provide an easy way to install the Nim compiler and tools.
- Manage multiple Nim installations and allow them to be selected on-demand.

Basically, it gits nim for you.

## Okay, But I Heard It Was Different.  And, Like, Scary?

Yes, it's different.  But not in a scary way; it's open and simple.

This program adds a git subcommand for Nim `git nim` and installs itself
next to your Nim compiler so that if your compiler is in your `PATH`, so is
**gitnim**.

## It Installs Itself?  Wait, Maybe It's Already Installed...

No, nimpleton, it's not already installed. 🤦

When you compile the source code, `gitnim.nim`, the output is a binary adjacent
to your `nim` compiler and named `git-nim`.

This binary is detected by `git` such that `git nim` is a command you can run
on the command-line and it will do a thing.

## Yeah, Okay, a `git` Subcommand.  But What Does It Do?

The `git nim` subcommand allows you to choose from precompiled Nim releases and
download or install them by managing your Nim installation as any other git
repository.

## So?  Why Should I Care?  I Already Have Nim Installed.

Yeah, well, you can keep using your current Nim installation. 🤷

The aim of this tool is two-fold:

- Provide an easy way to install the Nim compiler and tools.
- Manage multiple Nim installations and allow them to be selected on-demand.

If you don't need either of these features, then **gitnim** is not for you.

## So It's a Git Repo with Branches Matching Nim Versions?  Is That All?

This Nim repository also links to the community distribution from
https://github.com/nim-works/dist, which is a hand-curated monorepo holding the
most useful Nim modules from the ecosystem. It is a submodule at `community/`.

The `dist/` directory belongs to Nim itself. It holds the packages that the
compiler and its tools need, such as `checksums`, exactly as upstream ships
them.

## Okay, So What Makes That a Feature I Should Care About?

When run, **gitnim** displays or switches branches in the Nim repository and
updates the **community** submodules to ensure you always have easy access to
the latest features and fixes _as matched to your active compiler_.

## And the Compiler Binaries?

They are not in the repository. Each release branch carries a `gitnim.lock`
file which names the upstream nightly build, with a download URL and a sha256
digest for each platform. **gitnim** downloads the binaries for your platform
when you first select the branch, verifies them, and keeps them in a cache
under `.git/gitnim/`. Switching back to a branch you used before needs no
network.

Branches up to `2.2.2` predate this scheme. They carry `linux_x64` binaries in
the repository, and **gitnim** still switches to and from them.

## Y'know, That Actually Makes A Lot Of Sense.

Yeah, I know.  You're welcome.

## Installation

### Requirements

A POSIX shell, `git`, `curl`, `tar` with xz support, and either `sha256sum` or
`shasum`. Binaries exist for Linux and macOS on the architectures that the
upstream nightlies support.

### Clone the Repository

We use git for distribution; what else?

```bash
$ git clone --filter=blob:none --branch devel https://github.com/nim-works/gitnim /somewhere
```

The `--filter=blob:none` option makes git download file contents only when a
checkout needs them. The history is large, so use it. The `--branch` option
names a branch or a tag to start from.

### Add `bin` to `$PATH`

A critical step; humor me on this one. The location of the compiler is used to
infer the installation directory for **gitnim** itself.

```bash
$ export PATH=/somewhere/bin:$PATH
```

### Run **gitnim**

```bash
$ git nim
```

The first time, `bin/git-nim` is a small shell script. It downloads and
verifies the compiler binaries for your platform, builds **gitnim** from the
`gitnim/` directory with that compiler, and then runs it. It also installs a
`post-checkout` hook, so that `bin/` follows `gitnim.lock` even when you use
`git checkout` yourself.

After that, the script runs the built program directly. It builds again only
when the `gitnim/` directory changes.


## Usage

### List Available Releases

With no additional arguments, `git nim` will check the network for updates and
present the available Nim releases for selection.

It fetches all branches and tags, and it accepts moved tags. It moves the
`community` submodule to the tip of the branch that `.gitmodules` names, and
then updates the community modules from the network.

```bash
$ git nim
```
![git nim](https://github.com/nim-works/gitnim/raw/master/docs/gitnim.svg "git nim")

### Choose a Release by Version

When a version is provided, `git nim` will switch to that version immediately
without querying the network, provided the version exists locally.

The compiler binaries come from the cache if you used that build before. The
`community` submodule moves to the commit that the branch records. Modules
come from the network only if they are missing.

```bash
$ git nim 1.4.3
```
![git nim 1.4.3](https://github.com/nim-works/gitnim/raw/master/docs/gitnim143.svg "git nim 1.4.3")

### Choose a Release by Tag

When a tag is provided, `git nim` will switch to the tagged version immediately
without querying the network, provided the tagged reference exists locally.

The binaries and the `community` submodule follow the same rules as for a
version.

```bash
$ git nim devel
```
![git nim devel](https://github.com/nim-works/gitnim/raw/master/docs/gitnimdevel.svg "git nim devel")

```bash
$ git nim stable
```
![git nim stable](https://github.com/nim-works/gitnim/raw/master/docs/gitnimstable.svg "git nim stable")

### Use the Community Distribution

Add the `community` directory to the search path of your project.

```bash
$ echo '--path:"$nim/community"' >> nim.cfg
```

Modules that the current branch of the distribution does not list move to
`community/.attic`, so that you cannot import them by accident. They come back
when you switch to a branch that lists them.

## Advanced Usage

### Creating Your Own Nim Distribution
```bash
$ git checkout -b "my favorite nims"
```

### Publishing Your Nim Distribution
```bash
$ git remote rename origin upstream
$ git remote add origin "git@github.com:your_name/gitnim.git"
$ git push --set-upstream origin "your branch name"
```

### Adding a Custom Release Tag
```bash
$ git tag -a "tag_name" -m "your description"
```

### Sharing Your Tags With Others
```bash
$ git push --tags
```

### Revoking Your Tags With Others
```bash
$ git push --delete origin tag_name
```

### Adding a Friend's Tags
```bash
$ git remote add jeff https://github.com/jeff/gitnim
```

### Using a Friend's Tag
```bash
$ git nim jeff/1.3.3
```

## Contributing

[https://github.com/nim-works/gitnim](https://github.com/nim-works/gitnim)

[How the release branches are made](docs/maintaining.md)

## License
MIT
