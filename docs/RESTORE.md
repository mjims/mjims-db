# Restoring a database

## Interactive restore (recommended)

```bash
sudo mjims-db restore
```

The tool walks you through it:

1. **Pick a backup date** — dated folders found in `LOCAL_BACKUP_ROOT`.
   If there is no local backup, M'JIMS automatically lists the backups
   available on your cloud provider and downloads the one you pick.
2. **Pick a dump file** — one `.sql.gz` per database; the file is gzip-tested first
3. **Choose the target database** — defaults to the original name
4. **Confirm** — you must retype the database name; restoring **overwrites** its data
5. The database is created if it does not exist, then the dump is loaded

## Manual restore (without mjims-db)

The dumps are plain SQL, gzip-compressed — they restore with standard tools:

```bash
# MySQL / MariaDB
gunzip -c shop_2026-07-10.sql.gz | mysql -h 127.0.0.1 -u root -p shop

# PostgreSQL
gunzip -c shop_2026-07-10.sql.gz | psql -h 127.0.0.1 -U postgres -d shop
```

## Good practices

- Test your restores regularly — a backup that was never restored is a hope,
  not a backup.
- Restore into a scratch database first (`mjims-db restore`, then enter a new
  name like `shop_test`) to check the contents before touching production.
