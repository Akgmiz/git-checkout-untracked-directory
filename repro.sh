#!/bin/sh
#
# git deletes a directory that holds untracked files when it restores a tracked
# file in its place.
#
# Run against any git: sh repro.sh /path/to/git
#
set -e

GIT=${1:-git}
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
cd "$d"

"$GIT" init -q .
"$GIT" config user.email t@example.com
"$GIT" config user.name t

# A tracked file.
echo one >filler
"$GIT" add filler
"$GIT" commit -qm one

# The user removes it and puts a directory there, with a file of their own in it.
rm filler
mkdir filler
echo "notes I want to keep" >filler/notes.txt

# Restore the tracked file.
if "$GIT" checkout -- filler 2>err; then
	status="checkout exited 0"
else
	status="checkout failed: $(head -1 err)"
fi

if test -f filler/notes.txt; then
	echo "KEPT  filler/notes.txt is still there ($status)"
else
	echo "LOST  filler/notes.txt is gone ($status)"
fi
