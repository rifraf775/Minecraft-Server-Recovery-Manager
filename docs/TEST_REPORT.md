# v0.1 Alpha — test report

## Scope
 
**Result: 10/10 integration tests passed (67.351 seconds); Bash syntax check passed.**

Linux workspace. Bash syntax validation and 10 automated integration simulations using temporary directories, fake Java/RCON executables and actual GNU TAR, checksums, process supervision, filesystem operations and locks. Python 3 standard library is used for the test runner only.

Run the tests as an unprivileged user:

```bash
bash -n start.sh
python3 tests/test_manager.py
```

| Test | Expected result |
|---|---|
| Read-only check / invalid RAM | No backup store or RCON commands; reversed heap bounds rejected |
| Overlapping paths / symlinks | Validation rejects both |
| Maintenance and instance lock | Second manager refused; controlled termination does not count |
| Backup rotation | Latest/previous/archive distinct, older archive retained across normal rotation |
| Archive aging | Archive eventually rotates according to configured interval |
| Failed save-all flush | Existing generation index preserved, save-on attempted |
| Clean JVM exits | Exit code 0 also counts; default AUTO_RESTORE=no stops at threshold |
| Missing backup | Automatic mode stops without changing the server tree |
| Corrupt latest | Skips checksum mismatch, restores previous and preserves former tree including a dotfile |
| Recovery exhaustion | All 3 generations tried at most once per incident; stops |
| save-on failure | Stops manager and managed process; no new generation published, status 5 |

Rotation and failed flush are checked in one integration test; the table lists 11 behaviors covered by 10 test methods.

## Pending real-world tests

- Actual Minecraft Java Edition version(s), real JVM exits, actual Tiiffi/mcrcon command responses and shutdown.
- Restore and play a disposable world from all three generations, including player data.
- Disk exhaustion, permission loss, sudden power failure, forced termination, long backup, massive worlds and concurrent player activity.
- Verify firewall restrictions for local-only RCON.
- Test on the user's target Linux distribution, with independent offline backups and auto-restore disabled initially.

Limitations: simulated success does not prove game-world consistency or protection against all corruption. The program does not detect a hanging but still-running JVM, prove player/level data health, or guarantee atomic recovery across sudden power loss. Live backups are not filesystem snapshots. If an operation fails, inspect the logs and preserved directories before restarting. Do not enable automatic restore on valuable production data until independent recovery testing succeeds.
