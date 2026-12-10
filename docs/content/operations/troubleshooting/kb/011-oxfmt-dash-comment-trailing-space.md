---
description: 'yamllint fails with trailing-spaces on a bare - that the hook keeps putting back'
---

# KB-011 :: yamllint fails on a trailing space after `-`

From [bykaj's KB-016](https://docs.bykaj.com/operations/troubleshooting/kb/016-oxfmt-dash-comment-trailing-space/), adapted to this repository. Not seen in this cluster yet.

## Symptom

yamllint reports `trailing-spaces` on a line that is only `-`. Removing the
space doesn't help: the pre-commit hook puts it back.

## Cause

oxfmt keeps a comment on the `-` line only when it is a single comment line.
With two or more comment lines after the dash, it moves them all to their own
lines and leaves `- ` with a trailing space.

## Fix

Use a one-line `- # comment`, or put a longer comment above the `-` line.

## Prevention

The same as the fix.
