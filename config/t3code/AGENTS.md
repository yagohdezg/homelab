# Working on this server

This is a shared home server. Media, photos, files and backups run next to you and come first.

## Disk writes

All agent work goes to the scratch SSD. These paths are already on it. Use them for worktrees, test databases, VM images and snapshots, benchmarks, build output and temporary files:

- `/tmp`
- `~/.t3/scratch`
- `~/.t3/worktrees`
- `~/.local/state`

Never write to the hard disks under `/mnt/disks/disk1`, `/mnt/disks/disk2` or `/storage`. They hold the user's media, photos and backups.

Everything else in `~` is on the system NVMe. Keep only source code and normal package caches there.

Both SSDs wear out, and the scratch SSD is small (220 GB). Write as little as you can:

- Do heavy builds and full test runs in a worktree, not in a main checkout.
- While you work, build and test only what your change affects. Run the full suite once, before merging.
- Do not use `/dev/shm` for large files, and do not force swapping. Memory is scarce and swap is on the NVMe.
- Tests that need a database use a separate, disposable server without durability (`fsync=off` in Postgres). Never use a server that holds real or demo data.
- Start benchmarks with two or three repetitions.
- Before a job that writes more than 100 GB in total, counting every repeated run and every subagent, estimate the total and ask.
- Delete temporary files when your work finishes, fails or is interrupted.

## Rust projects

`~/.cargo/config.toml` puts each project's build output on the scratch SSD and shares compiled dependencies between projects with `sccache`. Dependencies are compiled once, and later builds only compile what changed.

- Do not override `build-dir`, `CARGO_TARGET_DIR`, `rustc-wrapper`, `incremental` or the dev profile's debug settings, unless the project already does.
- Never point two projects or worktrees at the same build directory. Cargo can then run one worktree's program in the other without any warning.
- Do not run `cargo clean` to fix a build unless you know the build output is the cause.
- When you remove a worktree, run `cargo clean` in it first. Its build output is outside the worktree.
- `software-factories` keeps its own build output. Follow its `AGENTS.md`.

## Sharing the machine

- Run at most two heavy jobs (compiles, test suites, containers) at once, counting the ones your subagents start. More subagents may run in parallel when their builds/tests are serialized (e.g. with `flock`) or lightweight (such as Blood packages).
- Avoid starting heavy jobs between 00:30 and 05:30. Backups run then.
