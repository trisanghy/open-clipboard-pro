#!/usr/bin/env python3
import csv,json,math,re,sys,pathlib
required={"index_1000","index_10000","search_1000","search_exact_10000","search_fuzzy_10000","search_absent_10000","batch_text_1000","batch_mixed_70","batch_text_64m","archive_10000","reload_10000","archive_64m","reload_64m","edit_10000","ui_history_open","ui_scroll","ui_settings_open","ui_hide_reopen","ui_burst_loop_gap","idle_cpu_percent"}
def parse(path):
    p=pathlib.Path(path);raw=p.read_text(errors="replace");m={};cpu={};samples={};skips={}
    for line in raw.splitlines():
        a=line.split()
        if not a:continue
        if a[0]=="METRIC" and len(a)==4:m[a[1]]=[float(a[2]),float(a[3])]
        elif a[0]=="CPU" and len(a)==3:cpu[a[1]]=float(a[2])
        elif a[0]=="SAMPLES" and len(a)==3:samples[a[1]]=list(map(float,a[2].split(",")))
        elif a[0]=="SKIP" and len(a)>=3:skips[a[1]]=" ".join(a[2:])
    rss=re.search(r"^\s*(\d+)\s+maximum resident set size",raw,re.M)
    timings=re.search(r"([\d.]+)\s+real\s+([\d.]+)\s+user\s+([\d.]+)\s+sys",raw)
    valid=all(math.isfinite(v) and v>=0 for pair in m.values() for v in pair)
    return {"metrics":m,"cpu_ms":cpu,"samples":samples,"skips":skips,"missing":sorted(required-m.keys()),"peak_rss_mib":int(rss[1])/1048576 if rss else None,"process_time_s":list(map(float,timings.groups())) if timings else None,"valid":valid and "PASS full synthetic load" in raw}
def save(p,d):
    p=pathlib.Path(p);(p.parent/"report.json").write_text(json.dumps(d,indent=2))
    with (p.parent/"metrics.csv").open("w") as f:
        w=csv.writer(f);w.writerow(["metric","median","worst","cpu_ms","unit"])
        for k,(mid,worst) in d["metrics"].items():w.writerow([k,mid,worst,d["cpu_ms"].get(k,""),"percent" if k=="idle_cpu_percent" else "ms"])
def main():
    p=sys.argv[1];d=parse(p);save(p,d)
    print(json.dumps({"coverage":len(required&d["metrics"].keys()),"required":len(required),"missing":d["missing"],"skips":d["skips"],"peak_rss_mib":d["peak_rss_mib"],"process_time_s":d["process_time_s"]}))
    if not d["valid"]:return 1
    if len(sys.argv)==2:return 0
    base=parse(sys.argv[2])
    if d["missing"] or base["missing"] or not base["valid"] or d["peak_rss_mib"] is None or base["peak_rss_mib"] is None:
        print("REJECT: incomplete coverage/resources");return 1
    def ratio(x,y,floor=.05):return max(x,floor)/max(y,floor)
    groups={"ui":[],"search":[],"batch":[],"storage":[],"index":[],"idle":[]}
    violations=[]
    for k in sorted(required):
        a=base["metrics"][k];b=d["metrics"][k]
        r=ratio(b[0],a[0]);tail=ratio(b[1],a[1])
        g="ui" if k.startswith("ui_") else "search" if k.startswith("search") else "batch" if k.startswith("batch") else "storage" if k.startswith(("archive","reload","edit")) else "idle" if k.startswith("idle") else "index"
        groups[g].append(r)
        # Very small absolute jitter is ignored; otherwise limit regressions.
        if b[0]>a[0]+max(2,a[0]*.10) or b[1]>a[1]+max(4,a[1]*.20):violations.append(k)
    rss=d["peak_rss_mib"]/max(base["peak_rss_mib"],1)
    if rss>1.10 and d["peak_rss_mib"]-base["peak_rss_mib"]>16:violations.append("peak_rss")
    scores={k:sum(v)/len(v) for k,v in groups.items()}
    score=sum(scores.values())/len(scores)
    result={"group_ratios":scores,"aggregate_ratio":score,"rss_ratio":rss,"violations":violations,"accepted":score<=.97 and not violations}
    pathlib.Path(p).with_name("comparison.json").write_text(json.dumps(result,indent=2))
    print(json.dumps(result))
    return 0 if result["accepted"] else 1
if __name__=="__main__":sys.exit(main())
