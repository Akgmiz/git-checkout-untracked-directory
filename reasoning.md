# Where the fix belongs, and why

## What actually deletes the file

`checkout_entry()` in entry.c.  It wants to write a file at `filler`, finds a
directory there, and since `state->force` is set it calls `remove_subtree()`,
which recursively unlinks everything and rmdirs the directory.

## Why nothing upstream stops it

The path `filler` is in the index and in the tree, and the index entry matches the
tree entry.  Nothing about the *index* changed, so the merge machinery has nothing
to say:

- `oneway_merge()` only looks at whether the working tree copy is up to date,
  finds a directory where a file should be, and marks the entry `CE_UPDATE`.
- `verify_absent()` / `check_ok_to_remove()` only run for paths that leave the
  index.  `filler` never leaves it.
- `verify_uptodate()` is what would normally object, but the reset path
  deliberately does not consult it, because reset is meant to discard
  modifications.

So the first and only code that sees the directory's contents is the removal
itself.

## Alternatives, and why they are worse

**Refuse earlier, in `check_updates()`.**  The natural home for "would lose
untracked files" is `verify_clean_subdirectory()`, which `check_ok_to_remove()`
already calls.  But `check_updates()` is only reached through `unpack_trees()`.
`git checkout -- <path>` never goes through `unpack_trees()`: `builtin/checkout.c`
walks the index and calls `checkout_entry()` directly.  A fix there would leave
the most common way to hit this bug untouched.

**Stop setting `state.force = 1`.**  `force` is also what lets a checkout replace
a *modified tracked* file, which is the whole point of `git checkout -- <path>`
and of `reset --hard`.  Turning it off would make checkout refuse to restore a
file the user has edited, a much larger behaviour change than this patch makes.

**Make `verify_uptodate()` run for reset.**  It objects to modified tracked
files, which reset is supposed to discard.  It says nothing about untracked
content, so it would either block legitimate resets or change nothing.

**Ask the question where the answer is available.**  `checkout_entry()` is the one
place that knows a directory is about to be destroyed, and it already has the
index in `state->istate`.  The rule becomes: `force` still means "overwrite what
is in the way", a new `remove_untracked` bit means "even if it was never ours".

## What counts as safe to remove

The check walks the directory and asks three questions per file:

- Is it in the index?  Then it belongs to whatever transition is being checked
  out, and is not a loss.
- Is it ignored?  Then it follows the same rule the merge machinery applies when
  it removes a directory (`setup_standard_excludes()`), and is not a loss.
- Does the directory hold a `.git`?  Then it is a submodule worktree or a
  repository the user created, and removing it is the submodule code's decision,
  not ours.

Anything else stops the checkout with
`cannot create file '<path>': a directory with untracked files is in the way`.

## Who gets to say yes

| Command | Protects | Why |
| --- | --- | --- |
| `checkout -- <path>`, `restore <path>` | yes | nothing documents discarding untracked files here |
| `checkout-index` without `-f` | yes | it already refused to overwrite |
| `reset --hard` | no | git-reset(1): "may overwrite untracked files" |
| `checkout -f` | no | git-checkout(1): "throw away ... any untracked files or directories that are in the way" |
| `checkout-index -f` | no | its `-f` already means force |
| `checkout <tree> -- <path>` | no | see below |
| `stash push` | no | see below |

## The two cases this patch does not fix

**Checking paths out of a tree-ish.**  `git checkout <commit> -- <path>` first
reads the tree into the index, so by the time the file is written the old index
entries inside the directory are gone and its contents can no longer be told
apart from tracked ones.  Protecting it means carrying the pre-checkout index into
`checkout_entry()`, which is a design change rather than a fix.  t1092 test 14
("checkout with modified sparse directory") is the case that shows the transition
depends on the wholesale removal today.

**`git stash push`.**  It loses the same file by running `git reset --hard`
internally; the code in builtin/stash.c even carries a `/* BUG: this nukes
untracked files in the way */` comment.  I built the protecting version
(in-process reset with `UNPACK_RESET_PROTECT_UNTRACKED`) and it works, but it
breaks t3903 test 133, "git stash succeeds despite directory/file change", which
asserts the current behaviour.  Whether stash should stop and report instead of
cleaning the tree is a maintainer's call.

## Verification

- 32 test suites covering checkout, reset, read-tree, merge, stash, submodules and
  sparse checkout: 1060 tests, 0 failures.
- The new behaviour tests fail when the source change is reverted and the tests
  are kept, so they test the fix rather than the setup.
- The patch applies to a fresh clone of master (2b8f67c, Git 2.98-rc2), builds,
  and passes t7201 and t2070 there.
