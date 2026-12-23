# Installation / Linux

## Before starting

- Use a dedicated unprivileged Linux account and a local filesystem. Requires Bash 4+, GNU coreutils, GNU tar, GNU findutils, awk, grep and util-linux (flock/mountpoint), Java appropriate for your Minecraft version and [Tiiffi/mcrcon](https://github.com/Tiiffi/mcrcon) (the C client, not a similarly named incompatible tool).
- Install those dependencies using trusted distribution packages or the upstream instructions. No automated privileged installer is included.
- Initialize and stop Minecraft independently first; accept the EULA only if you agree to it. The existing server must contain its JAR, world directory with level.dat, and server.properties. This release is intended for a conventional Vanilla Java Edition dedicated server using the -jar ... nogui invocation.
- The server directory must be dedicated, writable, owned by your account, below a writable parent, not a mount point, and contain no symlinks/special files. Do not use nested mounts, shared/network filesystems, externally stored worlds, plugin databases, or a second service/manager that writes to it. Stop any other server/manager using these files before proceeding.
- Keep this project, config, password file and backup store outside the server directory. Use an empty dedicated backup directory, owned by you, with mode 700 (or let the manager create it). Keep independent offline backups. Backup archives include private server files such as server.properties; never publish them.
- Do not expose RCON to untrusted networks. Restrict access to its TCP port to local administration only using your firewall; router port forwarding must not expose it. The client connects exclusively to 127.0.0.1. RCON is not encrypted. Use a unique port for every server.

## Setup

Choose your own absolute paths and heap sizes. With Minecraft stopped, edit your server.properties (use your own randomly generated secret, not an example):

```properties
enable-rcon=true
rcon.port=25575
rcon.password=YOUR_OWN_LONG_RANDOM_PASSWORD
```

Store exactly that same password on one line in a separate private file outside both directories. Use 16–128 characters from letters, digits, underscore and hyphen. Set mode 600. Ensure server.properties itself is also private.

```bash
chmod 600 /your/private/password-file
chmod 600 /your/server/server.properties
cp config.example.conf config.conf
chmod 600 config.conf
nano config.conf
chmod +x start.sh
./start.sh --check
```

All paths in the sample are placeholders; edit them. A configuration is sourced as Bash code — use only your own trusted file. The check does not start Java, send RCON commands or initialize the backup store.
The JAR and world directory names must be simple relative ASCII names (letters, digits, underscores, dots and hyphens; no directory separators or spaces).

## Running and maintenance

```bash
./start.sh --run
```

Or specify your configuration: `./start.sh --run /your/path/config.conf`. Terminal output includes Java's console and the manager's log. Redirect output to a log outside the server and backup directories if desired. For detached operation use your own terminal multiplexer (e.g. screen/tmux) around the manager, not around Java. Use RCON for Minecraft console administration. Do not configure a second automatic restart supervisor.

To stop for maintenance press Ctrl+C in the manager terminal, or send SIGTERM to the manager PID (not an arbitrary Java PID). It tries RCON stop, waits, sends SIGTERM if necessary, and waits for Java to exit. It does not force SIGKILL. A long-running backup/command or unresponsive JVM can delay shutdown; investigate if it is stuck. A forced kill/power loss can leave auto-saving disabled until manually re-enabled or the server restarted; verify immediately. The manager's own shutdown does not count as an exit.

**Any other JVM exit counts, code 0 included.** An intentional restart via Minecraft stop also counts. Beware of rapid repeated restarts when AUTO_RESTORE=yes. No hung-server detection is implemented: a still-running JVM is not considered an exit.

## Backups and recovery

All time values are in seconds. RAM is MiB. The sample starts with auto-restore off. Backups start only after MIN_UPTIME_FOR_BACKUP; each successful copy schedules the next interval. Failed copies retry after BACKUP_RETRY_DELAY.

The manager serializes backup and supervision. It requests save-off and save-all flush over RCON, attempts save-on even after ambiguous failures, then verifies/publishes the archive. If save-on cannot be confirmed while Java remains alive, it stops the manager and requests shutdown. Live TAR uses disk write space and temporarily pauses world autosaves; large worlds may experience a saving pause. The TAR excludes top-level logs and crash-reports. Other files including dotfiles are copied. Live modifications can cause TAR to reject the copy. Even success is not a full point-in-time guarantee.

Stop the manager, then run:

```bash
./start.sh --list
```

The private backup store contains snapshot directories and the generation index. The first two successful snapshots only fill latest and previous; the third fills archive with the outgoing previous. Later, archive rotates only after ARCHIVE_INTERVAL, preserving an older recovery point. On failed backup the existing index is normally unchanged; interrupted publication may leave an unreferenced snapshot for manual inspection. Do not edit the index while the manager runs. Allow space for three TAR files plus a staging TAR, temporary restore tree and quarantined server trees. No automatic quarantine cleanup.

After independently testing extraction and startup of each backup on an isolated disposable server (different ports, not your production data), you may choose AUTO_RESTORE=yes. Every MAX_EXITS exits in EXIT_WINDOW triggers recovery. The newest valid snapshot is tried first; if repeated exits persist, older ones are attempted. There are at most three distinct restoration attempts per recovery incident. While recovering, backups are frozen until a continuous EXIT_WINDOW period and a responsive RCON list have been observed. If no usable candidate remains, the manager stops. A later manual manager launch starts a fresh in-memory exit counter; there is no persistent recovery incident journal in Alpha.

The restore stages a complete new tree, verifies the checksum and required contents including current RCON settings, moves the failed tree to a sibling .msrm-quarantine.* directory, then installs the staged tree. This two-rename operation is not power-loss atomic. If interrupted, stop everything and inspect the quarantine and staging directories before manually returning a tree. Never delete a quarantine until you have verified the restored server and exported any newer data you need. Invalid/missing required files at initial preflight stop the manager without restoration; manual recovery may be necessary. Backups are trusted local data only — do not import archives from other users.

## Uninstall

Stop the manager and wait for Java to exit. Remove this project directory manually if wanted; do not remove your server or backups. The script creates no services, automatic startup entries, or system modifications. Lock files may remain; an existing empty lock file is normal. No Java, Minecraft or external dependency removal is performed.

## References

- [Minecraft save commands](https://minecraft.wiki/w/Commands/save)
- [Tiiffi/mcrcon](https://github.com/Tiiffi/mcrcon)

## Manager exit status

- 0 — controlled stop.
- 1/2 — configuration, dependency, validation or usage error.
- 3 — exit limit reached with restoration disabled.
- 4 — recovery candidates unavailable/exhausted or restoration cannot continue.
- 5 — critical failure to confirm save-on, or restore sync failure.
