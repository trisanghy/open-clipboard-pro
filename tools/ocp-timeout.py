#!/usr/bin/env python3
import os,signal,subprocess,sys
p=subprocess.Popen(sys.argv[2:],start_new_session=True)
def stop(code):
    try:os.killpg(p.pid,signal.SIGTERM)
    except ProcessLookupError:pass
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:
        try:os.killpg(p.pid,signal.SIGKILL)
        except ProcessLookupError:pass
        p.wait()
    sys.exit(code)
def forward(sig,_):stop(128+sig)
signal.signal(signal.SIGTERM,forward)
signal.signal(signal.SIGINT,forward)
try:sys.exit(p.wait(timeout=float(sys.argv[1])))
except subprocess.TimeoutExpired:
    print("TIMEOUT",file=sys.stderr);stop(124)
