"""Unix boundary tests for the built application, not the compiler's stdout."""

import errno
import os
import pty
import select
import shutil
import socket
import subprocess
import tempfile
import termios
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


if __name__ == "__main__":
    unittest.main()
