"""Tests of the kernel harness, through its protocol. Run with python3, no packages needed."""

import json
import os
import subprocess
import sys
import unittest

HARNESS = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                       "..", "VerbinalPi", "Resources", "kernel_harness.py")
SENTINEL = "\x04__CANFAR_EXEC_BOUNDARY__\x04"


def run_cells(*cells):
    """One batch of messages per cell."""
    requests = [{"type": "execute", "code": c, "exec_count": i + 1} for i, c in enumerate(cells)]
    stdin = "".join(json.dumps(r) + "\n" for r in requests + [{"type": "quit"}])
    out = subprocess.run([sys.executable, "-u", HARNESS], input=stdin,
                         capture_output=True, text=True, timeout=60).stdout
    batches, current = [], []
    for line in out.split("\n"):
        if line == SENTINEL:
            batches.append(current)
            current = []
        elif line:
            current.append(json.loads(line))
    return batches[1:]


def stdout(batch):
    return "".join(m["text"] for m in batch if m.get("name") == "stdout")


def succeeded(batch):
    return [m["success"] for m in batch if m["type"] == "execute_reply"] == [True]


def result(batch):
    return [m["data"]["text/plain"] for m in batch if m["type"] == "execute_result"]


class HarnessTests(unittest.TestCase):
    def test_code_after_a_magic_line_runs(self):
        [batch] = run_cells("%matplotlib inline\nprint('after')")
        self.assertIn("after", stdout(batch))
        self.assertTrue(succeeded(batch))

    def test_a_bang_line_inside_a_string_is_not_run(self):
        [batch] = run_cells('text = """\n!echo ran\n"""\nprint(len(text))')
        self.assertEqual(stdout(batch), "11\n")

    def test_a_bang_line_inside_brackets_or_a_comment_is_left_alone(self):
        [batch] = run_cells("# don't\nx = (1\n!= 2)\nprint(x)")
        self.assertEqual(stdout(batch), "True\n")

    def test_a_silent_command_is_not_compiled_as_python(self):
        [batch] = run_cells("!true\nprint('ok')")
        self.assertEqual(stdout(batch), "ok\n")
        self.assertTrue(succeeded(batch))

    def test_an_indented_command_runs_in_its_block(self):
        [batch] = run_cells("for i in range(2):\n    !echo hi")
        self.assertEqual(stdout(batch), "hi\nhi\n")

    def test_a_failing_command_fails_the_cell(self):
        [batch] = run_cells("!false")
        self.assertFalse(succeeded(batch))

    def test_a_command_does_not_read_the_protocol(self):
        first, second = run_cells("!cat", "print('still here')")
        self.assertEqual(stdout(first), "")
        self.assertEqual(stdout(second), "still here\n")

    def test_the_last_expression_is_the_result(self):
        [batch] = run_cells("x = 1\nx + 2")
        self.assertEqual(result(batch), ["3"])

    def test_a_semicolon_hides_the_result(self):
        [batch] = run_cells("1 + 1;")
        self.assertEqual(result(batch), [])

    def test_exit_leaves_the_kernel_running(self):
        first, second = run_cells("import sys\nsys.exit(3)", "2 * 3")
        self.assertEqual([m["ename"] for m in first if m["type"] == "error"], ["SystemExit"])
        self.assertEqual(result(second), ["6"])


if __name__ == "__main__":
    unittest.main()
