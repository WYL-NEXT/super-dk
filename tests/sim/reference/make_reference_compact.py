"""Shrinks wowsims' raw results to what the DPS check needs: python make_reference_compact.py out wowsims.json"""
import json,sys,pathlib,re
src,dst=pathlib.Path(sys.argv[1]),pathlib.Path(sys.argv[2])
def aid(i): return str(i.get("spellId") or i.get("itemId") and f"item{i['itemId']}" or i.get("otherId"))+(f"#{i['tag']}" if i.get("tag") else "")
def unit(u,n):
    acts={}
    for a in u.get("actions",[]):
        rows=[{k:round(t.get(k,0)/n,4) for k in("casts","hits","crits","misses","dodges","glances","damage") if t.get(k)} for t in a.get("targets",[])]
        rows=[r for r in rows if r]  # wowsims lists targets that were never hit
        if rows: acts[aid(a["id"])]=rows
    return {"dps":round(u["dps"].get("avg",0),2),"actions":acts,"uptime":{aid(x["id"]):round(x["uptimeSecondsAvg"],2) for x in u.get("auras",[]) if x.get("uptimeSecondsAvg")}}
out={"source":"wowsims/wotlk 563e4a08cb15729f1fdcbcf68e6d68224553bfef, MIT licence","fights_per_result":3000,"note":"casts, hits and damage are per fight and per target; 1t300 = one target, 300 s +-5","characters":{},"results":{}}
for f in sorted(src.glob("*.stats.json")):
    d=json.loads(f.read_text()); pl=d["raidStats"]["parties"][0]["players"][0]
    out["characters"][f.name.split(".")[0]]={"finalStats":pl["finalStats"]["stats"],"pseudoStats":pl["finalStats"].get("pseudoStats")}
out["characters"]["unholy"].update(gear="p4_uh_2h",talents=(src/"unholy_talents.txt").read_text().split()[1],glyphs=["Ghoul","Icy Touch","Dark Death"])
out["characters"]["frost"].update(gear="p3_frost",talents="23050005-32005350352203012300033101351",glyphs=["Frost Strike","Obliterate","Disease"])
for f in sorted(src.glob("*__*.json")):
    d=json.loads(f.read_text()); m=d["raidMetrics"]; pl=m["parties"][0]["players"][0]
    out["results"][f.stem]={"dps":round(m["dps"]["avg"],2),"stdev":round(m["dps"]["stdev"],2),"player":unit(pl,3000),"pets":{p["name"]:unit(p,3000) for p in pl.get("pets",[]) if p.get("dps",{}).get("avg")}}
dst.write_text(json.dumps(out,indent=1),encoding="utf-8",newline="\n")
