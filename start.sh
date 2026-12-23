#!/usr/bin/env bash
# Minecraft Server Recovery Manager v0.1 Alpha
# SPDX-License-Identifier: MIT
set -u -o pipefail
umask 077
export LC_ALL=C

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
usage() {
    printf 'Usage: %s [--check|--list|--run] [CONFIG_PATH]\n' "$0"
}
mode=${1:---run}
case "$mode" in --check|--list|--run) ;; --help|-h) usage; exit 0;; *) usage; exit 2;; esac
(( $# <= 2 )) || die 'Too many arguments'
(( EUID != 0 )) || die 'Run as a dedicated unprivileged server user, not root.'
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || exit 1
config=${2:-"$here/config.conf"}
[[ -f "$config" && -O "$config" ]] || die 'Create your own trusted config.conf first.'
# shellcheck disable=SC1090
source "$config" || die 'Cannot load configuration'
for key in SERVER_DIR BACKUP_DIR SERVER_JAR WORLD_DIR JAVA_BIN JAVA_MIN_RAM_MIB JAVA_MAX_RAM_MIB MCRCON_BIN RCON_PORT RCON_PASSWORD_FILE RCON_TIMEOUT BACKUP_INTERVAL ARCHIVE_INTERVAL MIN_UPTIME_FOR_BACKUP BACKUP_RETRY_DELAY MAX_EXITS EXIT_WINDOW RESTART_DELAY STOP_TIMEOUT AUTO_RESTORE; do
    [[ -n "${!key:-}" ]] || die "Missing setting: $key"
done
for key in JAVA_MIN_RAM_MIB JAVA_MAX_RAM_MIB RCON_PORT RCON_TIMEOUT BACKUP_INTERVAL ARCHIVE_INTERVAL MIN_UPTIME_FOR_BACKUP BACKUP_RETRY_DELAY MAX_EXITS EXIT_WINDOW RESTART_DELAY STOP_TIMEOUT; do
    [[ "${!key}" =~ ^[1-9][0-9]{0,8}$ ]] || die "$key must be a positive integer (no leading zero)"
done
(( JAVA_MIN_RAM_MIB <= JAVA_MAX_RAM_MIB )) || die 'Minimum RAM exceeds maximum RAM'
(( RCON_PORT <= 65535 )) || die 'Invalid RCON port'
(( MAX_EXITS >= 2 && MAX_EXITS <= 100 )) || die 'MAX_EXITS must be 2..100'
(( ARCHIVE_INTERVAL > BACKUP_INTERVAL )) || die 'ARCHIVE_INTERVAL must exceed BACKUP_INTERVAL'
[[ "$AUTO_RESTORE" == yes || "$AUTO_RESTORE" == no ]] || die 'AUTO_RESTORE must be yes or no'
for name in "$SERVER_JAR" "$WORLD_DIR"; do
    [[ "$name" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ ]] || die 'JAR and world directory must be simple relative names'
done
[[ "$SERVER_JAR" == *.jar ]] || die 'SERVER_JAR must end in .jar'
for dep in realpath flock tar sha256sum find mktemp mv sync timeout mountpoint stat grep date sleep dirname basename rm rmdir mkdir awk; do
    command -v "$dep" >/dev/null || die "Missing dependency: $dep"
done
JAVA_BIN=$(type -P -- "$JAVA_BIN") || die 'Java executable not found'
MCRCON_BIN=$(type -P -- "$MCRCON_BIN") || die 'Tiiffi/mcrcon executable not found'
JAVA_BIN=$(realpath -e -- "$JAVA_BIN") || die 'Invalid Java executable path'
MCRCON_BIN=$(realpath -e -- "$MCRCON_BIN") || die 'Invalid mcrcon executable path'
for path in "$SERVER_DIR" "$BACKUP_DIR" "$RCON_PASSWORD_FILE"; do
    [[ "$path" == /* && "$path" != *$'\n'* ]] || die 'Paths must be absolute and single-line'
done
SERVER_DIR=$(realpath -e -- "$SERVER_DIR") || die 'Server directory does not exist'
BACKUP_DIR=$(realpath -m -- "$BACKUP_DIR") || die 'Invalid backup directory'
RCON_PASSWORD_FILE=$(realpath -e -- "$RCON_PASSWORD_FILE") || die 'Password file does not exist'
inside() { [[ "$1" == "$2" || "$1" == "$2/"* ]]; }
[[ "$SERVER_DIR" != / && "$BACKUP_DIR" != / ]] || die 'Root directory prohibited'
! inside "$SERVER_DIR" "$BACKUP_DIR" && ! inside "$BACKUP_DIR" "$SERVER_DIR" || die 'Server and backup paths must not overlap'
config=$(realpath -e -- "$config") || die 'Invalid configuration path'
! inside "$here" "$SERVER_DIR" && ! inside "$config" "$SERVER_DIR" && ! inside "$here" "$BACKUP_DIR" && ! inside "$config" "$BACKUP_DIR" || die 'Keep the manager and configuration outside the server and backup trees'
! inside "$RCON_PASSWORD_FILE" "$SERVER_DIR" && ! inside "$RCON_PASSWORD_FILE" "$BACKUP_DIR" || die 'RCON secret must be stored outside server and backup directories'
[[ -d "$SERVER_DIR" && -O "$SERVER_DIR" && -w "$SERVER_DIR" && -x "$SERVER_DIR" ]] || die 'Server directory must be owned by and writable to this user'
[[ "$(dirname -- "$SERVER_DIR")" != / ]] || die 'Use a dedicated server directory below a writable parent'
[[ -w "$(dirname -- "$SERVER_DIR")" ]] || die 'Server parent directory must be writable'
! mountpoint -q -- "$SERVER_DIR" || die 'Server directory must not be a mount point'
[[ -f "$RCON_PASSWORD_FILE" && -O "$RCON_PASSWORD_FILE" && $(stat -c '%a' "$RCON_PASSWORD_FILE") == 600 ]] || die 'Password file must be a regular file owned by you with mode 600'
password=$(< "$RCON_PASSWORD_FILE")
[[ "$password" =~ ^[a-zA-Z0-9_-]{16,128}$ ]] || die 'Use a 16–128 character ASCII password (letters, digits, underscore, hyphen)'
# Plain, unique server.properties entries are required; no Java escape sequences.
properties_ok() {
    local root=$1 line enabled=0 port=0 secret=0 ecount=0 pcount=0 scount=0
    [[ -f "$root/server.properties" && ! -L "$root/server.properties" ]] || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        line=${line%$'\r'}
        case "$line" in
            enable-rcon=*) ((ecount+=1)); [[ "$line" == enable-rcon=true ]] && enabled=1 ;;
            rcon.port=*) ((pcount+=1)); [[ "$line" == "rcon.port=$RCON_PORT" ]] && port=1 ;;
            rcon.password=*) ((scount+=1)); [[ "$line" == "rcon.password=$password" ]] && secret=1 ;;
        esac
    done < "$root/server.properties"
    (( enabled && port && secret && ecount == 1 && pcount == 1 && scount == 1 ))
}
no_mounts() {
    local root=$1 a b c d target rest
    [[ -r /proc/self/mountinfo ]] || return 1
    while IFS=' ' read -r a b c d target rest; do
        target=${target//\\040/ }
        target=${target//\\011/$'\t'}
        target=${target//\\012/$'\n'}
        target=${target//\\134/\\}
        if inside "$target" "$root"; then return 1; fi
    done </proc/self/mountinfo
    return 0
}
tree_ok() {
    local root=$1 bad
    [[ -f "$root/$SERVER_JAR" && -s "$root/$SERVER_JAR" && -f "$root/$WORLD_DIR/level.dat" && -s "$root/$WORLD_DIR/level.dat" ]] || return 1
    properties_ok "$root" && no_mounts "$root" || return 1
    bad=$(find "$root" ! -type d ! -type f -print -quit) || return 1
    [[ -z "$bad" ]]
}
tree_ok "$SERVER_DIR" || die 'Server JAR, world level.dat and matching RCON settings required; mount points, symlinks and special files are unsupported'
[[ ! -e "$BACKUP_DIR" || ( -d "$BACKUP_DIR" && -O "$BACKUP_DIR" && -w "$BACKUP_DIR" && $(stat -c '%a' "$BACKUP_DIR") == 700 ) ]] || die 'Existing backup directory must be owned by you with mode 700'
if [[ "$mode" == --check ]]; then
    log 'Configuration valid. No Minecraft process started, no RCON commands sent, no backup changed.'
    exit 0
fi

# Stable lock outside the swap directory; separate lock also protects backup store.
lock_path="$(dirname -- "$SERVER_DIR")/.$(basename -- "$SERVER_DIR").msrm.lock"
[[ ! -L "$lock_path" ]] || die 'Unexpected lock symlink'
exec 8>>"$lock_path" || die 'Cannot open server lock'
flock -n 8 || die 'Another manager or its child still holds the server lock'
if [[ "$mode" == --list && ! -d "$BACKUP_DIR" ]]; then
    log 'No backup store yet.'; exit 0
fi
mkdir -p -- "$BACKUP_DIR" || die 'Cannot create backup directory'
[[ -d "$BACKUP_DIR" && -O "$BACKUP_DIR" && $(stat -c '%a' "$BACKUP_DIR") == 700 ]] || die 'Unsafe backup directory'
[[ ! -L "$BACKUP_DIR/.msrm.lock" ]] || die 'Unexpected backup lock symlink'
exec 9>>"$BACKUP_DIR/.msrm.lock" || die 'Cannot open backup lock'
flock -n 9 || die 'Another manager or its child still holds the backup lock'
owner_file="$BACKUP_DIR/owner"
index="$BACKUP_DIR/generations"
if [[ ! -e "$owner_file" ]]; then
    [[ "$mode" == --run ]] || die 'Backup store has not been initialized'
    other=$(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 ! -name .msrm.lock -print -quit) || die 'Cannot inspect backup directory'
    [[ -z "$other" ]] || die 'Backup directory must initially be empty'
    printf '%s\n' "$SERVER_DIR" > "$owner_file" || die 'Cannot initialize backup store'
fi
[[ -f "$owner_file" && ! -L "$owner_file" && $(< "$owner_file") == "$SERVER_DIR" ]] || die 'Backup store belongs to a different server'

valid_id() { [[ "$1" == - || "$1" =~ ^snap-[0-9]{10,12}-[a-zA-Z0-9]{8}$ ]]; }
load_index() {
    latest=- previous=- archive=- archive_at=0
    if [[ -e "$index" ]]; then
        [[ -f "$index" && ! -L "$index" ]] || return 1
        local extra
        read -r latest previous archive archive_at extra < "$index" || return 1
        valid_id "$latest" && valid_id "$previous" && valid_id "$archive" || return 1
        [[ "$archive_at" =~ ^(0|[1-9][0-9]{0,11})$ && -z "$extra" ]] || return 1
        [[ "$latest" == - || "$latest" != "$previous" && "$latest" != "$archive" ]] || return 1
        [[ "$previous" == - || "$previous" != "$archive" ]] || return 1
    fi
}
load_index || die 'Backup generation index is invalid; no changes made'
if [[ "$mode" == --list ]]; then
    printf 'latest:   %s\nprevious: %s\narchive:  %s\n' "$latest" "$previous" "$archive"
    exit 0
fi

stopping=0 pid=0 fatal_status=0
trap 'stopping=1' INT TERM HUP
alive() { (( pid > 0 )) && kill -0 "$pid" 2>/dev/null; }
rcon() { MCRCON_PASS="$password" timeout --kill-after=5 "$RCON_TIMEOUT" "$MCRCON_BIN" -c -H 127.0.0.1 -P "$RCON_PORT" "$1" 2>/dev/null; }
# Never query arbitrary remote servers; refuse to start when local RCON port is occupied.
port_busy() { timeout 2 bash -c 'exec 3<>"/dev/tcp/127.0.0.1/$1"' _ "$RCON_PORT" 2>/dev/null; }
resume_saves() {
    local reply
    reply=$(rcon 'save-on') || return 1
    [[ "$reply" == *'Automatic saving is now enabled'* || "$reply" == *'Saving is already turned on'* ]]
}
stop_java() {
    local deadline
    if alive; then
        log 'Maintenance shutdown requested; not counting this exit.'
        rcon stop >/dev/null || log 'RCON stop unconfirmed; waiting briefly before SIGTERM.'
        deadline=$((SECONDS + STOP_TIMEOUT))
        while alive && (( SECONDS < deadline )); do sleep 1; done
        if alive; then
            log 'Sending SIGTERM to the managed Java process. No forced SIGKILL.'
            kill -TERM "$pid" 2>/dev/null || true
        fi
        while alive; do sleep 1; done
    fi
    (( pid > 0 )) && wait "$pid" 2>/dev/null || true
    pid=0
}
# Only remove the two known files of our own unreferenced snapshot.
drop_snapshot() {
    local id=$1 dir
    [[ "$id" != - ]] && valid_id "$id" || return 0
    dir="$BACKUP_DIR/$id"
    [[ -d "$dir" && ! -L "$dir" ]] || return 0
    rm -f -- "$dir/server.tar" "$dir/sha256" && rmdir -- "$dir" 2>/dev/null || log "Retained extra files in $id"
}
archive_has_required_files() {
    local file=$1
    tar -tf "$file" | awk -v jar="./$SERVER_JAR" -v world="./$WORLD_DIR/level.dat" '$0==jar {a=1} $0==world {b=1} $0=="./server.properties" {c=1} END {exit !(a&&b&&c)}'
}
verify_snapshot() {
    local id=$1 expected actual dir
    [[ "$id" != - ]] && valid_id "$id" || return 1
    dir="$BACKUP_DIR/$id"
    [[ -d "$dir" && ! -L "$dir" && -f "$dir/server.tar" && ! -L "$dir/server.tar" && -f "$dir/sha256" && ! -L "$dir/sha256" ]] || return 1
    expected=$(< "$dir/sha256")
    [[ "$expected" =~ ^[0-9a-f]{64}$ ]] || return 1
    actual=$(sha256sum < "$dir/server.tar") || return 1
    [[ "${actual%% *}" == "$expected" ]] && archive_has_required_files "$dir/server.tar"
}
publish_snapshot() {
    local stage=$1 id now fresh old_latest old_previous old_archive new_archive new_archive_at retired
    now=$(date +%s) || return 1
    id="snap-$now-${stage##*.}"
    valid_id "$id" || return 1
    old_latest=$latest old_previous=$previous old_archive=$archive
    new_archive=$archive new_archive_at=$archive_at
    if [[ "$old_previous" != - ]] && { [[ "$archive" == - ]] || (( now - archive_at >= ARCHIVE_INTERVAL )); }; then
        new_archive=$old_previous new_archive_at=$now
    fi
    [[ ! -e "$BACKUP_DIR/$id" ]] || return 1
    sync -f "$stage" || return 1
    mv -T -- "$stage" "$BACKUP_DIR/$id" || return 1
    fresh=$(mktemp "$BACKUP_DIR/.index.XXXXXXXX") || return 1
    if ! printf '%s %s %s %s\n' "$id" "$old_latest" "$new_archive" "$new_archive_at" > "$fresh" ||
       ! sync -f "$fresh" || ! mv -T -- "$fresh" "$index"; then
        log "Index update failed; snapshot retained as orphan: $id"
        return 1
    fi
    latest=$id previous=$old_latest archive=$new_archive archive_at=$new_archive_at
    if ! sync -f "$BACKUP_DIR"; then
        log 'Index sync failed. Old snapshots retained.'
        return 1
    fi
    for retired in "$old_latest" "$old_previous" "$old_archive"; do
        if [[ "$retired" != "$latest" && "$retired" != "$previous" && "$retired" != "$archive" ]]; then
            drop_snapshot "$retired"
        fi
    done
    log "Backup published. latest=$latest previous=$previous archive=$archive"
}
backup() {
    local stage reply ok=0 digest
    alive && (( ! stopping )) && tree_ok "$SERVER_DIR" || return 1
    stage=$(mktemp -d "$BACKUP_DIR/.stage.XXXXXXXX") || return 1
    log 'Live backup starting (best effort; not a filesystem snapshot).'
    # Even if the save-off reply is lost, attempt save-on before leaving this operation.
    if reply=$(rcon 'save-off') && [[ "$reply" == *'Automatic saving is now disabled'* ]] &&
       (( ! stopping )) && alive &&
       reply=$(rcon 'save-all flush') && [[ "$reply" == *'Saved the game'* ]] &&
       (( ! stopping )) && alive; then
        if tar --exclude='./logs' --exclude='./crash-reports' -C "$SERVER_DIR" -cf "$stage/server.tar" . && alive; then
            ok=1
        fi
    fi
    if alive; then
        if ! resume_saves && ! resume_saves; then
            log 'CRITICAL: save-on not confirmed; requesting safe shutdown.'
            fatal_status=5
            stopping=1
            ok=0
        fi
    else
        ok=0
    fi
    if (( ok && ! stopping )) &&
       digest=$(sha256sum < "$stage/server.tar") &&
       printf '%s\n' "${digest%% *}" > "$stage/sha256" &&
       archive_has_required_files "$stage/server.tar" && publish_snapshot "$stage"; then
        return 0
    fi
    # stage is a private directory created above, not a live server or previous snapshot.
    if [[ -d "$stage" && ! -L "$stage" ]]; then
        rm -f -- "$stage/server.tar" "$stage/sha256"
        rmdir -- "$stage" || true
    fi
    log 'Backup did not complete; no old generation was intentionally removed.'
    return 1
}
restore() {
    local id=$1 parent staged quarantine
    ! alive && (( ! stopping )) && no_mounts "$SERVER_DIR" || return 1
    if ! verify_snapshot "$id"; then log "Skipping absent/damaged snapshot: $id"; return 1; fi
    parent=$(dirname -- "$SERVER_DIR")
    staged=$(mktemp -d "$parent/.msrm-restore.XXXXXXXX") || return 1
    if ! tar --no-same-owner --no-same-permissions -xf "$BACKUP_DIR/$id/server.tar" -C "$staged" ||
       ! tree_ok "$staged" || ! sync -f "$staged" || (( stopping )); then
        log "Restore staging failed; live server untouched. Inspect $staged"
        return 1
    fi
    quarantine=$(mktemp -d "$parent/.msrm-quarantine.XXXXXXXX") || return 1
    # The old directory remains intact, including logs, dotfiles and latest progress.
    if ! mv -T -- "$SERVER_DIR" "$quarantine/server"; then log 'Could not quarantine server; restore aborted'; return 1; fi
    if ! mv -T -- "$staged" "$SERVER_DIR"; then
        if [[ ! -e "$SERVER_DIR" ]] && mv -T -- "$quarantine/server" "$SERVER_DIR"; then
            log "Restore failed; original directory returned. Inspect $staged"
        else
            log "CRITICAL: original directory is at $quarantine/server; manual intervention required."
            stopping=1
        fi
        return 1
    fi
    sync -f "$parent" || { log 'Restore sync failed; stopping for inspection.'; fatal_status=5; stopping=1; }
    log "Restored $id; former server: $quarantine/server"
    return 0
}

declare -a exits=() candidates=()
recovering=0 attempt=0
next_backup=$SECONDS
log "MSRM v0.1 Alpha. Every unmanaged JVM exit counts (including exit code 0); AUTO_RESTORE=$AUTO_RESTORE"
while (( ! stopping )); do
    tree_ok "$SERVER_DIR" || die 'Server tree no longer validates; manual intervention required'
    port_busy && die 'Local RCON port already occupied; refusing to start another server'
    # No Screen exit-code ambiguity; the JVM itself is our child. It inherits locks.
    (cd -- "$SERVER_DIR" && exec "$JAVA_BIN" "-Xms${JAVA_MIN_RAM_MIB}M" "-Xmx${JAVA_MAX_RAM_MIB}M" -jar "$SERVER_JAR" nogui) </dev/null &
    pid=$!
    started=$SECONDS
    log "Java started: PID $pid"
    while alive && (( ! stopping )); do
        # Only leave recovery after sustained uptime and a responsive RCON endpoint.
        if (( recovering && SECONDS - started >= EXIT_WINDOW )); then
            if reply=$(rcon list) && [[ "$reply" == *'players online'* || "$reply" == *'players are online'* ]]; then
                recovering=0 attempt=0 candidates=() exits=()
                log 'Recovery observation window passed (uptime and RCON only; not proof of world health).'
            fi
        fi
        if (( ! recovering && SECONDS - started >= MIN_UPTIME_FOR_BACKUP && SECONDS >= next_backup )); then
            if backup; then next_backup=$((SECONDS + BACKUP_INTERVAL))
            else next_backup=$((SECONDS + BACKUP_RETRY_DELAY)); fi
        fi
        (( stopping )) || sleep 1
    done
    if (( stopping )); then stop_java; break; fi
    wait "$pid"; rc=$?
    pid=0
    (( stopping )) && break
    now=$SECONDS
    recent=()
    for when in "${exits[@]}"; do (( now - when <= EXIT_WINDOW )) && recent+=("$when"); done
    exits=("${recent[@]}" "$now")
    log "Java exit status=$rc; recent exits=${#exits[@]}/$MAX_EXITS within ${EXIT_WINDOW}s"
    if (( ${#exits[@]} >= MAX_EXITS )); then
        if [[ "$AUTO_RESTORE" != yes ]]; then log 'Limit reached; AUTO_RESTORE disabled. Stopping without changing server files.'; exit 3; fi
        if (( ! recovering )); then
            candidates=("$latest" "$previous" "$archive")
            attempt=0 recovering=1
        fi
        restored=0
        while (( attempt < ${#candidates[@]} && ! stopping )); do
            candidate=${candidates[attempt]}
            ((attempt+=1))
            [[ "$candidate" != - ]] || continue
            if restore "$candidate"; then restored=1; exits=(); break; fi
        done
        if (( ! restored )); then log 'No remaining usable backup; stopping. All quarantines retained.'; exit 4; fi
    fi
    if (( ! stopping )); then
        log "Restart in ${RESTART_DELAY}s; Ctrl+C or SIGTERM to manager for maintenance."
        deadline=$((SECONDS + RESTART_DELAY))
        while (( SECONDS < deadline && ! stopping )); do sleep 1; done
    fi
done
log 'Manager stopped.'
exit "$fatal_status"
