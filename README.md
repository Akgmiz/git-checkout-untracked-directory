# git checkout deletes a directory of untracked files, and exits 0

A tracked file is missing from the working tree, and a directory has taken its
place. Restoring the file replaces the directory, and everything in it, with the
file. Nothing is printed. The exit status is 0.

```
$ git checkout -- filler
$ cat filler/notes.txt
cat: filler/notes.txt: No such file or directory
```

Those files were never added to git, so there is no commit, no reflog entry and
no object to recover them from. The work is gone, and the command that removed
it reported success. `git restore <path>` and `git stash push` lose the same
files the same way.

This repository holds a patch that makes `git checkout -- <path>` and
`git restore` refuse instead, the script that shows the loss on any git, and a
note on where in git the fix belongs.

## Reproduce it

Three commands, on any git:

```
git init -q repo && cd repo && echo one > filler && git add filler && git commit -qm one
rm filler && mkdir filler && echo notes > filler/notes.txt
git checkout -- filler; cat filler/notes.txt
```

The third command exits 0 and prints nothing. `cat` then fails, because the
directory and `notes.txt` are gone.

Or run [`repro.sh`](repro.sh) against whichever git you want to test. It prints
`LOST` or `KEPT` and the checkout's exit status:

```
sh repro.sh /path/to/git
```

## What the fix changes

The checkout stops before it removes anything:

```
$ git checkout -- filler
error: cannot create file 'filler': a directory with untracked files is in the way
```

It refuses only when the directory holds something that was never added. Before
removing a directory it looks inside:

- a path in the index is part of the transition being checked out, so it is not
  a loss;
- an ignored path is not a loss either, which is the rule the merge machinery
  already applies when it removes a directory;
- a directory holding a `.git` is a submodule worktree or a repository of your
  own, and is left to the submodule code.

Anything else stops the checkout. `force` still means what it meant: overwrite
what is in the way.

## What it deliberately does not change

These three remove untracked files in the way, and are documented as doing so.
The patch leaves them alone:

- `git reset --hard`
- `git checkout -f`
- `git checkout-index -f`

Two more cases lose the same files and are not fixed here:

- `git checkout <commit> -- <path>` still replaces the directory wholesale. The
  tree is read into the index before the file is written, so by then the old
  index entries inside the directory are gone and its contents cannot be told
  apart from tracked ones. Fixing it needs the pre-checkout index carried into
  `checkout_entry()`, which is a design change rather than a patch.
- `git stash push` still loses them, because it runs `reset --hard` internally.
  A protecting version was built and works, but it breaks a test that asserts
  today's behaviour (t3903.133), so whether stash should stop and report is the
  maintainers' call.

## The patch

[`0001-checkout-do-not-delete-a-directory-that-holds-untracked-files.patch`](0001-checkout-do-not-delete-a-directory-that-holds-untracked-files.patch)
applies to `2b8f67c` (git 2.98-rc2). It adds one bit to `struct checkout`, a
directory walk in `entry.c`, and sets the bit in the three callers that are
documented to discard untracked files.

The reasoning behind the placement, the alternatives that were rejected, and
the two cases left out: [`reasoning.md`](reasoning.md).

## Verification

- 32 test suites covering checkout, reset, read-tree, merge, stash, submodules
  and sparse checkout: 1060 tests, 0 failures.
- The new behaviour tests fail when the source change is reverted and the tests
  are kept, so they test the fix and not the setup.
- The patch applies to a fresh clone of `2b8f67c`, builds, and passes `t7201`
  and `t2070` there.

## Status

Not submitted anywhere. No pull request, no mailing list post, no maintainer
contact. The patch is a diff against git and carries git's licence, GPL-2.0.
