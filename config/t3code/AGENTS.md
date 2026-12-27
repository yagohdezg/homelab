# Working on this server

This is a shared home server. Media, photos, files and backups run next to you and come first.

## Disk writes

The system disk is an NVMe with limited write life. Heavy writes go to the hard disk, even when that is slower.

These paths are already on the hard disk. Use them for test databases, VM images and snapshots, benchmarks, build output and temporary files:

- `/tmp`
- `~/.t3/scratch`
- `~/.t3/worktrees`
- `~/.local/state`

`software-factories` has its own SSD, `/mnt/disks/ssd-scratch/t3-worktrees`, for worktrees, build output and its demo. Its temporary files stay in `/tmp`. That SSD also wears out, so the 100 GB limit below applies to it too. Do not use it for other projects.

Everything else in `~` is on the NVMe. Keep only source code and normal package caches there.

- Do heavy builds and full test runs in a worktree, not in a main checkout.
- Do not use `/dev/shm` for large files. Memory is scarce and can swap to the NVMe.
- Slow tests are fine. Do not move work to the NVMe to make it faster. If a benchmark needs NVMe speed, ask first.
- Before a job that writes more than 100 GB in total, counting every repeated run, estimate the total and ask.
- Delete large scratch files when you finish.

## Sharing the machine

- Run at most two heavy jobs at once, counting the ones your subagents start.
- Avoid starting heavy jobs between 00:30 and 05:30. Backups run then.
