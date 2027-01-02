# hotfoot

A very fast, opinionated git client for your terminal, with first-class support for [Rex](https://www.superlogical.com/rex). Written in [Blood](https://blood-lang.org).

![hotfoot opens over a tab in Rex and moves quickly through ten changed files. One line is staged and committed, the new commit is moved below two others, and the branch is signed and pushed.](docs/demo.webp)

<sub>hotfoot in Rex, in real time.</sub>

> [!NOTE]
> You should probably use [lazygit](https://github.com/jesseduffield/lazygit). It's a great project! hotfoot is still in rapid development, so expect breakage (and quick fixes).

hotfoot shows your branch as a single column, with a diff in a separate pane. You can:

- Stage files, changes or single lines, and make simple changes directly in the diff.
- Reword, reorder, fold, split and drop commits, or edit a line of one in its diff - or undo it.
- See conflicts before you merge or rebase, and resolve them in the diff.
- See unsigned commits, and resign them in place.
- Push a whole branch or a single commit to any branch, without checking it out.
- Check out, follow and merge pull requests.
- Stack branches on each other. See the whole stack from any of them, move commits between them, and push them all at once. The branches above follow when you rewrite one.
- Compare and view images in terminals with Kitty graphics.

git operations are powered under the hood by `git` or `gh`.

## Install

With Homebrew (preferred if you want to use it with Rex):

```sh
brew install danielroe/tap/hotfoot
```

With [mise](https://mise.jdx.dev):

```sh
mise use -g github:danielroe/hotfoot
```

Or download an archive for macOS or Linux from the [releases page](https://github.com/danielroe/hotfoot/releases).

You need Git 2.40 or newer. Two more tools are optional:

- [`gh`](https://cli.github.com) for pull requests and forks
- [`gh stack`](https://github.com/github/gh-stack) to link the pull requests of a stack on GitHub: `gh extension install github/gh-stack`

Then run `hotfoot` in a repository, and press <kbd>?</kbd> to see the keys.

## Use it in Rex

> [!IMPORTANT]
> You need Rex Server 1.1.0-preview.4 or newer. This is a preview release of Rex, and the plugin protocol is not public yet, so a Rex update may break hotfoot at any point.

1. Copy the contents of [`rex/init.lua`](rex/init.lua) into `~/.config/rex/init.lua`. Homebrew installs a copy at `$(brew --prefix)/share/hotfoot/rex/init.lua`.
2. Run `rex config reload`.
3. Press <kbd>Ctrl</kbd>+<kbd>A</kbd>, then <kbd>Shift</kbd>+<kbd>G</kbd>, to open hotfoot over the current tab.

If Rex can't find `hotfoot`, which is likely if you installed it with mise, set `HOTFOOT` in that file to its full path.

hotfoot's actions also show up in Rex's command palette, and you can bind keys to them by name, such as `dev.roe.hotfoot.push`.

## Keys

Here's an incomplete list of keyboard shortcuts. There are also context-sensitive hints in the UI, or you can press <kbd>?</kbd> to see the rest.

| Key | |
| --- | --- |
| <kbd>j</kbd> <kbd>k</kbd> | move |
| <kbd>Tab</kbd> | switch pane |
| <kbd>/</kbd> | search the pane |
| <kbd>e</kbd> | open in your editor |
| <kbd>z</kbd> | undo the last commit, rebase or other rewrite |
| <kbd>q</kbd> | quit |
| **Changes** | |
| <kbd>Space</kbd> | stage or unstage a file, a folder, or a change in the diff |
| <kbd>v</kbd> <kbd>x</kbd> | in the diff, select lines or mark several changes for <kbd>Space</kbd> |
| <kbd>i</kbd> <kbd>o</kbd> | in the diff, edit a line or add one below it, also in a commit |
| <kbd>a</kbd> | stage or unstage everything |
| <kbd>c</kbd> | commit what is staged, or everything if nothing is |
| <kbd>d</kbd> | discard a file's unstaged changes |
| <kbd>Z</kbd> | stash |
| **Commits** | |
| <kbd>Enter</kbd> | open it to see the diff of one file at a time, and <kbd>Esc</kbd> to go back |
| <kbd>Space</kbd> | pick up a commit, move it with <kbd>j</kbd> <kbd>k</kbd>, and put it down with <kbd>Space</kbd> |
| <kbd>r</kbd> <kbd>f</kbd> <kbd>d</kbd> | reword it, fold it into the one below, or drop it |
| <kbd>A</kbd> | add what is staged to it |
| <kbd>S</kbd> | sign every unsigned commit on the branch |
| <kbd>w</kbd> | everything else, such as changing its author or moving it to another branch |
| **Branches** | |
| <kbd>p</kbd> <kbd>P</kbd> | pull, push |
| <kbd>t</kbd> | push somewhere else, such as another branch or your fork |
| <kbd>u</kbd> | fetch main and rebase onto it |
| <kbd>b</kbd> | switch branch, make one, or check out a pull request |
| <kbd>m</kbd> | merge the pull request, or continue or abort a rebase |
| <kbd>o</kbd> | open the pull request in your browser, or make one |
| <kbd>s</kbd> | work with a stack |

## Configure

Settings live in your git config:

```sh
git config --global hotfoot.theme light   # or dark (the default), or ansi for your terminal's own colours
git config --global hotfoot.icons false   # if you don't use a Nerd Font
git config --global hotfoot.motion false  # no animation
git config --add hotfoot.base staging-2   # a branch to stack on, and never to rewrite or push as part of a stack
```

Terminals without truecolor always get the `ansi` theme.

Your editor is the first of `GIT_EDITOR`, git's `core.editor`, `VISUAL` and `EDITOR` that is set, then Helix if you have it, then vi. Rex doesn't pass your shell's variables to plugins, so set `core.editor` if you use hotfoot there.

## Good to know

**Colours.** Bright = unpushed. Yellow = unsigned. Red = bad signature. Dot = commits that arrived while you were away. Green **A** = commits that last changed the lines you have staged; pressing <kbd>A</kbd> on one adds those lines to it.

**Undo.** <kbd>z</kbd> remembers the last 50 actions in each worktree, even after a restart. You can't undo a push.

**Splitting a commit.** Select the commit, go to its diff, and press <kbd>Space</kbd> on a change. It can go into a new commit before or after, or back to staged if it's the last commit.

**Editing a commit.** Select the commit, go to its diff, press <kbd>i</kbd> on a line, change it, and press <kbd>Enter</kbd>. The commits above it are rebuilt on top. What you haven't committed stays as it is. If a later commit changes the same line, hotfoot stops there for you to resolve it, as in a rebase.

**Conflicts.** If conflicts occur in a rebase, hotfoot will wait for you to resolve them. In the diff, <kbd>Space</kbd> takes the side at the cursor, <kbd>x</kbd> takes both, and <kbd>i</kbd> lets you edit a line. When a file is done, <kbd>Space</kbd> stages it, and <kbd>m</kbd> continues the rebase.

**Failed checks.** In the pull request pane, pressing <kbd>Enter</kbd> on a failed GitHub Actions check shows its log, and you can open it in your browser with <kbd>o</kbd>.

## Benchmark

<!-- bench:start -->
|  | hotfoot 0.1.0 | lazygit 0.68.0 |
| --- | ---: | ---: |
| Start, until files and commits are shown | 65 ms | 182 ms |
| Move to another file, until its diff is shown | 22 ms | 31 ms |
| Memory after starting | 12 MB | 37 MB |
| Size of the program | 3.9 MB | 21.0 MB |

Medians of 20 runs in a repository with 20,000 commits, 5,000 files and 20 changed files, on Apple M2 Max, macOS 27.2.1, with git 2.55.0.
<!-- bench:end -->

Run `scripts/bench.py` to measure it on your machine and update this table. It needs [uv](https://docs.astral.sh/uv/), lazygit and Blood.

## Build from source

You need Blood 0.0.28 and Clang 16 or newer.

```sh
blood build --release -o hotfoot
cp hotfoot ~/.local/bin/
```

Before you send a change, run:

```sh
blood check
blood lint
blood test
```

## Licence

Made with ❤️

Published under [MIT License](./LICENCE).
