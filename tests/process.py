"""Unix boundary tests for the built application, not the compiler's stdout."""

import errno
import json
import os
import pty
import select
import shutil
import socket
import subprocess
import sys
import tempfile
import termios
import time
import unittest
from pathlib import Path


class Commands(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.root = Path(directory.name)
        cls.app = cls.root / "renamed tool"
        subprocess.run(
            ["spore", "build", "examples/commands", "--allow-terminal", "-o", cls.app],
            check=True,
        )

    def invoke(self, *args, code=0, **kwargs):
        proc = subprocess.run(
            [self.app, *args], cwd=self.root, env={}, capture_output=True, timeout=10,
            **kwargs,
        )
        self.assertEqual(proc.returncode, code, proc)
        if code == 0:
            self.assertEqual(proc.stderr, b"")
        else:
            self.assertEqual(proc.stdout, b"")
        return proc.stdout.decode()

    def test_route_and_decode_once_in_declaration_order(self):
        for args in [("a b", "--output", "中文"), ("--output", "中文", "a b")]:
            self.assertEqual(self.invoke("build", *args), "a b\n中文\n")
        self.assertEqual(self.invoke("build", "--output", "dist", "--", "--help"), "--help\ndist\n")
        self.assertEqual(self.invoke("inspect"), "<missing>\n<missing>\n")
        self.assertEqual(self.invoke("inspect", "src", "--label", ""), "\nsrc\n")
        self.assertEqual(self.invoke("inspect", "--", "-x"), "<missing>\n-x\n")

    def test_help_preserves_the_invoked_name(self):
        root = self.invoke()
        self.assertEqual(self.invoke("--help"), root)
        self.assertEqual(self.invoke("--"), root)
        self.assertIn(f"usage: {self.app} inspect [--label <value>]: Str [source]: os.Path\n", self.invoke("inspect", "--help"))
        self.assertLess(root.index("build"), root.index("inspect"))

    def test_help_reports_output_failure(self):
        reader, writer = os.pipe()
        os.close(reader)
        with os.fdopen(writer, "wb") as output:
            proc = subprocess.run([self.app, "--help"], stdout=output, stderr=subprocess.PIPE, timeout=10)
        self.assertEqual((proc.returncode, proc.stderr), (1, b""))

    def test_output_stops_at_the_first_failed_write(self):
        # Unlike a closed pipe, the socket rejects an oversized datagram but
        # still accepts a stray newline or the rest of the help text.
        oversized = "x" * 16384
        for argv, expected in [
            ([oversized, "--help"], b"usage: "),
            (["tool", "inspect", "--label", oversized], b""),
        ]:
            reader, writer = socket.socketpair(type=socket.SOCK_DGRAM)
            with self.subTest(command=argv[1]), reader, writer:
                writer.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 4096)
                writer.setblocking(False)
                proc = subprocess.run(
                    argv, executable=self.app, cwd=self.root, env={},
                    stdout=writer, stderr=subprocess.PIPE, timeout=10,
                )
                out = b""
                while select.select([reader], [], [], 0)[0]:
                    out += reader.recv(len(oversized))
                self.assertEqual((proc.returncode, out, proc.stderr), (1, expected, b""))

    def test_reject_before_dispatch(self):
        for args in [
            ("build", "a", "--output", b"\xff"), ("build", "a", "--output", ""),
            ("build", "a", "--output=b"), ("build", "a", "--output", "b", "--output", "c"),
            ("build", "a", "--output", "--help"), ("inspect", "--label", "-x"),
            ("build", "a", "--output"), ("inspect", "--label"),
            ("inspect", "a", "--help"), ("inspect", "a", "b"), ("unknown",),
        ]:
            with self.subTest(args=args):
                self.invoke(*args, code=2)

    def test_prompt_never_falls_back_to_redirected_stdin(self):
        self.invoke("prompt", code=1, start_new_session=True, input=b"yes\n")

    def test_prompt_requires_a_submitted_line(self):
        for data, code, reply in [(b"\n", 0, b"yes"), (b" no \n", 0, b" no "), (b"\x04", 2, b""), (b"\xff\n", 1, b"")]:
            with self.subTest(data=data):
                pid, master = pty.fork()
                if not pid:
                    os.execv(self.app, [str(self.app), "prompt"])
                try:
                    flags = termios.tcgetattr(master)
                    flags[3] &= ~termios.ECHO
                    termios.tcsetattr(master, termios.TCSANOW, flags)
                    self.assertTrue(select.select([master], [], [], 10)[0])
                    self.assertEqual(os.read(master, 1024), b"continue? ")
                    os.write(master, data)
                    out = b""
                    while select.select([master], [], [], 10)[0]:
                        try:
                            chunk = os.read(master, 1024)
                        except OSError as exc:
                            if exc.errno != errno.EIO:
                                raise
                            break
                        if not chunk:
                            break
                        out += chunk
                    else:
                        self.fail("prompt did not finish")
                finally:
                    os.close(master)
                    _, status = os.waitpid(pid, 0)
                self.assertEqual((os.waitstatus_to_exitcode(status), out), (code, reply))

    def test_private_host_and_runtime_effects_are_not_available_to_proofs(self):
        project = self.root / "invalid"
        shutil.copytree("examples/hello-app", project)
        manifest = project / "spore.toml"
        manifest.write_text(manifest.read_text().replace('"../.."', f'"{Path.cwd()}"'))
        entry = project / "src/main.sp"
        source = entry.read_text()
        subprocess.run(["spore", "check", project], check=True)
        for invalid in [
            "import native;\n" + source,
            source + '\nfn bad() -> cli.WriteResult { cli.error("bad") }',
        ]:
            entry.write_text(invalid)
            result = subprocess.run(["spore", "check", project], capture_output=True)
            self.assertNotEqual(result.returncode, 0)

    def test_all_write_helpers_return_write_result_with_default_match(self):
        project = self.root / "write_result"
        shutil.copytree("examples/hello-app", project)
        manifest = project / "spore.toml"
        manifest.write_text(manifest.read_text().replace('"../.."', f'"{Path.cwd()}"'))
        entry = project / "src/main.sp"
        entry.write_text(
            "import cli;\n"
            "import os;\n\n"
            "fn write_all(bs: List[os.Byte]) ~> cli.WriteResult {\n"
            '    if cli.print("a") {\n'
            '        if cli.error("b") {\n'
            "            if cli.number(false, 42) {\n"
            "                cli.write(false, bs)\n"
            "            } else { cli.WriteResult.Failed {} }\n"
            "        } else { cli.WriteResult.Failed {} }\n"
            "    } else { cli.WriteResult.Failed {} }\n"
            "}\n\n"
            "fn main(args: List[Str]) ~> cli.Exit {\n"
            "    if write_all([]) { cli.Exit.Success {} } else { cli.Exit.Failure {} }\n"
            "}\n"
        )
        subprocess.run(["spore", "check", project], check=True)


class AuditTests(unittest.TestCase):
    def test_examples_audit_clean_without_implicit_externals_or_axioms(self):
        for app in (
            "examples/hello-app",
            "examples/commands",
            "examples/file-reader",
            "examples/task-runner",
        ):
            with self.subTest(app=app):
                proc = subprocess.run(
                    ["spore", "audit", "--json", app],
                    capture_output=True,
                    check=True,
                    text=True,
                    timeout=30,
                )
                report = json.loads(proc.stdout)
                self.assertEqual(report["target"], "spore-basic-cli-v1")
                self.assertEqual(report["platform"], "basic-cli@0.0.1-alpha.4")
                self.assertEqual(report["axioms"], [])
                self.assertEqual(report["unresolved"], 0)
                externs = report["externs"]
                self.assertEqual(len(externs), 21)
                self.assertTrue(all(not item["implicit"] for item in externs))


class FileReaderTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.root = Path(directory.name)
        cls.allowed = cls.root / "file-reader"
        cls.denied = cls.root / "file-reader-denied"
        subprocess.run(
            ["spore", "build", "examples/file-reader", "--allow-argv-read", "-o", cls.allowed],
            check=True,
        )
        subprocess.run(
            ["spore", "build", "examples/file-reader", "-o", cls.denied],
            check=True,
        )

    def test_reads_file_and_stdin_when_granted_and_rejects_without_grant(self):
        sample = self.root / "sample.txt"
        sample.write_bytes(b"alpha\nbeta\ngamma")

        ok_file = subprocess.run(
            [self.allowed, str(sample)],
            cwd=self.root,
            env={},
            capture_output=True,
            timeout=10,
        )
        self.assertEqual((ok_file.returncode, ok_file.stdout, ok_file.stderr), (0, b"bytes=16 lines=2\n", b""))

        ok_stdin = subprocess.run(
            [self.allowed, "-"],
            cwd=self.root,
            env={},
            input=b"hi\n",
            capture_output=True,
            timeout=10,
        )
        self.assertEqual((ok_stdin.returncode, ok_stdin.stdout, ok_stdin.stderr), (0, b"bytes=3 lines=1\n", b""))

        missing = subprocess.run(
            [self.allowed, str(self.root / "missing.txt")],
            cwd=self.root,
            env={},
            capture_output=True,
            timeout=10,
        )
        self.assertEqual(missing.returncode, 2)

        denied = subprocess.run(
            [self.denied, str(sample)],
            cwd=self.root,
            env={},
            capture_output=True,
            timeout=10,
        )
        self.assertEqual(denied.returncode, 2)


class TaskRunnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.root = Path(directory.name)
        cls.allowed = cls.root / "task-runner"
        cls.denied = cls.root / "task-runner-denied"
        cls.python = os.path.abspath(sys.executable)
        subprocess.run(
            ["spore", "build", "examples/task-runner", "--allow-argv-exec", "1,:::", "-o", cls.allowed],
            check=True,
        )
        subprocess.run(
            ["spore", "build", "examples/task-runner", "-o", cls.denied],
            check=True,
        )

    def test_runs_allowed_command_cancels_on_timeout_and_rejects_denied(self):
        ok = subprocess.run(
            [self.allowed, "5000", self.python, "-c", "print('hello-task')"],
            cwd=self.root,
            env={},
            capture_output=True,
            timeout=10,
        )
        self.assertEqual((ok.returncode, ok.stdout, ok.stderr), (0, b"hello-task\n", b""))

        started = time.monotonic()
        timed_out = subprocess.run(
            [self.allowed, "150", self.python, "-c", "import time; time.sleep(5)"],
            cwd=self.root,
            env={},
            capture_output=True,
            timeout=10,
        )
        elapsed = time.monotonic() - started
        self.assertEqual(timed_out.returncode, 124)
        self.assertIn(b"timed out", timed_out.stderr)
        self.assertLess(elapsed, 3.5)

        denied = subprocess.run(
            [self.denied, "5000", self.python, "-c", "print('nope')"],
            cwd=self.root,
            env={},
            capture_output=True,
            timeout=10,
        )
        self.assertEqual(denied.returncode, 2)
        self.assertIn(b"denied", denied.stderr)


if __name__ == "__main__":
    unittest.main()
