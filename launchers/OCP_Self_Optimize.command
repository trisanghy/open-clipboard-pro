#!/bin/bash
# OCP one-click launcher v2.7. Runs only the experimental branch.
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$HOME/.npm-global/bin:$HOME/.bun/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
[[ "$(uname -s)" == Darwin ]] || { echo "Chỉ hỗ trợ macOS."; exit 1; }
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Cần Xcode Command Line Tools. Cài xong, mở lại launcher."
  /usr/bin/xcode-select --install || true
  exit 2
fi
for exe in git python3 codex; do command -v "$exe" >/dev/null || { echo "Thiếu $exe. Cần cài đặt và đăng nhập Codex CLI trước."; exit 2; }; done
export OCP_RUNNING_LAUNCHER_SHA="$(/usr/bin/shasum -a 256 "$0" | /usr/bin/awk '{print $1}')"
exec python3 - "$@" <<'PY'
import datetime, fcntl, hashlib, json, os, pathlib, plistlib, re, shutil, signal, subprocess, sys, tempfile, time, urllib.parse
REPO="https://github.com/trisanghy/open-clipboard-pro.git"
BRANCH="experiment/self-optimize"
CONFIG=pathlib.Path.home()/"Library/Application Support/OCP Self Optimize"
LOGROOT=pathlib.Path.home()/"Library/Logs/OpenClipboardPro/SelfOptimize"
CONFIG.mkdir(parents=True,exist_ok=True); LOGROOT.mkdir(parents=True,exist_ok=True)
LOCK=open(CONFIG/"watcher.lock","a+")
try:fcntl.flock(LOCK,fcntl.LOCK_EX|fcntl.LOCK_NB)
except BlockingIOError:print("Runner OCP đang chạy.");sys.exit(1)
LOG=open(LOGROOT/("watcher-"+datetime.datetime.now().strftime("%Y%m%d-%H%M%S")+".log"),"a",buffering=1)
compact=sys.stdout.isatty() and os.environ.get("OCP_VERBOSE")!="1"
last_display=None
last_round=0
current_version="—"
current_commit="—"
current_full_commit="—"
def project_header(version,commit,columns):
    full=f"Open Clipboard Pro | v{version} | {commit}"
    short=f"OCP | v{version} | {commit}"
    return full if len(full)<columns else short
def display(round_no,state,percent=None):
    global last_display,last_round
    last_round=round_no
    columns=max(1,shutil.get_terminal_size((80,24)).columns-1)
    lines=(project_header(current_version,current_commit,columns),f"Vòng lặp: {round_no}",state+(f" | {percent}%" if percent is not None else ""))
    if compact:lines=tuple(line[:columns] for line in lines)
    if lines==last_display:return
    if compact:
        if last_display is not None:sys.stdout.write(f"\x1b[{len(last_display)}A")
        sys.stdout.write("".join("\r\x1b[2K"+line+"\n" for line in lines))
        sys.stdout.flush()
    else:print(" | ".join(lines),flush=True)
    last_display=lines
def checkout_identity(src,sha):
    # Read the application version from the same verified checkout as the runner.
    try:
        with (src/"clipboard-lab/Info.plist").open("rb") as f:
            version=str(plistlib.load(f)["CFBundleShortVersionString"])
        if not re.fullmatch(r"[0-9][A-Za-z0-9.+_-]{0,39}",version):version="?"
    except (OSError,ValueError,KeyError,TypeError):version="?"
    return version,sha[:7]
def log(*args):
    s=" ".join(map(str,args))
    if not compact:print(s,flush=True)
    print(datetime.datetime.now().isoformat(),s,file=LOG,flush=True)
def read_progress(path):
    try:
        n,p,stage=path.read_text().strip().split("\t",2)
        n=int(n);p=int(p)
        if n>=0 and 0<=p<=100:display(n,"Đang xử lý",p);return stage
    except (OSError,ValueError):pass
    return ""

def redact_report(value):
    value=value.replace(str(pathlib.Path.home()),"~")
    value=re.sub(r"https://(?:chatgpt\.com|chat\.openai\.com)/(?:g/|c/)[^\s\"']+","[private chat URL]",value)
    value=re.sub(r"(?i)\b(?:bearer\s+[A-Za-z0-9._~+/\-=]+|sk-[A-Za-z0-9_-]{12,}|gh[pousr]_[A-Za-z0-9_]{12,}|github_pat_[A-Za-z0-9_]{12,})","[redacted credential]",value)
    value=re.sub(r"(?im)^([^\n]*(?:api[_ -]?key|access[_ -]?token|password|authorization)\s*[:=]\s*)[^\n]+",r"\1[redacted]",value)
    return value

def tail_file(path,limit):
    if path is None:return ""
    try:
        with path.open("rb") as f:
            f.seek(0,2);f.seek(max(0,f.tell()-limit))
            return f.read(limit).decode("utf-8","replace")
    except OSError:return ""

def save_failure(logpath,stage,code,extra=""):
    raw=tail_file(logpath,24000)
    detail=""
    paths=re.findall(r"^FAIL_LOG: (.+)$",raw,re.M)
    if paths:
        p=pathlib.Path(paths[-1])
        if p.is_file() and LOGROOT.resolve() in p.resolve().parents:detail=tail_file(p,24000)
    report_text=redact_report(
        "=== OCP DEBUG REPORT ===\n"
        +"Time: "+datetime.datetime.now().isoformat()+"\n"
        +"Project: Open Clipboard Pro\nWatcher: 2.7\n"
        +f"App: {current_version}\nCommit: {current_full_commit}\nRound: {last_round}\nStage: {stage}\nExit: {code}\n"
        +"=== SYSTEM ===\n"+command(["/usr/bin/sw_vers"])+"\n"+command(["/usr/bin/uname","-m"])+"\n"
        +"=== FAILURE ===\n"+extra+"\n"
        +"=== RUNNER LOG ===\n"+(raw or "(No runner output)")+"\n"
        +"=== STAGE LOG ===\n"+(detail or "(No separate stage log)")+"\n"
        +"=== WATCHER LOG ===\n"+tail_file(pathlib.Path(LOG.name),12000)+"\n")
    try:
        report=LOGROOT/"latest-error.txt"
        tmp=LOGROOT/("error-"+str(time.time_ns())+".tmp")
        tmp.write_text(report_text,encoding="utf-8")
        os.replace(tmp,report)
        log("Chi tiết lỗi:",report)
    except OSError as e:log("Không ghi được báo cáo lỗi:",e)
    try:
        env=os.environ.copy();env.update({"LANG":"en_US.UTF-8","LC_ALL":"en_US.UTF-8"})
        subprocess.run(["/usr/bin/pbcopy"],input=report_text.encode("utf-8"),timeout=5,check=True,capture_output=True,env=env)
        log("Đã copy báo cáo lỗi vào clipboard.")
        return True
    except (OSError,subprocess.SubprocessError) as e:
        log("Không copy được báo cáo lỗi:",e)
        return False

def command(args,timeout=15):
    try:
        p=subprocess.run(args,capture_output=True,text=True,timeout=timeout)
        return p.stdout.strip() if p.returncode==0 else ""
    except (OSError,subprocess.TimeoutExpired):return ""
def apple(script,*args):
    return command(["/usr/bin/osascript","-",*args] ,timeout=15) if not script else _apple(script,args)
def _apple(script,args):
    try:
        p=subprocess.run(["/usr/bin/osascript","-",*args],input=script,text=True,capture_output=True,timeout=20)
        return p.stdout.strip() if p.returncode==0 else ""
    except (OSError,subprocess.TimeoutExpired):return ""
def valid(url,project_only=False):
    try:
        p=urllib.parse.urlparse(url)
        if p.scheme!="https" or p.netloc not in ("chatgpt.com","chat.openai.com"):return ""
        path=p.path.rstrip("/")
        pattern=r"/g/g-p-[A-Za-z0-9_-]+/project" if project_only else r"/(?:c/[A-Za-z0-9_-]+|g/g-p-[A-Za-z0-9_-]+/(?:project|c/[A-Za-z0-9_-]+))"
        return "https://chatgpt.com"+path if re.fullmatch(pattern,path) else ""
    except ValueError:return ""
def chrome_open(url):
    subprocess.run(["/usr/bin/open","-a","Google Chrome",url],check=False)
def chrome_tabs():
    raw=apple('''
if not (application "Google Chrome" is running) then return "NOT_RUNNING"
set tabSeparator to ASCII character 9
set rowSeparator to ASCII character 10
set rows to {"OK"}
tell application "Google Chrome"
 repeat with w in windows
  repeat with t in tabs of w
   set tabURL to URL of t
   set tabTitle to title of t
   if tabURL is not missing value and tabTitle is not missing value then
    set end of rows to ((tabURL as text) & tabSeparator & (tabTitle as text))
   end if
  end repeat
 end repeat
end tell
set AppleScript's text item delimiters to rowSeparator
return rows as text
''')
    if raw=="NOT_RUNNING":return "not_running",[]
    if raw!="OK" and not raw.startswith("OK\n"):return "unavailable",[]
    tabs=[]
    for row in raw.splitlines()[1:]:
        u,sep,title=row.partition("\t")
        if sep:tabs.append((u,title))
    return "ok",tabs

def title_is_ocp(title):
    name=title.strip().casefold()
    for suffix in (" - chatgpt"," | chatgpt"," — chatgpt"):
        if name.endswith(suffix):name=name[:-len(suffix)].strip()
    return name in ("tối ưu open clipboard pro","open clipboard pro self optimize","ocp self optimize")

def matching_tab(tabs,saved=""):
    # Exact known conversation title and validated chat URL, never an OMP tab.
    found={valid(u) for u,title in tabs if title_is_ocp(title) and valid(u) and not valid(u,True)}
    if len(found)==1:return next(iter(found))
    if saved and saved in {valid(u) for u,_ in tabs}:return saved
    return ""

def focus(url):
    return apple('''
on run argv
 set wanted to item 1 of argv
 if not (application "Google Chrome" is running) then return ""
 tell application "Google Chrome"
  repeat with w in windows
   set i to 0
   repeat with t in tabs of w
    set i to i + 1
    set u to URL of t
    if u is wanted or u starts with (wanted & "?") or u is (wanted & "/") then
     set active tab index of w to i
     set index of w to 1
     activate
     return "found"
    end if
   end repeat
  end repeat
 end tell
 return ""
end run
''',url)=="found"
def active_route():
    return apple('tell application "Google Chrome" to get URL of active tab of front window')
def active_id():
    return apple('tell application "Google Chrome" to get id of active tab of front window')
def chrome_js(js):
    # OMP-style check: bind to exact active tab ID and URL before reading link metadata.
    u=active_route();tid=active_id()
    if not tid or not re.match(r"^https://(?:chatgpt\.com|chat\.openai\.com)(?:/|$)",u):return ""
    return apple('''
on run argv
 tell application "Google Chrome"
  if (count of windows) is 0 then error "No Chrome window"
  set t to active tab of front window
  if ((id of t) as text) is not (item 3 of argv) then error "Chrome tab changed"
  considering case
   if (URL of t as text) is not (item 1 of argv) then error "Conversation changed"
  end considering
  tell t to execute javascript (item 2 of argv)
 end tell
end run
''',u,js,tid)
PROJECT_JS=r"""(()=>{
 const n=s=>(s||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/\u0111/g,'d').trim().toLowerCase();
 const clean=a=>{try{const u=new URL(a.href,location.href);if(u.origin!==location.origin)return '';return u.origin+u.pathname.replace(/\/$/,'')}catch{return ''}};
 const links=[...document.querySelectorAll('a[href]')].filter(a=>[a.innerText,a.getAttribute('aria-label'),a.getAttribute('title')].some(x=>['ocp','open clipboard pro'].includes(n(x)))).map(clean).filter(x=>/^https:\/\/(chatgpt\.com|chat\.openai\.com)\/g\/g-p-[A-Za-z0-9_-]+\/project$/.test(x));
 const unique=[...new Set(links)];return unique.length===1?unique[0]:'';
})()"""
CHAT_JS=r"""(()=>{
 const m=location.pathname.replace(/\/$/,'').match(/^(\/g\/g-p-[A-Za-z0-9_-]+)\/project$/);if(!m)return '';
 const n=s=>(s||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/\u0111/g,'d').trim().toLowerCase();
 const names=['toi uu open clipboard pro','open clipboard pro self optimize','ocp self optimize'];
 const candidates=new Map();
 for(const a of document.querySelectorAll('main a[href],[role="main"] a[href]')){
  try{const u=new URL(a.href,location.href),p=u.pathname.replace(/\/$/,'');if(u.origin!==location.origin||!(p.startsWith(m[1]+'/c/')||/^\/c\/[A-Za-z0-9_-]+$/.test(p)))continue;
   const label=[a.innerText,a.getAttribute('aria-label'),a.title].some(x=>names.includes(n(x)));
   if(label)candidates.set(p.split('/').pop(),u.origin+p);
  }catch{}
 }
 return candidates.size===1?[...candidates.values()][0]:'';
})()"""
def chat_key(url):
    u=valid(url)
    return u.rsplit("/",1)[-1] if u and not valid(u,True) else ""
def same_chat(a,b):
    return bool(chat_key(a) and chat_key(a)==chat_key(b))
def read_route(path):
    try:return valid(path.read_text().strip())
    except OSError:return ""
def write_route(path,url):
    tmp=path.with_suffix(".tmp")
    tmp.write_text(url+"\n");os.replace(tmp,path)
def open_chat():
    saved=CONFIG/"chat-url.txt"
    project_file=CONFIG/"project-url.txt"
    url=read_route(saved);project=read_route(project_file)
    if not valid(project,True):project=""
    status,tabs=chrome_tabs()
    chosen=matching_tab(tabs,url)
    # Recognize scoped and unscoped aliases of the same conversation.
    if not chosen and chat_key(url):
        chosen=next((valid(u) for u,_ in tabs if same_chat(u,url)),"")
    if chosen and not valid(chosen,True):
        write_route(saved,chosen)
        if "/g/g-p-" in chosen:write_route(project_file,chosen.rsplit("/c/",1)[0]+"/project")
        if focus(chosen):log("Đã dùng tab OCP đang mở.")
        else:log("Tab OCP tồn tại; không mở trùng.")
        return
    if status=="unavailable":log("Không đọc được Chrome; không mở thêm tab.");return
    if chat_key(url):
        chrome_open(url);log("Đã yêu cầu mở chat OCP đã lưu.");return
    # No blank homepage fallback. Reuse an existing ChatGPT tab to locate OCP.
    if not project:
        existing=next((u for u,_ in tabs if re.match(r"^https://(?:chatgpt\.com|chat\.openai\.com)(?:/|$)",u)),"")
        if not existing or not focus(existing):log("Chưa xác minh được chat OCP; không mở tab mới.");return
        for _ in range(8):
            project=valid(chrome_js(PROJECT_JS),True)
            if project:break
            time.sleep(.5)
        if not project:log("Không tìm thấy project OCP; dùng OCP_Bind_Chat.command nếu cần.");return
        write_route(project_file,project)
    base=project.rsplit("/",1)[0]
    status,tabs=chrome_tabs()
    scoped={valid(u) for u,title in tabs if valid(u).startswith(base+"/c/") and title_is_ocp(title)}
    if len(scoped)==1:
        url=scoped.pop();write_route(saved,url);focus(url);return
    if status!="ok":return
    # Like OMP, use the verified project page to discover an exact conversation.
    # Navigate an existing blank/home ChatGPT tab if available; otherwise open only the verified project page.
    if not focus(project):
        blank=next((u for u,_ in tabs if u.rstrip("/")=="https://chatgpt.com"),"")
        if blank and focus(blank):
            apple('''
on run argv
 tell application "Google Chrome"
  set t to active tab of front window
  if URL of t is "https://chatgpt.com/" or URL of t is "https://chatgpt.com" then set URL of t to item 1 of argv
 end tell
end run
''',project)
        else:chrome_open(project)
    for _ in range(12):
        if valid(active_route(),True)==project:
            url=valid(chrome_js(CHAT_JS))
            if chat_key(url):
                write_route(saved,url)
                status,tabs=chrome_tabs()
                existing=next((valid(u) for u,_ in tabs if same_chat(u,url)),"")
                if existing:focus(existing)
                elif status=="ok":chrome_open(url)
                log("Đã xác minh chat OCP từ trang dự án.");return
        time.sleep(.5)
    log("Project OCP đã xác minh nhưng chưa có chat duy nhất; không mở chat ngẫu nhiên.")
def remote():
    v=command(["git","ls-remote","--exit-code",REPO,"refs/heads/"+BRANCH],20).split()
    return v[0] if v and re.fullmatch("[0-9a-f]{40}",v[0]) else ""
stop=False
child=None
def on_signal(*_):
    global stop
    stop=True
signal.signal(signal.SIGINT,on_signal);signal.signal(signal.SIGTERM,on_signal)
def terminate(p):
    if p.poll() is not None:return
    log("Dừng lượt cũ an toàn.")
    try:os.killpg(p.pid,signal.SIGTERM)
    except ProcessLookupError:return
    try:p.wait(timeout=20)
    except subprocess.TimeoutExpired:
        try:os.killpg(p.pid,signal.SIGKILL)
        except ProcessLookupError:pass
        p.wait()
def stage_launcher(src):
    candidate=src/"launchers/OCP_Self_Optimize.command"
    content=candidate.read_bytes()
    if hashlib.sha256(content).hexdigest()==os.environ.get("OCP_RUNNING_LAUNCHER_SHA"):
        return None
    subprocess.run(["/bin/bash","-n",str(candidate)],check=True)
    # Validate the embedded Python too, because bash -n cannot parse heredocs.
    header=b"exec python3 - "+b'"$@"'+b" <<'PY'\n"
    if header in content:
        embedded=content.split(header,1)[1].rsplit(b"\nPY",1)[0]
        compile(embedded,str(candidate),"exec")
    fd,temp=tempfile.mkstemp(prefix="launcher-",suffix=".command",dir=CONFIG)
    try:
        with os.fdopen(fd,"wb") as f:
            f.write(content);f.flush();os.fsync(f.fileno())
        os.chmod(temp,0o700)
        destination=CONFIG/"latest-launcher.command"
        os.replace(temp,destination)
        return destination
    finally:
        if os.path.exists(temp):os.unlink(temp)

def reload_launcher(path):
    log("Đã xác minh cú pháp launcher mới; nạp lại ngay trong Terminal hiện tại.")
    env=os.environ.copy()
    env["OCP_WATCHER_RELOADED"]="1"
    # The old runner has already stopped and its temporary clone is removed.
    # Release the lock so the replacement process can acquire it normally.
    LOG.flush();LOG.close();LOCK.close()
    if compact and last_display is not None:sys.stdout.write(f"\x1b[{len(last_display)}A\r\x1b[J");sys.stdout.flush()
    os.execve("/bin/bash",["/bin/bash",str(path)],env)

log("OCP watcher v2.7 | OMP-style project routing + automatic error copy")
display(0,"Đang chuẩn bị",0)
if os.environ.pop("OCP_WATCHER_RELOADED","")!="1":
    try:open_chat()
    except (OSError,ValueError) as e:log("Chrome discovery:",e)
last=""
while not stop:
    sha=remote()
    if not sha or sha==last:
        for _ in range(15):
            if stop:break
            time.sleep(1)
        continue
    log("Commit mới:",sha)
    display(0,"Đang tải mã nguồn",0)
    reload_path=None
    logpath=None
    current_full_commit=sha
    with tempfile.TemporaryDirectory(prefix="ocp-watch-") as work:
        src=pathlib.Path(work)/"source"
        try:
            subprocess.run(["git","clone","--quiet","--single-branch","--depth","1","--branch",BRANCH,REPO,str(src)],check=True,timeout=120)
            actual=command(["git","-C",str(src),"rev-parse","HEAD"])
            if actual!=sha:
                log("Commit thay đổi khi tải; tải lại.");continue
            current_version,current_commit=checkout_identity(src,actual)
            log("Phiên bản ứng dụng:",current_version,"Commit:",actual)
            display(0,"Đang chuẩn bị",0)
            reload_path=stage_launcher(src)
            if reload_path is not None:
                log("Phát hiện thay đổi nội dung launcher trên GitHub.")
            else:
                runner=src/"tools/self-optimize.sh"
                subprocess.run(["/bin/bash","-n",str(runner)],check=True)
                progress_file=pathlib.Path(work)/"progress.tsv"
                env=os.environ.copy();env["OCP_PROGRESS_FILE"]=str(progress_file)
                logpath=LOGROOT/("runner-"+sha[:12]+"-"+str(time.time_ns())+".log")
                with logpath.open("ab",buffering=0) as runner_log:
                    child=subprocess.Popen(["/bin/bash",str(runner),"--optimize","10"],cwd=src,start_new_session=True,env=env,stdout=runner_log,stderr=subprocess.STDOUT)
                next_sha=""
                while child.poll() is None and not stop:
                    for _ in range(15):
                        read_progress(progress_file)
                        if child.poll() is not None or stop:break
                        time.sleep(1)
                    if stop or child.poll() is not None:break
                    v=remote()
                    if v and v!=sha:
                        next_sha=v;log("Phát hiện runner/commit mới:",v);break
                stage=read_progress(progress_file)
                if stop or next_sha:
                    display(last_round,"Đang tải bản mới" if next_sha else "Đang dừng")
                    terminate(child)
                else:
                    log("Kết thúc commit",sha,"mã",child.returncode,"; tiếp tục theo dõi commit mới.")
                    if child.returncode==0:display(last_round,"Đã kết thúc • Chờ commit mới")
                    else:
                        copied=save_failure(logpath,stage or "Khởi động",child.returncode)
                        display(last_round,"Lỗi: "+(stage or "Khởi động")+(" | Đã copy" if copied else " | Xem log"))
                last=sha
        except (OSError,subprocess.SubprocessError,SyntaxError) as e:
            log("Không chạy được:",e)
            copied=save_failure(logpath,"Tải/khởi chạy",getattr(e,"returncode",1),str(e))
            display(0,"Lỗi tải/khởi chạy"+(" | Đã copy" if copied else " | Xem log"))
            for _ in range(15):
                if stop:break
                time.sleep(1)
        finally:
            if child is not None:terminate(child);child=None
    if reload_path is not None and not stop:
        reload_launcher(reload_path)
display(last_round,"Đã dừng")
log("Đã dừng watcher. Báo cáo:",LOGROOT)
PY
