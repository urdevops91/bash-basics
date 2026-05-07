#!/usr/bin/env bash
# =============================================================================
# backup.sh — Timestamped tar.gz backup with logging, cleanup, and alerting
# =============================================================================

# Fail immediately on errors, undefined variables, or pipe failures
set -euo pipefail

# ─── Configuration ────────────────────────────────────────────────────────────
readonly BACKUP_DIR="/backups"
readonly LOG_FILE="/var/log/backup.log"
readonly RETENTION_DAYS=7
readonly ALERT_EMAIL="${ALERT_EMAIL:-}"          # Set via environment variable
readonly TIMESTAMP=$(date '+%Y-%m-%d_%H-%M-%S')
readonly SCRIPT_NAME=$(basename "$0")

# ─── Logging ──────────────────────────────────────────────────────────────────
log() {
  local level="$1"; shift
  local message="$*"
  local entry="[$(date '+%Y-%m-%d %H:%M:%S')] [$level] $message"
  echo "$entry" >> "$LOG_FILE" 2>/dev/null || true
  echo "$entry" >&2
}
log_info()    { log "INFO"    "$@"; }
log_error()   { log "ERROR"   "$@"; }

# ─── Email alert on failure (Requirement 7) ───────────────────────────────────
send_alert() {
  local subject="$1"
  local body="$2"
  [[ -z "$ALERT_EMAIL" ]] && return 0

  if command -v mail &>/dev/null; then
    echo "$body" | mail -s "$subject" "$ALERT_EMAIL"
  fi
}

# ─── Cleanup handler on Error ─────────────────────────────────────────────────
BACKUP_FILE=""
cleanup_on_error() {
  local exit_code=$?
  if [[ $exit_code -ne 0 ]]; then
    local msg="Backup FAILED for '${SOURCE_DIR:-unknown}' (exit $exit_code). See $LOG_FILE"
    log_error "$msg"
    send_alert "[$SCRIPT_NAME] Backup failure — $(hostname) $TIMESTAMP" "$msg"
    
    # Remove partial archive if it exists
    if [[ -n "$BACKUP_FILE" && -f "$BACKUP_FILE" ]]; then
      rm -f "$BACKUP_FILE"
    fi
  fi
}
trap cleanup_on_error EXIT

# ─── Argument parsing (Requirement 1) ─────────────────────────────────────────
if [[ $# -eq 0 ]]; then
  echo "Usage: $SCRIPT_NAME <source_directory>"
  exit 1
fi
SOURCE_DIR="${1%/}"

# ─── Pre-flight checks (Requirement 4) ────────────────────────────────────────
# Check if source exists
if [[ ! -e "$SOURCE_DIR" ]]; then
  log_error "Source not found: '$SOURCE_DIR'"
  exit 2
fi

# Ensure backup directory exists
if [[ ! -d "$BACKUP_DIR" ]]; then
  mkdir -p "$BACKUP_DIR" || { log_error "Failed to create: $BACKUP_DIR"; exit 4; }
fi

# Check Disk Space
source_kb=$(du -sk "$SOURCE_DIR" 2>/dev/null | awk '{print $1}') || source_kb=0
available_kb=$(df -Pk "$BACKUP_DIR" 2>/dev/null | awk 'NR==2 {print $4}') || available_kb=99999999
required_kb=$(( source_kb * 110 / 100 ))

if (( available_kb < required_kb )); then
  log_error "Disk full: need ~${required_kb} KB, only ${available_kb} KB available"
  exit 6
fi

# ─── Core backup (Requirements 2 & 3) ─────────────────────────────────────────
source_basename=$(basename "$SOURCE_DIR")
BACKUP_FILE="${BACKUP_DIR}/${source_basename}_${TIMESTAMP}.tar.gz"

log_info "Starting backup: '$SOURCE_DIR' → '$BACKUP_FILE'"
parent_dir=$(dirname "$SOURCE_DIR")

if tar -czf "$BACKUP_FILE" -C "$parent_dir" "$source_basename" 2>/dev/null; then
  log_info "Backup SUCCESS: $BACKUP_FILE"
else
  log_error "tar failed while writing $BACKUP_FILE"
  exit 7
fi

# ─── Bonus: Remove old backups (Requirement 6) ────────────────────────────────
log_info "Purging backups older than $RETENTION_DAYS days..."
find "$BACKUP_DIR" -maxdepth 1 -name "*.tar.gz" -mtime "+${RETENTION_DAYS}" -delete 2>/dev/null

log_info "=== $SCRIPT_NAME completed successfully ==="
