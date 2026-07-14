# Changelog

All notable changes to M'JIMS DB Backup are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.0.0] — 2026-07-13

First release. M'JIMS DB Backup grew out of a single backup script into a
modular Linux tool.

### Added
- `mjims-db` CLI: `backup`, `restore`, `status`, `config`, `logs`, `cron`,
  `update`, `uninstall`, `version`, `help`
- Interactive installer (`install.sh`) with system checks, live database
  connection test, cloud setup, SMTP notifications and cron scheduling
- MySQL / MariaDB and PostgreSQL support, one verified `.sql.gz` dump per database
- Built-in cloud manager (`mjims-db cloud add|list|remove|test`): Google Drive,
  OneDrive, Dropbox, Mega, S3, FTP, SFTP, NAS (SMB), WebDAV — the transfer
  engine (rclone) is an internal dependency behind a driver interface
  (`lib/cloud/`, `CLOUD_DRIVER`)
- Headless OAuth authorization for Google Drive / OneDrive / Dropbox on
  servers without a browser: SSH tunnel or paste-a-code, chosen in the wizard
- Cloud-aware restore: transparently downloads a backup when no local copy exists
- Local + cloud retention policy
- HTML email reports over SMTP (via curl)
- Interactive restore with double confirmation
- Uninstaller and updater
