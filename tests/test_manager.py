#!/usr/bin/env python3
"""Integration simulation: fake Java/RCON only, no Minecraft, no real RCON."""
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]

FAKE_JAVA = r'''#!/usr/bin/env bash
echo start >> "$FAKE_CONTROL/launches"
if [[ -f "$FAKE_CONTROL/fail_all" ]] || grep -qx bad world/level.dat; then exit 0; fi
trap 'exit 0' TERM INT
while :; do
    if [[ -f "$FAKE_CONTROL/exit" ]]; then
        rm "$FAKE_CONTROL/exit"
        exit 0
    fi
    sleep .1
done
'''
FAKE_RCON = r'''#!/usr/bin/env bash
cmd="${@: -1}"
echo "$cmd" >> "$FAKE_CONTROL/rcon"
case "$cmd" in
    save-off) echo 'Automatic saving is now disabled' ;;
    'save-all flush')
        if [[ -f "$FAKE_CONTROL/fail_flush" ]]; then echo 'Unable to save the game'; else echo 'Saved the game'; fi ;;
    save-on)
        if [[ -f "$FAKE_CONTROL/fail_resume" ]]; then exit 1; fi
        echo 'Automatic saving is now enabled' ;;
    list) echo 'There are 0 of a max of 20 players online:' ;;
    stop) touch "$FAKE_CONTROL/exit"; echo Stopping ;;
    *) exit 1 ;;
esac
'''

class ManagerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="msrm-test-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)
        self.server = self.base / "server"
        self.backup = self.base / "backup"
        self.control = self.base / "control"
        (self.server / "world").mkdir(parents=True)
        self.control.mkdir()
        (self.server / "world/level.dat").write_text("good\n")
        (self.server / "server.jar").write_text("fake jar")
        (self.server / ".hidden").write_text("hidden data")
        self.port = "45575"
        secret = "fake_test_only_12345"
        (self.server / "server.properties").write_text(f"enable-rcon=true\nrcon.port={self.port}\nrcon.password={secret}\n")
        password = self.base / "password"
        password.write_text(secret)
        password.chmod(0o600)
        for name, content in (("java", FAKE_JAVA), ("rcon", FAKE_RCON)):
            path = self.base / name
            path.write_text(content)
            path.chmod(0o700)
        self.config = self.base / "config.conf"
        self.values = dict(
            SERVER_DIR=self.server, BACKUP_DIR=self.backup, SERVER_JAR="server.jar",
            WORLD_DIR="world", JAVA_BIN=self.base / "java", JAVA_MIN_RAM_MIB=128,
            JAVA_MAX_RAM_MIB=256, MCRCON_BIN=self.base / "rcon", RCON_PORT=self.port,
            RCON_PASSWORD_FILE=password, RCON_TIMEOUT=3, BACKUP_INTERVAL=2,
            ARCHIVE_INTERVAL=20, MIN_UPTIME_FOR_BACKUP=1, BACKUP_RETRY_DELAY=1,
            MAX_EXITS=2, EXIT_WINDOW=20, RESTART_DELAY=1, STOP_TIMEOUT=2, AUTO_RESTORE="no",
        )
        self.write_config()
        self.env = dict(os.environ, FAKE_CONTROL=str(self.control))
        self.proc = None
        self.addCleanup(self.stop)
        self.logfile = self.base / "log"

    def write_config(self, **overrides):
        self.values.update(overrides)
        self.config.write_text("".join(f'{key}="{value}"\n' for key, value in self.values.items()))
        self.config.chmod(0o600)

    def run_manager(self, option):
        return subprocess.run([ROOT / "start.sh", option, self.config],
                              env=self.env, capture_output=True, text=True, timeout=5)

    def start(self):
        self.assertIsNone(self.proc)
        with self.logfile.open("a") as log:
            self.proc = subprocess.Popen([ROOT / "start.sh", "--run", self.config],
                env=self.env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)

    def contents(self):
        return self.logfile.read_text() if self.logfile.exists() else ""

    def wait_for(self, condition, seconds=18):
        until = time.monotonic() + seconds
        while time.monotonic() < until:
            if condition():
                return
            if self.proc and self.proc.poll() is not None:
                self.fail(f"Manager exited unexpectedly ({self.proc.returncode}):\n{self.contents()}")
            time.sleep(.08)
        self.fail("Timed out:\n" + self.contents())

    def stop(self):
        if self.proc:
            if self.proc.poll() is None:
                self.proc.send_signal(signal.SIGTERM)
                try:
                    self.proc.wait(timeout=14)
                except subprocess.TimeoutExpired:
                    os.killpg(self.proc.pid, signal.SIGKILL)
                    self.proc.wait(timeout=5)
                    self.fail("Manager failed to shut down:\n" + self.contents())
            self.proc = None

    def index(self):
        path = self.backup / "generations"
        return path.read_text().split() if path.exists() else ["-", "-", "-", "0"]

    def exit_requests(self, count):
        for _ in range(count):
            starts = (self.control / "launches").read_text().count("start")
            (self.control / "exit").touch()
            self.wait_for(lambda: (self.control / "launches").read_text().count("start") > starts)

    def build_generations(self):
        self.start()
        self.wait_for(lambda: self.index()[2] != "-")
        self.stop()
        ids = self.index()[:3]
        self.assertEqual(len(set(ids)), 3)
        return ids

    def test_check_is_readonly_and_rejects_bad_ram(self):
        result = self.run_manager("--check")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.backup.exists())
        self.assertFalse((self.control / "rcon").exists())
        self.write_config(JAVA_MIN_RAM_MIB=300)
        self.assertNotEqual(self.run_manager("--check").returncode, 0)

    def test_rotation_and_failed_flush_preserve_snapshots(self):
        first = self.build_generations()
        self.start()
        self.wait_for(lambda: self.index()[0] != first[0])
        self.stop()
        second = self.index()[:3]
        self.assertEqual(second[1], first[0])
        self.assertEqual(second[2], first[2])
        self.assertEqual({p.name for p in self.backup.glob("snap-*")}, set(second))
        (self.control / "fail_flush").touch()
        self.start()
        self.wait_for(lambda: "Backup did not complete" in self.contents())
        self.stop()
        self.assertEqual(self.index()[:3], second)
        events = (self.control / "rcon").read_text()
        self.assertIn("save-off\nsave-all flush\nsave-on", events)

    def test_archive_eventually_rotates(self):
        self.write_config(ARCHIVE_INTERVAL=3)
        self.start()
        self.wait_for(lambda: self.index()[2] != "-")
        first_archive = self.index()[2]
        self.wait_for(lambda: self.index()[2] != first_archive, seconds=12)
        self.stop()
        self.assertEqual(len(set(self.index()[:3])), 3)
        self.assertNotIn(first_archive, self.index()[:3])

    def test_nested_backup_and_symlink_rejected(self):
        self.write_config(BACKUP_DIR=self.server / "backup")
        self.assertNotEqual(self.run_manager("--check").returncode, 0)
        self.write_config(BACKUP_DIR=self.backup)
        (self.server / "link").symlink_to(self.control, target_is_directory=True)
        self.assertNotEqual(self.run_manager("--check").returncode, 0)

    def test_zero_exit_counts_and_no_restore_default(self):
        self.write_config(MIN_UPTIME_FOR_BACKUP=100)
        self.start()
        self.wait_for(lambda: (self.control / "launches").exists())
        self.exit_requests(1)
        (self.control / "exit").touch()
        self.assertEqual(self.proc.wait(timeout=8), 3, self.contents())
        self.assertIn("Java exit status=0; recent exits=2/2", self.contents())
        self.assertEqual((self.server / "world/level.dat").read_text(), "good\n")
        self.assertFalse(list(self.base.glob(".msrm-quarantine.*")))

    def test_restore_skips_corrupted_latest_and_keeps_failed_tree(self):
        latest, previous, _ = self.build_generations()
        (self.backup / latest / "server.tar").write_text("corrupted")
        (self.server / "world/level.dat").write_text("bad\n")
        (self.server / ".hidden").write_text("newer progress")
        self.write_config(AUTO_RESTORE="yes", MIN_UPTIME_FOR_BACKUP=100)
        self.start()
        self.wait_for(lambda: f"Restored {previous}" in self.contents())
        self.wait_for(lambda: (self.server / "world/level.dat").read_text() == "good\n")
        self.stop()
        self.assertIn(f"Skipping absent/damaged snapshot: {latest}", self.contents())
        self.assertEqual((self.server / ".hidden").read_text(), "hidden data")
        quarantine = list(self.base.glob(".msrm-quarantine.*"))
        self.assertEqual(len(quarantine), 1)
        self.assertEqual((quarantine[0] / "server/.hidden").read_text(), "newer progress")

    def test_no_backup_means_no_rollback(self):
        self.write_config(AUTO_RESTORE="yes", MIN_UPTIME_FOR_BACKUP=100)
        (self.control / "fail_all").touch()
        self.start()
        self.assertEqual(self.proc.wait(timeout=8), 4, self.contents())
        self.assertEqual((self.server / "world/level.dat").read_text(), "good\n")
        self.assertFalse(list(self.base.glob(".msrm-quarantine.*")))

    def test_recovery_exhaustion_bounded(self):
        ids = self.build_generations()
        (self.control / "fail_all").touch()
        self.write_config(AUTO_RESTORE="yes", MIN_UPTIME_FOR_BACKUP=100)
        self.start()
        self.assertEqual(self.proc.wait(timeout=25), 4, self.contents())
        for snapshot in ids:
            self.assertIn(f"Restored {snapshot}", self.contents())
        self.assertEqual(len(list(self.base.glob(".msrm-quarantine.*"))), 3)
        self.assertEqual(self.index()[:3], ids)

    def test_save_on_failure_stops_manager(self):
        (self.control / "fail_resume").touch()
        self.start()
        self.assertEqual(self.proc.wait(timeout=10), 5, self.contents())
        self.assertIn("save-on not confirmed", self.contents())
        self.assertEqual(self.index()[:3], ["-", "-", "-"])

    def test_lock_and_maintenance(self):
        self.write_config(MIN_UPTIME_FOR_BACKUP=100)
        self.start()
        self.wait_for(lambda: (self.control / "launches").exists())
        result = self.run_manager("--run")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("holds the server lock", result.stderr)
        self.stop()
        self.assertIn("Maintenance shutdown requested", self.contents())
        self.assertNotIn("recent exits", self.contents())

if __name__ == "__main__":
    unittest.main(verbosity=2)
