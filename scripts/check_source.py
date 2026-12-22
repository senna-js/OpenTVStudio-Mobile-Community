from pathlib import Path
import json
root=Path(__file__).resolve().parents[1]
templates=list((root/"App/Resources/Templates").glob("*.json"))
assert len(templates)==4
for path in templates:
    t=json.loads(path.read_text())
    nodes={n["id"]:n for n in t["nodes"]}
    assert len(nodes)==len(t["nodes"])
    assert all(n["type"]==n["data"]["nodeType"] for n in nodes.values())
    degrees=dict.fromkeys(nodes,0)
    for e in t["edges"]:
        assert e["source"] in nodes and e["target"] in nodes
        degrees[e["target"]]+=1
    queue=[k for k,v in degrees.items() if v==0]
    visited=[]
    while queue:
        k=queue.pop();visited.append(k)
        for e in t["edges"]:
            if e["source"]==k:
                degrees[e["target"]]-=1
                if degrees[e["target"]]==0:queue.append(e["target"])
    assert len(visited)==len(nodes),path
    print("PASS DAG",path.stem,len(nodes),len(t["edges"]))
skills=list((root/"App/Resources/Skills").glob("*.md"))
assert len(skills)==19 and all(p.stat().st_size>0 for p in skills)
print("PASS skill fixtures",len(skills))
for f in ["project.yml",".github/workflows/build.yml","LICENSE","NOTICE","UPSTREAM.txt","Tests/StudioTests.swift"]:
    assert (root/f).is_file(),f
print("PASS package structure")
