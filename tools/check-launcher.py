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

# Extract pure formatting and identity helpers without invoking the watcher.
import ast, plistlib, re, tempfile
tree=ast.parse(body)
nodes=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in {"project_header","checkout_identity"}]
ns={"plistlib":plistlib,"re":re}
exec(compile(ast.Module(body=nodes,type_ignores=[]),str(p),"exec"),ns)
assert ns["project_header"]("0.2.10","abcdef0",80)=="Open Clipboard Pro | v0.2.10 | abcdef0"
assert ns["project_header"]("0.2.10","abcdef0",28)=="OCP | v0.2.10 | abcdef0"
with tempfile.TemporaryDirectory() as tmp:
    src=pathlib.Path(tmp);(src/"clipboard-lab").mkdir()
    with (src/"clipboard-lab/Info.plist").open("wb") as f:plistlib.dump({"CFBundleShortVersionString":"9.8.7"},f)
    assert ns["checkout_identity"](src,"0123456789abcdef")==("9.8.7","0123456")
    assert ns["checkout_identity"](src/"missing","abcdef0123456789")==("?","abcdef0")
print("PASS project header and checkout identity")
