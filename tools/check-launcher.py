#!/usr/bin/env python3
"""Static syntax checks for the remote launcher; no network/Chrome/runner execution."""
import pathlib, subprocess
root=pathlib.Path(__file__).resolve().parents[1]
p=root/"launchers/OCP_Self_Optimize.command"
subprocess.run(["bash","-n",str(p)],check=True)
raw=p.read_bytes()
header=b"exec python3 - "+b'"$@"'+b" <<'PY'\n"
assert header in raw
body=raw.split(header,1)[1].rsplit(b"\nPY",1)[0]
compile(body,str(p),"exec")
print("PASS launcher shell and Python syntax")
