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
nodes=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in {"project_header","checkout_identity","valid","title_is_ocp","matching_tab"}]
import urllib.parse
ns={"plistlib":plistlib,"re":re,"urllib":urllib}
exec(compile(ast.Module(body=nodes,type_ignores=[]),str(p),"exec"),ns)
assert ns["project_header"]("0.2.10","abcdef0",80)=="Open Clipboard Pro | v0.2.10 | abcdef0"
assert ns["project_header"]("0.2.10","abcdef0",28)=="OCP | v0.2.10 | abcdef0"
with tempfile.TemporaryDirectory() as tmp:
    src=pathlib.Path(tmp);(src/"clipboard-lab").mkdir()
    with (src/"clipboard-lab/Info.plist").open("wb") as f:plistlib.dump({"CFBundleShortVersionString":"9.8.7"},f)
    assert ns["checkout_identity"](src,"0123456789abcdef")==("9.8.7","0123456")
    assert ns["checkout_identity"](src/"missing","abcdef0123456789")==("?","abcdef0")
print("PASS project header and checkout identity")

ocp="https://chatgpt.com/g/g-p-abc-ocp/c/123"
omp="https://chatgpt.com/g/g-p-def-omp/c/456"
assert ns["matching_tab"]([(omp,"Phân tích benchmark UI"),(ocp,"Tối ưu Open Clipboard Pro - ChatGPT")])==ocp
assert ns["matching_tab"]([(omp,"Phân tích benchmark UI")])==""
assert ns["matching_tab"]([(ocp,"new title")],ocp)==ocp
assert ns["matching_tab"]([(ocp,"Tối ưu Open Clipboard Pro"),("https://chatgpt.com/c/999","Tối ưu Open Clipboard Pro")])==""
print("PASS exact OCP tab match and ambiguity handling")

# The runner checks these scripts before building. Check the same set in CI.
for relative in ("tools/self-optimize.sh","clipboard-lab/build.sh","install/macos.sh","launchers/Mo_Open_Clipboard_Pro.command"):
    subprocess.run(["bash","-n",str(root/relative)],check=True)
def policy(text):
    return text.split("ocp_preserve_signing() {",1)[1].split("\n}\n",1)[0]
policies=[policy((root/x).read_text()) for x in ("clipboard-lab/build.sh","install/macos.sh","clipboard-lab/main.swift","launchers/Mo_Open_Clipboard_Pro.command")]
assert all(x==policies[0] for x in policies), "Signing policy diverged"
assert b'chrome_open("https://chatgpt.com/")' not in body
print("PASS all preparation shell scripts, shared signing policy, no blank ChatGPT launch")

nodes=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in {"redact_report","tail_file","valid","chat_key","same_chat"}]
ns={"pathlib":pathlib,"re":re,"urllib":urllib}
exec(compile(ast.Module(body=nodes,type_ignores=[]),str(p),"exec"),ns)
example=str(pathlib.Path.home())+"/test https://chatgpt.com/c/private-chat\nAPI_KEY=secret\nBearer abcdef"
clean=ns["redact_report"](example)
assert "private-chat" not in clean and "secret" not in clean and "abcdef" not in clean
assert ns["tail_file"](None,10)==""
assert ns["same_chat"]("https://chatgpt.com/c/123","https://chatgpt.com/g/g-p-abc/c/123")
assert not ns["same_chat"]("https://chatgpt.com/c/123","https://chatgpt.com/c/456")
with tempfile.TemporaryDirectory() as tmp:
    file=pathlib.Path(tmp)/"log";file.write_bytes(b"0123456789")
    assert ns["tail_file"](file,4)=="6789"
print("PASS diagnostic redaction, bounded log reads and chat alias matching")

nodes=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in {"project_header","terminal_lines","benchmark_detail"}]
ns={"re":re}
exec(compile(ast.Module(body=nodes,type_ignores=[]),str(p),"exec"),ns)
assert len(ns["terminal_lines"]("0.2.10","abcdef0",3,"Đang xử lý",65,"Cuộn giao diện",80))==4
assert ns["terminal_lines"]("0.2.10","abcdef0",3,"Lỗi | Đã copy",None,"Biên dịch",80)[3]=="Biên dịch"
assert ns["benchmark_detail"]("STEP index_1000\nMETRIC index_1000 1 2\nSTEP ui_scroll\n")=="Cuộn giao diện (1/20)"
assert ns["benchmark_detail"]("arbitrary sensitive log text")==""
print("PASS four-line layout and actual benchmark stage detail")

# Synthetic-only Hybrid report fixture.
import importlib.util,json
spec=importlib.util.spec_from_file_location("hybrid_report",root/"tools/ocp-hybrid-report.py")
module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
with tempfile.TemporaryDirectory() as tmp:
    fixture=pathlib.Path(tmp);(fixture/"baseline").mkdir();(fixture/"round-1").mkdir()
    (fixture/"source-sha.txt").write_text("a"*40)
    data={"metrics":{"index_1000":[1,2],"PRIVATE_UNKNOWN":[3,4]},"peak_rss_mib":99}
    (fixture/"baseline/report.json").write_text(json.dumps(data))
    (fixture/"best-report.json").write_text(json.dumps(data))
    (fixture/"result.txt").write_text("Best: baseline\n")
    (fixture/"accepted.patch").write_text("")
    marker,msg=module.summary(fixture)
    assert marker.startswith("OCP-HYBRID-aaaaaaaaaaaa-") and "PRIVATE_UNKNOWN" not in msg
    assert '"patch_included":false' in msg and "experiment/self-optimize" in msg
    (fixture/"accepted.patch").write_text("diff --git a/clipboard-lab/main.swift b/clipboard-lab/main.swift\n+let token = \"sk-abcdefghijklmnop\"\n")
    assert "sk-abcdefghijklmnop" not in module.summary(fixture)[1]
print("PASS bounded Hybrid report and secret-filter fixture")

# Large accepted patch recovery, including exact digest validation.
with tempfile.TemporaryDirectory() as tmp:
    root2=pathlib.Path(tmp);fixture=root2/"20261207-170000-1";fixture.mkdir();(fixture/"baseline").mkdir()
    (fixture/"source-sha.txt").write_text("b"*40)
    data={"metrics":{"index_1000":[1,2]},"peak_rss_mib":99}
    (fixture/"baseline/report.json").write_text(json.dumps(data));(fixture/"best-report.json").write_text(json.dumps(data))
    (fixture/"result.txt").write_text("Best: round-3\n")
    patch="diff --git a/clipboard-lab/main.swift b/clipboard-lab/main.swift\n"+"+// synthetic review fixture\n"*1200
    (fixture/"accepted.patch").write_text(patch)
    import hashlib
    old={"source_sha":"b"*40,"patch_included":False,"patch_bytes":len(patch.encode()),"patch_sha256":hashlib.sha256(patch.encode()).hexdigest()}
    (fixture/"hybrid-report.txt").write_text("old-marker\nold report\n"+json.dumps(old))
    recovered=module.recover(root2,"b"*40)
    assert patch in recovered and '"patch_included":true' in recovered
    assert module.recover(root2,"c"*40)==""
    (fixture/"accepted.patch").write_text(patch+"+changed\n")
    assert module.recover(root2,"b"*40)==""
print("PASS large patch recovery and exact SHA256 guard")

# Structural checks for guarded submit; real Chrome delivery needs a local session.
assert b"AMBIGUOUS_SEND" in body
assert b"canonical(text())===canonical(msg)" in body
assert b"Hybrid composer verify:" in body
assert b"Hybrid composer submit:" in body
assert b"do not click or press Enter again" in body
print("PASS guarded composer submit source checks")

# Auto-install gating: five finished rounds and reviewed source only.
nodes=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in {"ready_to_install","full_baseline"}]
ns={"re":re,"json":json}
exec(compile(ast.Module(body=nodes,type_ignores=[]),str(p),"exec"),ns)
state={"source":"a"*40,"swift":"b"*40,"rounds":5,"await_review":True}
assert not ns["ready_to_install"](state,"b"*40)
assert ns["ready_to_install"](state,"c"*40)
assert not ns["ready_to_install"](None,"c"*40)
assert ns["ready_to_install"]({**state,"await_review":False},"b"*40)
with tempfile.TemporaryDirectory() as tmp:
    fixture=pathlib.Path(tmp)/"report.json"
    fixture.write_text(json.dumps({"valid":True,"missing":[],"metrics":{k:[1,2] for k in module.KEYS},"peak_rss_mib":100}))
    assert ns["full_baseline"](fixture)
    fixture.write_text(json.dumps({"valid":True,"missing":["ui_scroll"],"metrics":{},"peak_rss_mib":100}))
    assert not ns["full_baseline"](fixture)
assert b"INSTALL_ROUNDS=5" in body and b'OCP_REQUIRE_PERSISTENT_SIGNING":"1"' in body
print("PASS five-round install gates and full baseline fixture")
