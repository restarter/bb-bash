# Tracker board: beads (bb-bash)

Project overrides for the managed `tracker-beads.md` adapter. User-owned: `lets update` never touches this file.

## Worktree

id: `bb-bash-[a-z0-9]+(\.[0-9]+)?`.

Ids here carry the two-hyphen prefix `bb-bash-`; the adapter's default `[a-z][a-z0-9]*-[a-z0-9]+` stops at the first hyphen, so `lets worktree branch-name` failed (`branch_render_failed`) and branch names were read back as the id `bb-bash`. The hash part has no hyphen, so the pattern ends where the slug begins.
