"""Fully local candidate ranking and human-review experiment tooling."""
import argparse
import csv
import hashlib
import json
import math
import random
import re
import statistics
import time
import unicodedata
from datetime import date
from difflib import SequenceMatcher
from pathlib import Path

ROOT = Path(__file__).resolve().parent
# Frozen, separate synthetic training examples in feature space:
# bias, normalized-name character similarity, name token overlap, same locality, matching code.
TRAIN = [
    ((1,.98,.75,1,0),1), ((1,.83,.67,1,0),1), ((1,.73,.6,1,1),1),
    ((1,.92,.8,1,0),1), ((1,.86,.65,1,0),1), ((1,.79,.55,1,1),1),
    ((1,.95,.83,0,0),0), ((1,.85,.68,0,0),0), ((1,.35,.1,1,0),0),
    ((1,.45,.2,1,0),0), ((1,.58,.3,1,0),0), ((1,.2,0,0,0),0),
    ((1,.52,.25,0,1),0), ((1,.71,.4,0,0),0),
]
THRESHOLD, MARGIN = 0.70, 0.15

def norm(s):
    return " ".join(re.findall(r"[^\W_]+",unicodedata.normalize("NFKC",s).casefold()))

def same(a,b,k):
    return bool(norm(a[k])) and norm(a[k]) == norm(b[k])

def features(a,b):
    x,y = norm(a["name"]),norm(b["name"])
    t,u = set(x.split()),set(y.split())
    return (1,SequenceMatcher(None,x,y,autojunk=False).ratio(),
            len(t & u)/max(1,len(t | u)),float(same(a,b,"locality")),float(same(a,b,"facility_code")))

def sigmoid(z):
    return 1/(1+math.exp(-z))

def probability(w,x):
    return sigmoid(sum(a*b for a,b in zip(w,x)))

def fit():
    w=[0.]*5
    for _ in range(2500):
        grad=[0.]*5
        for x,y in TRAIN:
            loss_gradient=probability(w,x)-y
            for k,v in enumerate(x):
                grad[k] += loss_gradient*v
        w=[v-.35*(g/len(TRAIN)+(.007*v if k else 0))
           for k,(v,g) in enumerate(zip(w,grad))]
    return w

def valid_source(r):
    try:
        date.fromisoformat(r["evidence_date"])
    except (ValueError,TypeError):
        return False
    return (bool(re.fullmatch(r"https://registry\.example/[a-z0-9/-]+",r["source_url"]))
            and all(r[k] and r[k] in r["evidence"] for k in ("name","address","locality")))

def recommend(case, model):
    if case["data_kind"] != "synthetic":
        raise ValueError("Prototype accepts synthetic fixtures only")
    old=case["old"]
    candidates=[r for r in case["candidates"] if valid_source(r)]
    exact=[r for r in candidates if all(same(old,r,k) for k in ("facility_code","name","locality"))]
    rows=[]
    if len(exact)==1:
        method, selected, reason = "exact",exact[0],"Unique registry code, normalized name and locality"
    elif exact:
        method,selected,reason = "abstain",None,"Multiple exact identity records"
    else:
        ranked=sorted(((probability(model,features(old,r)),r["id"],r) for r in candidates
                       if not (old["facility_code"] and r["facility_code"] and
                               not same(old,r,"facility_code"))),key=lambda item:(-item[0],item[1]))
        rows=[dict(candidate_id=rid,score=round(score,6)) for score,rid,_ in ranked]
        gap=ranked[0][0]-(ranked[1][0] if len(ranked)>1 else 0) if ranked else 0
        if ranked and ranked[0][0]>=THRESHOLD and gap>=MARGIN:
            method,selected,reason="local_logistic",ranked[0][2],"Best eligible candidate passed score and margin"
        else:
            method,selected,reason="abstain",None,"No clear eligible evidence"
    # Address only. A name variant is evidence for identity, not a rename suggestion.
    action="abstain" if selected is None else "no_change" if same(old,selected,"address") else "update"
    status={"abstain":"needs_evidence","no_change":"no_change","update":"pending_review"}[action]
    return dict(case_id=case["id"], data_kind="synthetic", field="address",
                old_value=old["address"], proposed_value=selected["address"] if action=="update" else None,
                source_url=selected["source_url"] if selected else None,
                evidence_date=selected["evidence_date"] if selected else None,
                evidence=selected["evidence"] if selected else None, review_status=status,
                action=action,method=method,reason=reason,
                directions_review_required=action=="update",
                compared_evidence=[{k:r[k] for k in ("id","source_url","evidence_date","evidence")} for r in candidates],
                candidate_id=selected["id"] if selected else None,model_scores=rows)

def read(name):
    return json.loads((ROOT/name).read_text(encoding="utf-8"))

def emit(path,value):
    path.write_text(json.dumps(value,indent=2)+"\n",encoding="utf-8")

def totals(decisions,key):
    correct=missed=unsupported=0
    for cid, actual in decisions.items():
        expected=key[cid]
        correct+=int(expected is not None and actual==expected)
        missed+=int(expected is not None and actual!=expected)
        unsupported+=int(actual is not None and actual!=expected)
    return dict(correct_changes=correct, missed_changes=missed, unsupported_suggestions=unsupported,
                expected_changes=sum(key[cid] is not None for cid in decisions))

SHEET_FIELDS=["case_id","seconds","decision","candidate_id","notes"]
def prepare(out,cases,drafts):
    # Assign one arm per case for reviewer A and reverse it for reviewer B.
    # Reviewers independently receive only their own packs. No labels appear in packs.
    by_id={d["case_id"]:d for d in drafts}
    for r in ("A","B"):
        directory=out/f"reviewer_{r}"
        directory.mkdir(exist_ok=True)
        for arm in ("manual","assisted"):
            pack=[]
            for idx,c in enumerate(cases):
                # Each arm gets five from each fixture family and a mix of
                # exact updates/no-ops and ambiguous conflicts/no-evidence.
                first=(idx//3) in {0,1,4,5,8}
                assisted=(first==1) if r=="A" else (first==0)
                if assisted != (arm=="assisted"): continue
                pack.append(c | ({"suggestion":by_id[c["id"]]} if assisted else {}))
            random.Random(f"bloodbridge-20261213-{r}-{arm}").shuffle(pack)
            emit(directory/f"{arm}_pack.json",pack)
            with (directory/f"{arm}_timing.csv").open("w",newline="",encoding="utf-8") as f:
                w=csv.DictWriter(f,fieldnames=SHEET_FIELDS)
                w.writeheader()
                w.writerows({"case_id":c["id"]} for c in pack)

def score(out):
    key=read("answer_key.json")
    aggregate={}
    for arm in ("manual","assisted"):
        outcomes, seconds = {}, []
        for r in ("A","B"):
            folder=out/f"reviewer_{r}"
            pack=json.loads((folder/f"{arm}_pack.json").read_text(encoding="utf-8"))
            choices={c["id"]:{v["id"] for v in c["candidates"]} for c in pack}
            with (folder/f"{arm}_timing.csv").open(newline="",encoding="utf-8") as f:
                rows=list(csv.DictReader(f))
            if len(rows)!=len(choices) or {row["case_id"] for row in rows}!=set(choices):
                raise ValueError("Review sheet must contain each assigned case exactly once")
            for row in rows:
                cid=row["case_id"]; action=row["decision"].strip(); candidate=row["candidate_id"].strip()
                if action not in {"update","no_change","abstain"} or cid in outcomes:
                    raise ValueError(f"Incomplete or duplicate review in {arm}: {cid}")
                if (action=="update" and candidate not in choices[cid]) or (action!="update" and candidate):
                    raise ValueError(f"Invalid candidate in {arm}: {cid}")
                duration=float(row["seconds"])
                if not math.isfinite(duration) or duration<=0:
                    raise ValueError(f"Positive elapsed seconds required in {arm}: {cid}")
                seconds.append(duration)
                outcomes[cid]=candidate if action=="update" else None
        if set(outcomes)!=set(key):
            raise ValueError("Both arms must independently cover the same 30 case IDs")
        metrics=totals(outcomes,key)
        metrics["accepted_unsupported_changes"]=metrics.pop("unsupported_suggestions")
        aggregate[arm]=metrics|dict(cases=len(seconds),median_review_seconds=statistics.median(seconds),
                                    total_review_seconds=sum(seconds))
    emit(out/"human_review_results.json",aggregate)
    print(json.dumps(aggregate,indent=2))

def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("mode",choices=["run","score"])
    cli.add_argument("--out",required=True,type=Path)
    args=cli.parse_args()
    if args.mode=="score":
        try:
            score(args.out)
        except (ValueError,FileNotFoundError) as e:
            cli.error(str(e))
        return
    cases,key=read("cases.json"),read("answer_key.json")
    assert len(cases)==30 and len(key)==30 and {c["id"] for c in cases}==key.keys()
    args.out.mkdir(parents=True,exist_ok=False)
    start=time.perf_counter()
    model=fit()
    drafts=[recommend(c,model) for c in cases]
    elapsed=time.perf_counter()-start
    results=dict(fixture_cases=len(cases),synthetic_only=True,
                 route_counts={m:sum(d["method"]==m for d in drafts) for m in ("exact","local_logistic","abstain")},
                 draft_quality=totals({d["case_id"]:d["candidate_id"] if d["action"]=="update" else None
                                       for d in drafts},key),
                 machine_seconds=elapsed, human_review_seconds=None, api_calls=0,
                 input_tokens=0, output_tokens=0, api_cost_usd=0.0,
                 fixture_sha256=hashlib.sha256((ROOT/"cases.json").read_bytes()).hexdigest(),
                 answer_key_sha256=hashlib.sha256((ROOT/"answer_key.json").read_bytes()).hexdigest(),
                 model=dict(name="local_logistic",weights=model,threshold=THRESHOLD,margin=MARGIN))
    emit(args.out/"suggestions.json",drafts)
    emit(args.out/"automated_results.json",results)
    prepare(args.out,cases,drafts)
    print(json.dumps(results,indent=2))

if __name__=="__main__":
    main()
