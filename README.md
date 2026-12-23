# Minecraft Server Recovery Manager — v0.1 Alpha

Lightweight Bash supervisor for a locally hosted Minecraft Java Edition server on Linux. The project originated in 2022 as the author's restart and backup scripts. Reworked in 2026 for a first public Alpha release.

[Polski — zacznij tutaj](START_HERE_PL.md) · [Installation / EN](docs/INSTALL.md) · [Instalacja / PL](docs/pl/INSTALL.md) · [Test report](docs/TEST_REPORT.md)

**Alpha, not production-ready.** The automated tests use simulated Java and RCON processes, not a real Minecraft server. Test with a disposable world first and maintain independent offline/off-site backups.

## What it does

- Directly launches your JVM and logs each exit status.
- Restarts after a configurable delay.
- Counts every unmanaged JVM exit in a sliding time window.
- Makes live, uncompressed TAR backups through local RCON with save-off, save-all flush and save-on.
- Keeps three distinct generations once enough backups have succeeded: latest, previous and a slower-rotating archive.
- Validates archives by SHA-256 and checks expected files before restoration.
- Optionally tries those generations in order when the exit limit is reached. Preserves the previous server tree in a sibling quarantine directory. Stops when candidates are exhausted.
- Avoids concurrent managed instances and overlapping backup/restore operations.

## Important warning: planned restarts count too

**A normal Minecraft exit (even exit code 0), including an intentional in-game/RCON stop used to restart the server, counts towards the anti-crash limit.** For example, three exits within 600 seconds can trigger rollback if enabled. To perform maintenance, stop the manager itself with Ctrl+C or SIGTERM, wait for it to stop Java, then start the manager again. Do not use the in-game stop command for maintenance while the manager is running. Rollback is disabled by default.

## Backup limitations

Live backups are best effort. Minecraft's save-off does not freeze all writes (notably player, advancement and statistics files). The tool rejects TAR errors and missing save acknowledgements, but checksums do not prove cross-file consistency or gameplay recoverability. A stable process and successful RCON response also do not prove the world is healthy. Mods, plugins, other editions, external databases and network filesystems have not been validated. Use genuine offline backups for important worlds.

The manager is for a dedicated, normal local directory with a pre-existing Java server, not a container, a shared folder, a mounted world tree, or a proxy. Never expose RCON publicly. Only the author's own scripts are shipped; Minecraft, Java and mcrcon are not bundled.

## Getting started

1. Read [installation](docs/INSTALL.md).
2. Copy `config.example.conf` to `config.conf`, and supply your own paths, memory, timings and local RCON settings.
3. Validate with `./start.sh --check`.
4. Test with `./start.sh --run` on a disposable world with auto-restore disabled.
5. Stop the manager; inspect and independently test your backups before opting in to restoration.

## Credits and licence

Piotr Danielewicz (rifraf775) — original 2022 concept and scripts, project owner.

ChatGPT (OpenAI) — AI-assisted collaboration, code review, implementation, tests and documentation.

[Full credits](docs/CREDITS.md)

MIT. Independent community project; not affiliated with Mojang Studios or Microsoft.
