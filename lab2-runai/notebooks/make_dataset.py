#!/usr/bin/env python3
"""Generate the incident-triage dataset used by lora-finetune.ipynb.

Each example is a support ticket written in free text, and the answer is one line
of JSON with three fields: component, severity and action. The rules the model has
to learn are in the tables below: which symptom belongs to which component, which
impact means which severity, and the team's standard first action for each symptom.

The output is deterministic (fixed seed), so everyone gets the same files:
  python3 make_dataset.py            # writes data/triage-train.jsonl and data/triage-eval.jsonl
"""
import json
import random
from pathlib import Path

SEED = 20261219
N_TRAIN = 320
N_EVAL = 60

# symptom text -> (component, standard first action)
SYMPTOMS = {
    "pods are stuck in Pending with 'Insufficient nvidia.com/gpu'": ("scheduler", "check project GPU quota and idle GPUs in Run:ai"),
    "the workload was preempted and restarted twice this morning": ("scheduler", "check project GPU quota and idle GPUs in Run:ai"),
    "a job has been queued for an hour although nvidia-smi shows idle GPUs": ("scheduler", "check project GPU quota and idle GPUs in Run:ai"),
    "nvidia-smi fails with 'Failed to initialize NVML: Driver/library version mismatch'": ("gpu-driver", "restart the nvidia-driver-daemonset pod on the node"),
    "the node stopped advertising nvidia.com/gpu after a kernel update": ("gpu-driver", "restart the nvidia-driver-daemonset pod on the node"),
    "dmesg shows Xid 79 'GPU has fallen off the bus'": ("gpu-driver", "drain the node and open a hardware ticket"),
    "model responses take 30 seconds and the KV cache is full": ("inference", "scale out decode workers"),
    "the vLLM worker crashes with CUDA out of memory at startup": ("inference", "lower gpu-memory-utilization or max-model-len"),
    "the model server returns HTTP 500 for long prompts": ("inference", "lower gpu-memory-utilization or max-model-len"),
    "clients get 401 'invalid API key' from the gateway": ("gateway", "rotate the virtual key in LiteLLM"),
    "a team gets 429 'budget exceeded' from the gateway": ("gateway", "raise the team budget in LiteLLM"),
    "the gateway UI shows no spend data since yesterday": ("gateway", "check the LiteLLM Postgres pod"),
    "the PVC is stuck in Pending with 'no persistent volumes available'": ("storage", "check the nfs-client provisioner logs"),
    "training fails with 'No space left on device' while writing checkpoints": ("storage", "expand the PVC or clean old checkpoints"),
    "model download from Hugging Face stalls at 0 percent": ("networking", "check egress proxy and HF_TOKEN"),
    "the Jupyter URL returns 502 Bad Gateway": ("networking", "check the workspace ingress and pod readiness"),
    "the browser shows a certificate warning on the Run:ai URL": ("networking", "trust the Run:ai CA certificate"),
}

# impact text -> severity
IMPACTS = {
    "Production is down for all users.": "sev1",
    "Every customer-facing chat is failing right now.": "sev1",
    "The whole data science team is blocked.": "sev1",
    "Some requests fail, most still work.": "sev2",
    "It is slow but still usable.": "sev2",
    "One team is affected, others are fine.": "sev2",
    "Only my dev namespace is affected.": "sev3",
    "It happens on a test cluster, no deadline.": "sev3",
    "Low priority, just wanted to report it.": "sev3",
}

OPENERS = ["Hi on-call,", "Hello,", "Urgent:", "FYI:", "Hey team,", "Ticket from the ML platform channel:", ""]
WHO = ["our fraud-detection project", "team nlp-research", "the chatbot service", "project lab",
       "the recommendation pipeline", "team vision", "the RAG demo", "the finance analytics group"]
WHERE = [lambda r: f"in namespace runai-{r.choice(['lab', 'prod', 'dev'])}",
         lambda r: f"on node gpu-{r.randint(1, 24):02d}",
         lambda r: f"since {r.randint(0, 23):02d}:00 UTC",
         lambda r: "after this morning's upgrade",
         lambda r: f"in cluster aif-{r.choice(['a', 'b', 'c'])}"]
CLOSERS = ["Thanks!", "Please help.", "Can someone look?", "", "Logs attached.", "Who owns this?"]

SYSTEM = ("You are the on-call triage assistant for an AI factory. Read the ticket and reply with one line "
          "of JSON only, with the keys component, severity and action.")


def ticket(rng: random.Random, symptom: str, impact: str) -> str:
    where = rng.choice(WHERE)(rng)
    parts = [rng.choice(OPENERS), f"For {rng.choice(WHO)}, {symptom} {where}.", impact, rng.choice(CLOSERS)]
    return " ".join(p for p in parts if p)


def example(rng: random.Random, symptom: str, impact: str) -> dict:
    component, action = SYMPTOMS[symptom]
    answer = {"component": component, "severity": IMPACTS[impact], "action": action}
    return {"messages": [
        {"role": "system", "content": SYSTEM},
        {"role": "user", "content": ticket(rng, symptom, impact)},
        {"role": "assistant", "content": json.dumps(answer)},
    ]}


def main() -> None:
    rng = random.Random(SEED)
    pairs = [(s, i) for s in SYMPTOMS for i in IMPACTS]          # 17 x 9 = 153 combinations
    rng.shuffle(pairs)
    eval_pairs, train_pairs = pairs[:N_EVAL], pairs[N_EVAL:]     # eval combinations never appear in training
    train = [example(rng, *rng.choice(train_pairs)) for _ in range(N_TRAIN)]
    evals = [example(rng, *p) for p in eval_pairs]
    out = Path(__file__).resolve().parent / "data"
    out.mkdir(exist_ok=True)
    for name, rows in (("triage-train.jsonl", train), ("triage-eval.jsonl", evals)):
        with open(out / name, "w") as f:
            for row in rows:
                f.write(json.dumps(row) + "\n")
        print(f"wrote {len(rows):4d} examples to data/{name}")


if __name__ == "__main__":
    main()
