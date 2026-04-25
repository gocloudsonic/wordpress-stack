#!/usr/bin/env bash
#
# /usr/local/sbin/mariadb-backup.sh
# wordpress-stack — daily MariaDB dump with 14-day retention
#
# This is a LOCAL backup. It is NOT a substitute for offsite backups.
# Pair this with restic/rclone pushing /var/backups/mariadb/ to S3-compatible
# storage (Backblaze B2, Wasabi, Cloudflare R2, etc.).
#

set -euo pipefail

BACKUP_DIR="/var/backups/mariadb"
RETENTION_DAYS=14
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
LOG_FILE="/var/log/mariadb-backup.log"

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE"; }

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

log "Starting backup"

# Get list of user databases (skip system databases)
DATABASES=$(mariadb -N -e "SHOW DATABASES;" | grep -Ev '^(information_schema|performance_schema|mysql|sys)$')

for DB in $DATABASES; do
    OUT_FILE="${BACKUP_DIR}/${DB}-${TIMESTAMP}.sql.gz"
    log "Dumping ${DB} -> ${OUT_FILE}"
    if mariadb-dump \
        --single-transaction \
        --quick \
        --routines \
        --triggers \
        --events \
        --skip-lock-tables \
        "$DB" 2>>"$LOG_FILE" | gzip -9 > "$OUT_FILE"; then
        chmod 600 "$OUT_FILE"
        log "  OK ($(du -h "$OUT_FILE" | cut -f1))"
    else
        log "  FAILED for ${DB}"
        rm -f "$OUT_FILE"
    fi
done

# Retention: delete dumps older than RETENTION_DAYS
log "Pruning backups older than ${RETENTION_DAYS} days"
find "$BACKUP_DIR" -name '*.sql.gz' -type f -mtime +${RETENTION_DAYS} -print -delete >> "$LOG_FILE" 2>&1

log "Backup complete"