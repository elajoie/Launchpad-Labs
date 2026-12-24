#!/usr/bin/env python3
"""Small Slurm REST API client for Lab 3. Standard library only: the login image has
python3 but no curl.

    TOKEN=$(scontrol token lifespan=900)         # SLURM_JWT=...; don't export it:
                                                 # srun and sbatch fail with SLURM_JWT set
    env "$TOKEN" python3 /shared/jobs/slurm_rest.py versions
    env "$TOKEN" python3 /shared/jobs/slurm_rest.py ping
    env "$TOKEN" python3 /shared/jobs/slurm_rest.py nodes
    env "$TOKEN" python3 /shared/jobs/slurm_rest.py submit 2   # one task on each of 2 nodes
"""
import json
import os
import sys
import urllib.error
import urllib.request

BASE = os.environ.get("SLURM_REST_URL", "http://slurm-restapi.slurm:6820")
VERSION = os.environ.get("SLURM_REST_VERSION", "v0.0.45")


def call(path, body=None):
    """GET, or POST when body is given; returns the decoded JSON reply."""
    headers = {"X-SLURM-USER-TOKEN": os.environ["SLURM_JWT"]}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(BASE + path, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as err:
        sys.exit("HTTP {} {}: {}".format(err.code, path, err.read().decode(errors="replace")[:500]))


def main():
    if "SLURM_JWT" not in os.environ:
        sys.exit('SLURM_JWT is not set: run  TOKEN=$(scontrol token lifespan=900)  and  env "$TOKEN" python3 ' + sys.argv[0] + " ...")
    cmd = sys.argv[1] if len(sys.argv) > 1 else "ping"
    api = "/slurm/" + VERSION

    if cmd == "versions":
        paths = call("/openapi/v3").get("paths", {})
        for v in sorted({p.split("/")[2] for p in paths if p.startswith("/slurm/v")}):
            print(v)
    elif cmd == "ping":
        # Field names differ between API versions, so print every field the server sends.
        for p in call(api + "/ping/").get("pings", []):
            print(p.get("hostname"), " ".join("{}={}".format(k, v) for k, v in sorted(p.items()) if k != "hostname"))
    elif cmd == "nodes":
        for n in call(api + "/nodes/").get("nodes", []):
            print(n.get("name"), ",".join(n.get("state", [])))
    elif cmd == "submit":
        nodes = int(sys.argv[2]) if len(sys.argv) > 2 else 1
        # A job that asks for more nodes than the partition has waits forever (PartitionNodeLimit).
        have = [n for n in call(api + "/nodes/").get("nodes", []) if "l40s" in (n.get("partitions") or [])]
        if have and nodes > len(have):
            sys.exit("error: {} nodes requested, partition l40s has {}; check WORKERS in /shared/jobs/cluster.env".format(nodes, len(have)))
        job = {
            "job": {
                "name": "rest-hello",
                "partition": "l40s",
                "current_working_directory": "/shared/jobs",
                "standard_output": "/shared/jobs/logs/rest-hello-%j.out",
                "environment": ["PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"],
                "nodes": str(nodes),
                "tasks": nodes,
            },
            "script": "#!/bin/bash\nsrun bash -c 'echo $HOSTNAME'\n",
        }
        reply = call(api + "/job/submit", job)
        for e in reply.get("errors", []):
            print("error:", e.get("description") or e.get("error"))
        if reply.get("job_id"):
            print("job_id", reply["job_id"])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
