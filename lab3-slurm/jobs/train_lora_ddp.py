#!/usr/bin/env python3
"""LoRA fine-tuning of Qwen2.5-1.5B-Instruct, data-parallel across Slurm nodes.

The same task as Lab 2's notebook (incident ticket -> one line of JSON), as a batch
job. torchrun starts one process per node; Hugging Face Trainer sees the torchrun
environment and wraps the model in DistributedDataParallel, so each step every GPU
trains on its own slice of the batch and NCCL averages the LoRA gradients.

Rank 0 then scores the adapter on the 60 held-out tickets and saves it under
/shared/runs/<run name>.
"""
import argparse
import json
import os
import re
import socket
import time
from pathlib import Path

import torch
import torch.distributed as dist
from datasets import load_dataset
from peft import LoraConfig, get_peft_model
from transformers import AutoModelForCausalLM, AutoTokenizer, Trainer, TrainingArguments

FIELDS = ("component", "severity", "action")


def parse_args():
    p = argparse.ArgumentParser()
    p.add_argument("--model", default=os.environ.get("LORA_BASE_MODEL", "Qwen/Qwen2.5-1.5B-Instruct"))
    p.add_argument("--data", default="/shared/jobs/data")
    p.add_argument("--out", default="/shared/runs")
    p.add_argument("--run-name", default="lora-ddp")
    p.add_argument("--epochs", type=float, default=3)
    p.add_argument("--batch-size", type=int, default=8, help="per GPU")
    p.add_argument("--lr", type=float, default=2e-4)
    return p.parse_args()


def main():
    args = parse_args()
    rank = int(os.environ.get("RANK", 0))
    world = int(os.environ.get("WORLD_SIZE", 1))
    local_rank = int(os.environ.get("LOCAL_RANK", 0))
    cuda = torch.cuda.is_available()
    if cuda:
        torch.cuda.set_device(local_rank)
    if world > 1 and not dist.is_initialized():
        # NCCL between GPUs; gloo lets the same script run on CPU for testing.
        dist.init_process_group(backend="nccl" if cuda else "gloo")
    gpu = torch.cuda.get_device_name(local_rank) if cuda else "cpu"
    print(f"[rank {rank}/{world}] {socket.gethostname()} {gpu}", flush=True)

    tok = AutoTokenizer.from_pretrained(args.model)
    if tok.pad_token is None:
        tok.pad_token = tok.eos_token
    model = AutoModelForCausalLM.from_pretrained(args.model, dtype=torch.bfloat16 if cuda else torch.float32)
    model = get_peft_model(model, LoraConfig(
        r=16, lora_alpha=32, lora_dropout=0.05, task_type="CAUSAL_LM",
        target_modules=["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"]))
    if rank == 0:
        model.print_trainable_parameters()

    ds = load_dataset("json", data_files={"train": f"{args.data}/triage-train.jsonl",
                                          "eval": f"{args.data}/triage-eval.jsonl"})

    def tokenize(row):
        prompt = tok.apply_chat_template(row["messages"][:2], tokenize=False, add_generation_prompt=True)
        full = tok.apply_chat_template(row["messages"], tokenize=False)
        prompt_ids = tok(prompt, add_special_tokens=False)["input_ids"]
        full_ids = tok(full, add_special_tokens=False)["input_ids"]
        assert full_ids[:len(prompt_ids)] == prompt_ids, "prompt must be a prefix of the full conversation"
        return {"input_ids": full_ids, "attention_mask": [1] * len(full_ids),
                "labels": [-100] * len(prompt_ids) + full_ids[len(prompt_ids):]}

    train_ds = ds["train"].map(tokenize, remove_columns=ds["train"].column_names)

    def collate(batch):
        width = max(len(b["input_ids"]) for b in batch)
        pad = lambda key, value: torch.tensor([b[key] + [value] * (width - len(b[key])) for b in batch])
        return {"input_ids": pad("input_ids", tok.pad_token_id), "attention_mask": pad("attention_mask", 0),
                "labels": pad("labels", -100)}

    out_dir = Path(args.out) / args.run_name
    trainer = Trainer(
        model=model,
        args=TrainingArguments(
            output_dir=str(out_dir / "trainer"),
            num_train_epochs=args.epochs,
            per_device_train_batch_size=args.batch_size,
            learning_rate=args.lr,
            lr_scheduler_type="cosine",
            warmup_steps=10,
            logging_steps=10,
            save_strategy="no",
            report_to="none",
            bf16=cuda,
            remove_unused_columns=False,
            ddp_find_unused_parameters=False,
            average_tokens_across_devices=False,   # report the per-GPU mean loss, comparable across node counts
            dataloader_num_workers=0,
            ddp_backend=("nccl" if cuda else "gloo") if world > 1 else None,
        ),
        train_dataset=train_ds,
        data_collator=collate,
    )
    t0 = time.time()
    result = trainer.train()
    train_s = time.time() - t0

    if trainer.is_world_process_zero():
        model = trainer.model
        model.eval()
        tok.padding_side = "left"
        rows = list(ds["eval"])
        hits = {k: 0 for k in ("json",) + FIELDS}
        all_three = 0
        for i in range(0, len(rows), 16):
            chunk = rows[i:i + 16]
            prompts = [tok.apply_chat_template(r["messages"][:2], tokenize=False, add_generation_prompt=True) for r in chunk]
            enc = tok(prompts, return_tensors="pt", padding=True).to(model.device)
            with torch.no_grad():
                out = model.generate(**enc, max_new_tokens=64, do_sample=False, pad_token_id=tok.pad_token_id)
            for row, o in zip(chunk, out):
                text = tok.decode(o[enc["input_ids"].shape[1]:], skip_special_tokens=True)
                gold = json.loads(row["messages"][2]["content"])
                match = re.search(r"\{.*\}", text, re.S)
                try:
                    pred = json.loads(match.group(0)) if match else None
                except json.JSONDecodeError:
                    pred = None
                pred = pred if isinstance(pred, dict) else None
                hits["json"] += pred is not None
                ok = [pred is not None and pred.get(f) == gold[f] for f in FIELDS]
                for f, good in zip(FIELDS, ok):
                    hits[f] += good
                all_three += all(ok)
        scores = {k: round(100 * v / len(rows)) for k, v in hits.items()}
        scores["all three"] = round(100 * all_three / len(rows))

        model.save_pretrained(out_dir / "adapter")
        tok.save_pretrained(out_dir / "adapter")
        steps = result.global_step
        summary = {"run": args.run_name, "nodes": int(os.environ.get("SLURM_NNODES", 1)), "gpus": world,
                   "global_batch": args.batch_size * world, "steps": steps, "train_seconds": round(train_s, 1),
                   "train_loss": round(result.training_loss, 4), "scores_percent": scores}
        (out_dir / "summary.json").write_text(json.dumps(summary, indent=2))
        print("RESULT " + json.dumps(summary), flush=True)

    if dist.is_available() and dist.is_initialized():
        dist.barrier()
        dist.destroy_process_group()


if __name__ == "__main__":
    main()
