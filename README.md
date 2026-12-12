# disk-janitor

[![CI](https://github.com/bala727/disk-janitor/actions/workflows/ci.yml/badge.svg)](https://github.com/bala727/disk-janitor/actions/workflows/ci.yml)
![Bash](https://img.shields.io/badge/Bash-121011?logo=gnu-bash&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-FCC624?logo=linux&logoColor=black)

**Keep disks from filling up.** disk-janitor deletes old logs, recordings, image batches or
any other files you choose, using simple rules in a JSON file. It only cleans when free space
runs low and stops as soon as there's enough room again.

Built for machines that write data all day, like camera and vision systems, CCTV recorders,
build servers and log-heavy apps, where a full disk stops everything.

```text
$ disk-janitor plan
Preview — nothing is deleted. Use 'disk-janitor run' to clean.

[1/2] App logs  files matching *.log older than 30 days
  /srv/myapp/logs  free 12.4GB on /
    would delete  2026-10-13     5.0GB  /srv/myapp/logs/big.log
    would delete  2026-10-28   310.0MB  /srv/myapp/logs/app.3.log
    2 item(s), 5.3GB would be deleted

[2/2] Image batches  folders at depth 2 older than 7 days
  /data/v3/images  free 12.4GB on /
    would delete  2026-11-22     2.1GB  /data/v3/images/line1/batch-0193
    1 item(s), 2.1GB would be deleted

Total: 3 item(s), 7.4GB would be deleted.
```

## Features

- **Rules, not scripts.** Each rule names a folder, the age to delete after, and optionally a filename pattern, a folder depth and folders to keep.
- **Cleans only when needed.** Nothing is deleted while the disk still has `min_free_gb` free.
- **Oldest first, stops early.** It deletes the oldest items and stops once `target_free_gb` is free.
- **Preview before deleting.** `plan` shows exactly what `run` would remove.
- **Safe by design:**
  - Refuses `/`, `/etc`, `/usr`, `/boot`, `/home`, your home folder and other system paths.
  - Never crosses into another filesystem or follows symlinks.
  - Only one run at a time.
- **Gentle on busy disks.** `throttle` deletes at idle I/O priority.
- **Disk check and alerts.** `check` shows usage per disk and can pop up a desktop notification.
- **One file, few dependencies.** Bash, `jq` and standard tools. Tested in CI.

## Install

```bash
git clone https://github.com/bala727/disk-janitor.git
cd disk-janitor
./install.sh            # → /usr/local/bin  (or: ./install.sh --user → ~/.local/bin)
```

## Quick start

```bash
disk-janitor init             # writes ~/.config/disk-janitor/config.json (as root: /etc/disk-janitor/)
nano ~/.config/disk-janitor/config.json
disk-janitor validate         # check the config
disk-janitor plan             # preview
disk-janitor run              # clean
disk-janitor schedule 02:30   # clean every night at 02:30 (cron)
```

## Configuration

```json
{
  "min_free_gb": 20,
  "target_free_gb": 30,
  "warn_used_percent": 85,
  "throttle": false,
  "rules": [
    {
      "name": "Old application logs",
      "path": "/srv/myapp/logs",
      "type": "files",
      "pattern": "*.log",
      "older_than_days": 30
    },
    {
      "name": "Image batches (line/batch/...)",
      "path": "/data/v*/images",
      "type": "dirs",
      "depth": 3,
      "older_than_days": 7,
      "keep": ["filewatch"]
    },
    {
      "name": "CCTV recordings",
      "path": "/data/cctv/recordings",
      "type": "files",
      "older_than_days": 3,
      "min_free_gb": 0
    }
  ]
}
```

### Global settings

| Key | Default | Meaning |
|---|---|---|
| `min_free_gb` | `0` | Clean a folder only when its disk has less than this free. `0` = always clean. |
| `target_free_gb` | `0` | Stop deleting once this much is free. `0` = delete everything past its age. |
| `warn_used_percent` | `85` | `check` flags disks above this usage. |
| `throttle` | `false` | Delete at idle I/O priority (`ionice -c3`, `nice`), for disks that are busy recording. |
| `log_file` | `~/.local/state/disk-janitor/disk-janitor.log` (root: `/var/log/disk-janitor.log`) | Where `run` logs each deletion. |

### Rule settings

| Key | Required | Meaning |
|---|---|---|
| `path` | ✔ | Folder to clean. Globs work (`/data/v*/images`), and so does `~/`. |
| `older_than_days` | ✔ | Delete items last modified more than this many days ago (decimals allowed). |
| `type` | | `files` (default) deletes matching files anywhere under `path`. `dirs` deletes whole folders at `depth`. |
| `depth` | | For `dirs`: how many levels below `path` the folders to delete are. With `images/<line>/<batch>`, `depth: 2` deletes batches and keeps lines. |
| `pattern` | | For `files`: only names matching this, e.g. `"*.log"`. |
| `keep` | | Folder names never to delete, wherever they appear, e.g. `["filewatch"]`. |
| `name` | | Label shown in the output. |
| `min_free_gb`, `target_free_gb` | | Per-rule overrides of the global values. `min_free_gb: 0` makes a rule always run. |

## Commands

| Command | What it does |
|---|---|
| `plan` | Preview deletions (the default when no command is given). |
| `run` | Delete. Add `--force` to clean even when free space is fine. |
| `check [--notify]` | Disk usage table. Exits `2` if any disk is above `warn_used_percent`; `--notify` shows a desktop alert. |
| `init` | Write an example config. |
| `validate` | Report config mistakes, such as a missing path, a wrong type or a negative age. |
| `schedule HH:MM` / `unschedule` | Add or remove a daily cron job for `run`. |

All commands accept `-c/--config FILE`.

**Desktop alert when a disk gets full**, checked every 30 minutes:
```bash
(crontab -l; echo "*/30 * * * * DISPLAY=:0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus $(command -v disk-janitor) check --notify >/dev/null") | crontab -
```

## Testing

```bash
bash tests/test.sh
```

The suite builds throwaway folders with back-dated files and checks:
- age, pattern, depth and keep handling
- oldest-first deletion, and stopping at the target
- the free-space trigger
- refusal of protected paths
- not following symlinks
- config validation, and the command-line interface

## License

[MIT](LICENSE)
