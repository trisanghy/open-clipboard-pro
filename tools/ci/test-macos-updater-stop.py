#!/usr/bin/env python3
from pathlib import Path
import tempfile, subprocess
source=Path('install/macos.sh').read_text()
block=source.split('# Match only the executable inside this installation, owned by the current user.',1)[1].split('\n  return 1\n}',1)[0]+'\n  return 1\n}\n'
with tempfile.TemporaryDirectory() as d:
    root=Path(d)
    targets=[root/'Installed App.app', root/'Other App.app']
    source=root/'fixture.c'
    source.write_text('#include <signal.h>\n#include <unistd.h>\nint main(){signal(SIGTERM,SIG_IGN);for(;;)pause();}\n')
    procs=[]
    try:
        for target in targets:
            exe=target/'Contents/MacOS/OpenClipboardPro'
            exe.parent.mkdir(parents=True)
            subprocess.run(['cc',str(source),'-o',str(exe)],check=True)
            procs.append(subprocess.Popen([str(exe)]))
        import time
        time.sleep(.3)
        script=root/'stop.sh'
        script.write_text('set -euo pipefail\n'+block+'\nocp_stop_for_update "$1" "$2"\n')
        subprocess.run(['/bin/bash',str(script),str(targets[0]),str(procs[0].pid)],check=True,timeout=30)
        procs[0].wait(timeout=3)
        assert procs[0].returncode == -9
        assert procs[1].poll() is None
        print('PASS: only matching installed process force-stopped')
    finally:
        for proc in procs:
            if proc.poll() is None: proc.kill()
            proc.wait()
