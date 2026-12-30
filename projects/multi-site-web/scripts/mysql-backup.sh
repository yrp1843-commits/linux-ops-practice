#!/usr/bin/env bash
# mysqldump 双库备份，保留最近 7 天
set -euo pipefail
BACKUP_DIR=/root/backup
DATE=$(date +%F)
mkdir -p "$BACKUP_DIR"
for db in site1db site2db; do
  mysqldump -S /tmp/mysql.sock -uroot -p'<your-password>' \
    --single-transaction "$db" > "$BACKUP_DIR/${db}-${DATE}.sql"
done
find "$BACKUP_DIR" -name '*.sql' -mtime +7 -delete
echo "backup done: $DATE"
ls -lh "$BACKUP_DIR"
