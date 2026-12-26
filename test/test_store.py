"""The state store runs as separate processes here, because locks and atomic writes are promises about other processes."""

import fcntl
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

from harness import jsonvalue
from harness.binaries import require_binary
from harness.cases import REPO


class StoreBetweenProcesses(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="harnexus-store-"))
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        self.counter = 0

    def make_case_directory(self):
        self.counter += 1
        directory = self.root / f"case-{self.counter}"
        directory.mkdir()

        return directory


class LockBetweenProcesses(StoreBetweenProcesses):
    def test_of_several_runs_started_together_only_one_takes_the_lock(self):
        lock = self.root / "review.lock"
        at = shared_start_time()

        replies = run_together(16, lambda _: ("acquire", str(lock), "600", at))

        self.assertEqual(1, sum(reply["ok"] for reply in replies))
        for reply in replies:
            if not reply["ok"]:
                self.assertEqual("busy", reply["message"])

    def test_racing_after_a_killed_holder_reuses_the_same_file_without_overlap(self):
        lock = self.root / "review.lock"
        holder = start("hold", str(lock))
        try:
            self.assertTrue(jsonvalue.loads(holder.stdout.readline().decode())["ok"])
            inode = lock.stat().st_ino
            self.assertFalse(run("acquire", str(lock), "0", "0")["ok"])
        finally:
            stop(holder)

        at = shared_start_time()
        replies = run_together(12, lambda _: ("acquire", str(lock), "150", at))
        spans = sorted((int(r["from"]), int(r["to"])) for r in replies if r["ok"])

        self.assertTrue(spans)
        for earlier, later in zip(spans, spans[1:]):
            self.assertGreaterEqual(later[0], earlier[1])
        self.assertTrue(run("acquire", str(lock), "0", "0")["ok"])
        self.assertEqual(inode, lock.stat().st_ino)

    def test_work_under_the_lock_loses_no_update_across_processes(self):
        locks = self.root / "locks"
        counter = self.root / "counter"
        at = shared_start_time()

        replies = run_together(6, lambda _: ("with-lock", str(locks), "chats", str(counter), "15", at, "20000"))

        for answer in replies:
            self.assertTrue(answer["ok"])
        self.assertEqual("90", counter.read_text(encoding="utf-8"))
        self.assertEqual(["chats.lock"], [entry.name for entry in locks.iterdir()])

    def test_a_flock_held_by_another_program_respects_the_wait_budget(self):
        lock = self.root / "chats.lock"
        counter = self.root / "counter"
        with lock.open("w") as holder:
            fcntl.flock(holder, fcntl.LOCK_EX)
            before = time.monotonic()
            waited = run("with-lock", str(self.root), "chats", str(counter), "1", "0", "300")
            elapsed = time.monotonic() - before

        self.assertFalse(waited["ok"])
        self.assertIn("chats.lock stayed locked", waited["message"])
        self.assertGreaterEqual(elapsed, 0.25)
        self.assertLess(elapsed, 5)
        self.assertFalse(counter.exists())

    def test_lock_rejects_symlinks_and_nonregular_files(self):
        target = self.root / "target"
        target.touch()
        link = self.root / "link"
        link.symlink_to(target)
        fifo = self.root / "fifo"
        os.mkfifo(fifo)

        for path in (link, fifo, self.root):
            with self.subTest(path=path):
                answer = run("acquire", str(path), "0", "0")

                self.assertFalse(answer["ok"])
                self.assertIn("cannot lock", answer["message"])


class FilesWrittenByProcesses(StoreBetweenProcesses):
    def test_of_several_writers_only_one_creates_the_file_with_its_whole_content(self):
        directory = self.make_case_directory()
        target = directory / "created.json"
        at = shared_start_time()
        contents = [str(index) * 200000 for index in range(16)]

        replies = run_together(16, lambda index: ("exclusive", str(target), str(index), "200000", at))

        winners = [index for index, answer in enumerate(replies) if answer["created"] is True]

        self.assertEqual(1, len(winners))
        self.assertEqual(contents[winners[0]], target.read_text(encoding="utf-8"))
        self.assertEqual(["created.json"], [path.name for path in directory.iterdir()])

    def test_a_reader_sees_a_whole_file_even_when_writers_are_killed_in_the_middle(self):
        directory = self.make_case_directory()
        target = directory / "state.json"
        size = 262144
        writers = [start("atomic-loop", str(target), letter, str(size), "1500") for letter in "abcd"]
        target.write_text("a" * size, encoding="utf-8")
        torn = []
        until = time.monotonic() + 1.2
        reads = 0
        killed = False

        while time.monotonic() < until:
            seen = target.read_text(encoding="utf-8")
            reads += 1

            if len(seen) != size or len(set(seen)) != 1:
                torn.append(seen[:20])

            if not killed and reads > 20:
                writers[1].kill()
                writers[3].kill()
                killed = True

        survivors = [read_reply(writers[0]), read_reply(writers[2])]

        for writer in (writers[1], writers[3]):
            writer.wait()
            writer.stdout.close()
            writer.stderr.close()

        for answer in survivors:
            self.assertGreater(int(answer["writes"]), 0)

        self.assertEqual([], torn)
        self.assertGreater(reads, 20)

        last = target.read_text(encoding="utf-8")

        self.assertEqual(size, len(last))
        self.assertEqual(1, len(set(last)))
        self.assertEqual(["state.json"], [path.name for path in directory.iterdir() if not path.name.endswith(".tmp")])


class ReadingAndWritingFiles(StoreBetweenProcesses):
    def test_text_is_read_as_node_reads_it_including_a_byte_order_mark_and_invalid_bytes(self):
        directory = self.make_case_directory()

        for sample in EXPECTATIONS["reads"]:
            path = directory / sample["name"]

            if sample["name"] == "large":
                text = "0123456789" * 30000
                path.write_bytes(text.encode("utf-8"))
            else:
                path.write_bytes(bytes(sample["bytes"]))
                text = sample["text"]

            with self.subTest(sample["name"]):
                self.assertEqual(text, run("read", str(path))["text"])

    def test_a_missing_file_reads_as_null(self):
        directory = self.make_case_directory()
        (directory / "present").write_text("kept", encoding="utf-8")

        self.assertEqual("kept", run("read", str(directory / "present"))["text"])
        self.assertIsNone(run("read", str(directory / "missing"))["text"])

    def test_a_fifo_is_refused_without_waiting(self):
        fifo = self.make_case_directory() / "fifo"
        os.mkfifo(fifo)

        refused = run("read-regular", str(fifo))

        self.assertEqual(f"cannot read {fifo}", refused["message"])

    def test_a_record_file_and_its_new_directories_are_owner_only(self):
        path = self.make_case_directory() / "made" / "deeper" / "state.json"

        run("save-json", str(path), '{"a":1}', "replace")

        self.assertEqual(0o600, path.stat().st_mode & 0o777)
        self.assertEqual((0o700, 0o700), (path.parent.stat().st_mode & 0o777, path.parent.parent.stat().st_mode & 0o777))

    def test_an_exclusive_record_is_refused_when_one_exists(self):
        path = self.make_case_directory() / "pending.json"

        first = run("save-json", str(path), '{"a":1}', "exclusive")
        second = run("save-json", str(path), '{"a":2}', "exclusive")

        self.assertIs(True, first["ok"])
        self.assertEqual(f"another harnexus-crew run is sending; inspect {path}", second["message"])
        self.assertEqual({"a": 1}, jsonvalue.loads(path.read_text(encoding="utf-8")))


def shared_start_time():
    """Processes started one by one begin together at a time a little ahead."""
    return str(int(time.time() * 1000) + 1500)


def run_together(count, arguments):
    """Starts `count` probes at once and returns their replies; `arguments(index)` gives each one's arguments."""
    processes = [start(*arguments(index)) for index in range(count)]

    return [read_reply(process) for process in processes]


def run(*args):
    return read_reply(start(*args))


def stop(holder):
    holder.kill()
    holder.wait()
    holder.stdout.close()
    holder.stderr.close()


def read_reply(process):
    out, err = process.communicate()

    if process.returncode != 0:
        raise RuntimeError(f"probe exited {process.returncode}: {err.decode('utf-8', errors='replace')}")

    return jsonvalue.loads(out.decode("utf-8").strip().split("\n")[-1])


def start(*args):
    return subprocess.Popen([require_binary("HARNEXUS_STORE_PROBE"), *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE)


EXPECTATIONS = jsonvalue.loads((REPO / "test" / "native" / "store-expectations.json").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
