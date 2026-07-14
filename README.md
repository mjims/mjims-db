# M'JIMS DB Backup

> Automatic database backup solution for Linux servers — MySQL / MariaDB / PostgreSQL, local retention, cloud upload, email reports, scheduled with cron.

```
███╗   ███╗     ██╗██╗███╗   ███╗███████╗
████╗ ████║     ██║██║████╗ ████║██╔════╝
██╔████╔██║     ██║██║██╔████╔██║███████╗
██║╚██╔╝██║██   ██║██║██║╚██╔╝██║╚════██║
██║ ╚═╝ ██║╚█████╔╝██║██║ ╚═╝ ██║███████║
╚═╝     ╚═╝ ╚════╝ ╚═╝╚═╝     ╚═╝╚══════╝

             DB BACKUP TOOL
```

## Features

- ✅ **MySQL / MariaDB** and **PostgreSQL** — one compressed dump per database
- ✅ **Interactive installer** — answer a few questions, everything is configured
- ✅ **Built-in cloud manager** — Google Drive, OneDrive, Dropbox, Mega, S3, FTP, SFTP, NAS (SMB), WebDAV/Nextcloud
- ✅ **Retention policy** — old backups are removed locally and in the cloud
- ✅ **Email reports** over SMTP (Gmail, OVH, Zoho, Outlook, your own server) — no flaky `mail` command
- ✅ **Scheduled backups** — daily / weekly / monthly through `/etc/cron.d`
- ✅ **Backup verification** — every dump is gzip-tested and size-checked
- ✅ **Interactive restore** with double confirmation — pulls from the cloud if the local copy is gone

## Installation

```bash
git clone https://github.com/mjims/mjims-db.git
cd mjims-db
sudo ./install.sh
```

The installer checks your system, asks for your database credentials (and tests
them immediately), then optionally configures cloud upload, email notifications
and the backup schedule. It finishes by running a real first backup.

## Usage

```bash
mjims-db backup              # run a backup of all databases now
mjims-db backup --db shop    # backup a single database
mjims-db restore             # restore a database (interactive)
mjims-db status              # configuration, last backup, schedule
mjims-db cloud add           # connect a cloud provider (guided)
mjims-db cloud list          # show configured cloud providers
mjims-db cloud test          # test the connection (latency, free space)
mjims-db cloud remove        # remove a cloud provider
mjims-db config              # show configuration (passwords masked)
mjims-db config edit         # edit configuration in $EDITOR
mjims-db logs                # last log lines
mjims-db logs -f             # follow the log
mjims-db cron                # show the schedule
mjims-db cron enable         # (re)install the schedule from the config
mjims-db cron disable        # remove the schedule
mjims-db update              # update to the latest version
mjims-db uninstall           # remove from the system
mjims-db version
mjims-db help
```

## How it works

Each run creates one dated folder with one compressed dump per database:

```
/var/backups/mjims-db/
└── 2026-07-13/
    ├── shop_2026-07-13.sql.gz
    ├── blog_2026-07-13.sql.gz
    └── crm_2026-07-13.sql.gz
```

MySQL dumps use `--single-transaction --quick --skip-lock-tables`, so InnoDB
tables are backed up without locking your production. Every dump is verified
(`gzip -t` + non-empty check) before being reported as OK. If cloud upload is
enabled, the dated folder is copied to your cloud provider, and the retention
policy is applied on both sides.

### Cloud providers

Cloud storage is managed entirely from M'JIMS — you never have to configure
the underlying engine yourself:

```
$ sudo mjims-db cloud add

  1) Google Drive
  2) OneDrive
  3) Dropbox
  4) Mega
  5) Amazon S3 (or compatible)
  6) FTP
  7) SFTP
  8) NAS (SMB)
  9) WebDAV / Nextcloud
```

Transfers are powered by [rclone](https://rclone.org) under the hood (installed
automatically), wrapped behind a driver interface (`lib/cloud/`) — swapping the
engine one day means changing one file, not the whole tool.

#### Headless servers (no browser)

Google Drive, OneDrive and Dropbox require a one-time browser authorization.
On a server without a browser, the wizard offers two ways to do it from your
own computer:

1. **SSH tunnel** (recommended — nothing to install): open a second terminal
   on your computer, run
   `ssh -L 53682:127.0.0.1:53682 user@your-server`, then open the
   authorization link shown by the wizard in your local browser.
2. **Paste a code**: install rclone on your computer, run
   `rclone authorize "drive"` there, and paste the resulting code into the
   wizard.

## Configuration

Everything lives in `/etc/mjims-db/mjims-db.conf` (root-only, `chmod 600`):

| Key | Description |
|---|---|
| `DB_TYPE` | `mysql` or `pgsql` |
| `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD` | connection settings |
| `EXCLUDE_DBS` | comma-separated databases to skip |
| `LOCAL_BACKUP_ROOT` | where dated backup folders are written |
| `RETENTION_DAYS` | delete backups older than N days (0 = keep forever) |
| `CLOUD_DRIVER` | cloud engine driver (`rclone`) |
| `RCLONE_REMOTE` | upload target `<provider>:<folder>` (empty = cloud disabled) |
| `NOTIFY_ENABLED`, `SMTP_*` | email report settings |
| `CRON_ENABLED`, `CRON_FREQUENCY`, `CRON_TIME`, `CRON_DAY` | schedule |

After editing the schedule, apply it with `mjims-db cron enable`.

## Restore

See [docs/RESTORE.md](docs/RESTORE.md). Short version:

```bash
sudo mjims-db restore
```

Pick a date, pick a dump, retype the database name to confirm — done.

## Requirements

- Linux with bash 4+
- `mysqldump`/`mysql` or `pg_dump`/`psql` (client for your database)
- `gzip`, `find`, `curl`
- optional: `pv` (progress bars); the cloud engine is installed automatically when needed

## Project layout

```
mjims-db          CLI entry point
install.sh        interactive installer
uninstall.sh      uninstaller
update.sh         updater (run from a fresh clone)
lib/              one module per concern (backup, restore, cloud, mail, cron, …)
lib/cloud/        cloud engine drivers (rclone today, more possible tomorrow)
templates/        config, cron and mail templates
docs/             CHANGELOG, RESTORE guide
```

## License

[MIT](LICENSE) — © 2026 Edouard DENLA (M'JIMS)
