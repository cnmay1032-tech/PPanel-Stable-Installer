#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
INSTALL_DIR="${PPANEL_INSTALL_DIR:-/opt/ppanel}"
BACKUP_DIR="${PPANEL_BACKUP_DIR:-$INSTALL_DIR/backups}"
die(){ echo "ERROR: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root"
[[ -d "$INSTALL_DIR" && -f "$INSTALL_DIR/compose.yaml" && -f "$INSTALL_DIR/.env" ]] || die "PPanel installation not found at $INSTALL_DIR"
command -v docker >/dev/null || die "docker is required"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
work="$(mktemp -d "$BACKUP_DIR/.ppanel-backup.XXXXXX")"
trap 'rm -rf "$work"' EXIT
cd "$INSTALL_DIR"
docker compose exec -T postgres pg_dump -U ppanel -d ppanel -Fc > "$work/ppanel.dump"
[[ -s "$work/ppanel.dump" ]] || die "database dump is empty"
mkdir -p "$work/config"
cp -a .env compose.yaml Caddyfile "$work/config/"
cp -a etc "$work/config/"
cp -a web "$work/config/"
docker compose config --quiet || die "compose config invalid; refusing backup metadata"
tar -C "$work" -czf "$BACKUP_DIR/ppanel-$stamp.tar.gz" config
chmod 600 "$BACKUP_DIR/ppanel-$stamp.tar.gz"
mv "$work/ppanel.dump" "$BACKUP_DIR/ppanel-$stamp.dump"
chmod 600 "$BACKUP_DIR/ppanel-$stamp.dump"
(
 cd "$BACKUP_DIR"
 sha256sum "ppanel-$stamp.tar.gz" "ppanel-$stamp.dump" > "ppanel-$stamp.sha256"
 chmod 600 "ppanel-$stamp.sha256"
)
echo "Backup completed:"
echo "  $BACKUP_DIR/ppanel-$stamp.dump"
echo "  $BACKUP_DIR/ppanel-$stamp.tar.gz"
echo "  $BACKUP_DIR/ppanel-$stamp.sha256"
echo "IMPORTANT: backups contain secrets and customer data. Copy them to encrypted off-host storage."
