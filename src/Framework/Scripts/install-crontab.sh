#!/usr/bin/env bash
# Installs this site's cron jobs into the current user's crontab.
# Usage: install-crontab.sh CRONTAB_FILE APPHOME
#
# Other sites on the server have jobs in the same crontab, so only the lines
# that mention APPHOME/ are replaced; every other line is kept, in order. The
# old crontab is saved in APPHOME/logs/crontab-backups before it is changed.
# If the current crontab cannot be read, nothing is changed.
set -eo pipefail

SOURCE="$1"
APPHOME="${2%/}"
if [ ! -s "$SOURCE" ] || [ -z "$APPHOME" ] || [ ! -d "$APPHOME" ]; then
  echo "Usage: install-crontab.sh CRONTAB_FILE APPHOME" >&2
  exit 1
fi

# A job that does not mention APPHOME/ would not be recognised as this site's
# on the next deploy, and would be added again every time.
if stray=$(grep -vE '^[[:space:]]*(#|$)' "$SOURCE" | grep -vF "$APPHOME/"); then
  echo "Every job in $SOURCE must mention $APPHOME/; these do not:" >&2
  echo "$stray" >&2
  exit 1
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# crontab -l also fails when the user has no crontab yet, which is fine. Any
# other failure must stop here, or the other sites' jobs would be lost.
if ! LC_ALL=C crontab -l > "$WORK/current" 2> "$WORK/error"; then
  if ! grep -qi '^no crontab for' "$WORK/error"; then
    echo "Could not read the current crontab, so it was not changed:" >&2
    cat "$WORK/error" >&2
    exit 1
  fi
  : > "$WORK/current"
fi

# Put this site's jobs where its first job was, or at the end if it had none.
awk -v site="$APPHOME/" '
  FNR == NR { jobs = jobs $0 "\n"; next }
  index($0, site) { if (!done) { printf "%s", jobs; done = 1 } next }
  { print }
  END { if (!done) printf "%s", jobs }
' "$SOURCE" "$WORK/current" > "$WORK/new"

if cmp -s "$WORK/current" "$WORK/new"; then
  echo "The crontab is already up to date"
  exit 0
fi

if [ -s "$WORK/current" ]; then
  BACKUP="$APPHOME/logs/crontab-backups/crontab-$(date +%Y%m%d%H%M%S).dat"
  mkdir -p "$(dirname "$BACKUP")"
  cp "$WORK/current" "$BACKUP"
  echo "Saved the old crontab to $BACKUP"
fi
crontab "$WORK/new"
echo "Installed the cron jobs from $SOURCE"
