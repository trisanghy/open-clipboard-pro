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

# Direct-only regression checks.
import json,math
assert b"codex exec" not in raw and b"OCP-HYBRID-" not in raw
assert b"AMBIGUOUS_SEND" in body and b"Direct composer submit:" in body
assert b"do not click or press Enter again" in body
nodes=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in {"ready_to_install","full_baseline","comparable","compare_direct"}]
keys=set("index_1000 index_10000 search_1000 search_exact_10000 search_fuzzy_10000 search_absent_10000 batch_text_1000 batch_mixed_70 batch_text_64m archive_10000 reload_10000 archive_64m reload_64m edit_10000 ui_history_open ui_scroll ui_settings_open ui_hide_reopen ui_burst_loop_gap idle_cpu_percent".split())
ns={"re":re,"json":json,"math":math,"KEYS":keys}
exec(compile(ast.Module(body=nodes,type_ignores=[]),str(p),"exec"),ns)
assert ns["ready_to_install"]({"tree":"a"*40},"a"*40)
assert not ns["ready_to_install"]({"tree":"a"*40},"b"*40)
base={"valid":True,"missing":[],"metrics":{k:[100,120] for k in keys},"peak_rss_mib":100}
fast={**base,"metrics":{k:[80,100] for k in keys}}
assert ns["comparable"](base) and ns["compare_direct"](fast,base)["accepted"]
assert not ns["compare_direct"]({**fast,"peak_rss_mib":130},base)["accepted"]
assert not ns["comparable"]({**base,"missing":["ui_scroll"]})
assert b"INSTALL_ROUNDS=5" in body
print("PASS direct benchmark comparison and exact best-tree install gate")
