"""
Kernel Harness — Python execution subprocess for Verbinal.

Protocol: reads JSON requests from stdin, writes JSON responses to stdout.
Each response is terminated by a sentinel line so the host can split messages.

Requests:  {"type": "execute", "code": "...", "exec_count": N}
           {"type": "quit"}

Responses: {"type": "stream", "name": "stdout"|"stderr", "text": "..."}
           {"type": "execute_result", "data": {"text/plain": "..."}, "exec_count": N}
           {"type": "display_data", "data": {"image/png": "base64...", "text/plain": "..."}}
           {"type": "error", "ename": "...", "evalue": "...", "traceback": [...]}
           {"type": "status", "state": "idle"|"busy"}
           {"type": "execute_reply", "exec_count": N, "success": true|false}

Sentinel: \\x04__CANFAR_EXEC_BOUNDARY__\\x04
"""

import sys
import io
import os
import ast
import json
import shlex
import signal
import traceback
import base64
import subprocess

SENTINEL = "\x04__CANFAR_EXEC_BOUNDARY__\x04"

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")
if hasattr(sys.stdin, "reconfigure"):
    sys.stdin.reconfigure(encoding="utf-8")


def send(msg):
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def send_boundary():
    sys.stdout.write(SENTINEL + "\n")
    sys.stdout.flush()


def send_status(state):
    send({"type": "status", "state": state})


_user_ns = {"__name__": "__main__", "__builtins__": __builtins__}

try:
    import matplotlib
    matplotlib.use("Agg")
except ImportError:
    pass


def _capture_display_data(obj):
    try:
        import matplotlib.pyplot as plt
        from matplotlib.figure import Figure
        if isinstance(obj, Figure):
            buf = io.BytesIO()
            obj.savefig(buf, format="png", bbox_inches="tight")
            buf.seek(0)
            b64 = base64.b64encode(buf.read()).decode("ascii")
            plt.close(obj)
            return {"image/png": b64, "text/plain": repr(obj)}
    except ImportError:
        pass
    return None


def _run(cmd, shell, timeout):
    """Run a command in its own process group, so a timeout ends all of it."""
    proc = subprocess.Popen(cmd, shell=shell, stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE if not shell else subprocess.STDOUT,
                            text=True, errors="replace", start_new_session=True)
    try:
        out, err = proc.communicate(timeout=timeout)
    except BaseException:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except (AttributeError, OSError):
            proc.kill()
        proc.wait()
        raise
    if out:
        sys.stdout.write(out)
    if err:
        sys.stderr.write(err)
    return proc.returncode


def _handle_magic(line):
    """Run one `!` or `%` line; its output goes to the cell's streams. True when it worked."""
    words = line.split(None, 1)
    name = words[0]
    args = words[1] if len(words) > 1 else ""
    try:
        if name in ("%pip", "!pip"):
            parts = shlex.split(args)
            if parts and parts[0] in ("install", "uninstall"):
                parts.append("--break-system-packages")
            return _run([sys.executable, "-m", "pip"] + parts, False, 300) == 0
        if line.startswith("!"):
            return _run(line[1:].strip(), True, 120) == 0
        if name == "%matplotlib":
            sys.stdout.write("Matplotlib backend: Agg (inline)\n")
            return True
        sys.stderr.write("%s is not supported here.\n" % name)
        return False
    except Exception as e:
        sys.stderr.write("%s: %s\n" % (type(e).__name__, e))
        return False


_MAGIC_NAME = "__verbinal_magic__"
_MAGIC_PERCENT = ("%pip", "%conda", "%matplotlib")


def _scan_line(line, quote, depth):
    """Follow strings and brackets across one line: (open triple quote, depth, continued)."""
    i, end = 0, len(line)
    while i < end:
        if quote:
            if line[i] == "\\":
                i += 2
            elif line.startswith(quote, i):
                i += len(quote)
                quote = None
            else:
                i += 1
            continue
        c = line[i]
        if c == "#":
            break
        if c in "\"'":
            quote = c * 3 if line.startswith(c * 3, i) else c
            i += len(quote)
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth = max(0, depth - 1)
        i += 1
    continued = line.endswith("\\")
    # A plain string ends with its line unless a backslash carries it on.
    if quote and len(quote) == 1 and not continued:
        quote = None
    return quote, depth, continued


def _transform_magics(code):
    """Turn the magic lines that are statements of their own into calls, in place."""
    out = []
    quote, depth, continued = None, 0, False
    for line in code.split("\n"):
        s = line.strip()
        starts_statement = quote is None and depth == 0 and not continued
        if starts_statement and (s.startswith("!") or (s.split(None, 1) or [""])[0] in _MAGIC_PERCENT):
            indent = line[:len(line) - len(line.lstrip())]
            out.append("%s%s(%r)" % (indent, _MAGIC_NAME, s))
            continue
        out.append(line)
        quote, depth, continued = _scan_line(line, quote, depth)
    return "\n".join(out)


def execute_code(code, exec_count):
    send_status("busy")
    outputs = []
    success = True
    code = code.replace("\r\n", "\n").replace("\r", "\n")
    failed_magics = []

    def magic(line):
        if not _handle_magic(line):
            failed_magics.append(line)

    _user_ns[_MAGIC_NAME] = magic

    old_stdout, old_stderr = sys.stdout, sys.stderr
    captured_out = io.StringIO()
    captured_err = io.StringIO()
    result = None

    try:
        sys.stdout = captured_out
        sys.stderr = captured_err
        tree = ast.parse(_transform_magics(code), "<cell>", "exec")
        # As in Jupyter, a last line that is an expression is the cell's result.
        last = None
        if tree.body and isinstance(tree.body[-1], ast.Expr) and not code.rstrip().endswith(";"):
            last = tree.body.pop()
        exec(compile(tree, "<cell>", "exec"), _user_ns)
        if last is not None:
            result = eval(compile(ast.Expression(last.value), "<cell>", "eval"), _user_ns)
            call = last.value
            if isinstance(call, ast.Call) and getattr(call.func, "id", None) == _MAGIC_NAME:
                result = None
    except BaseException as e:  # sys.exit() in a cell must not end the kernel
        success = False
        tb = e.__traceback__
        while tb is not None and "kernel_harness" in (tb.tb_frame.f_code.co_filename or ""):
            tb = tb.tb_next
        if tb is None:
            tb = e.__traceback__
        clean_lines = traceback.format_exception(type(e), e, tb)
        outputs.append({"type": "error", "ename": type(e).__name__, "evalue": str(e), "traceback": clean_lines})
    finally:
        sys.stdout = old_stdout
        sys.stderr = old_stderr

    if failed_magics:
        success = False

    stdout_text = captured_out.getvalue()
    if stdout_text:
        outputs.append({"type": "stream", "name": "stdout", "text": stdout_text})

    stderr_text = captured_err.getvalue()
    if stderr_text:
        outputs.append({"type": "stream", "name": "stderr", "text": stderr_text})

    try:
        import matplotlib.pyplot as plt
        figs = [plt.figure(i) for i in plt.get_fignums()]
        for fig in figs:
            display = _capture_display_data(fig)
            if display:
                outputs.append({"type": "display_data", "data": display})
        plt.close("all")
    except ImportError:
        pass

    if result is not None and success:
        display = _capture_display_data(result)
        if display:
            outputs.append({"type": "display_data", "data": display})
        else:
            outputs.append({"type": "execute_result", "data": {"text/plain": repr(result)}, "exec_count": exec_count})

    for out in outputs:
        send(out)

    send({"type": "execute_reply", "exec_count": exec_count, "success": success})
    send_status("idle")
    send_boundary()


def main():
    send_status("idle")
    send_boundary()

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            continue

        msg_type = msg.get("type", "")
        if msg_type == "quit":
            break
        elif msg_type == "execute":
            code = msg.get("code", "")
            exec_count = msg.get("exec_count", 0)
            if code.strip():
                execute_code(code, exec_count)
            else:
                send({"type": "execute_reply", "exec_count": exec_count, "success": True})
                send_boundary()


if __name__ == "__main__":
    main()
