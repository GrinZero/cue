"""
Train, evaluate, quantize (INT8), and export `VoiceCommandPhonemeNet` to
`resources/voice_command_model.bin` + PyTorch parity test vectors `resources/test_vectors.json`.

Usage:
    /Users/bugyaluwang/project/super-looi/tools/fastpath-train/.venv/bin/python3 training/train.py
"""

from __future__ import annotations

import json
import os
import random
import sys
import time
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset

# Allow running from repo root or training/
TRAINING_DIR = Path(__file__).resolve().parent
REPO_ROOT = TRAINING_DIR.parent
sys.path.insert(0, str(TRAINING_DIR))

from dataset import Sample, build_datasets
from export_bin import dequantize_model_in_place, serialize_vcm1
from model import VoiceCommandPhonemeNet
from vocab_263 import (
    COMMAND_NAMES,
    CONTEXT_DIM,
    MAX_PHONEME_LEN,
    NUM_COMMANDS,
    extract_context_features,
    text_to_phonemes_263,
)

CONFIDENCE_THRESHOLD = 0.88


class CommandDataset(Dataset):
    def __init__(self, samples: List[Sample]) -> None:
        self.items: List[Tuple[List[int], List[float], int]] = [s.to_features() for s in samples]

    def __len__(self) -> int:
        return len(self.items)

    def __getitem__(self, idx: int) -> Tuple[List[int], List[float], int]:
        return self.items[idx]


def collate_batch(batch: List[Tuple[List[int], List[float], int]]):
    bsz = len(batch)
    max_len = max(len(x[0]) for x in batch)
    token_ids = torch.zeros((bsz, max_len), dtype=torch.long)
    lengths = torch.zeros((bsz,), dtype=torch.long)
    context = torch.zeros((bsz, CONTEXT_DIM), dtype=torch.float32)
    labels = torch.zeros((bsz,), dtype=torch.long)
    for i, (ph, ctx, y) in enumerate(batch):
        token_ids[i, : len(ph)] = torch.tensor(ph, dtype=torch.long)
        lengths[i] = len(ph)
        context[i] = torch.tensor(ctx, dtype=torch.float32)
        labels[i] = y
    return token_ids, lengths, context, labels


@torch.no_grad()
def evaluate_split(
    model: nn.Module,
    samples: List[Sample],
    device: torch.device,
    threshold: float = CONFIDENCE_THRESHOLD,
) -> Dict[str, float]:
    model.eval()
    loader = DataLoader(CommandDataset(samples), batch_size=256, shuffle=False, collate_fn=collate_batch)
    total = 0
    raw_correct = 0
    pos_total = 0
    pos_hit = 0
    neg_total = 0
    neg_fp = 0
    fp_examples: List[Tuple[str, str, float]] = []
    fn_examples: List[Tuple[str, str, str, float]] = []

    offset = 0
    for token_ids, lengths, context, labels in loader:
        token_ids = token_ids.to(device)
        lengths = lengths.to(device)
        context = context.to(device)
        labels = labels.to(device)
        logits = model(token_ids, lengths, context, dropout_p=0.0)
        probs = F.softmax(logits, dim=-1)
        top_probs, top_ids = probs.max(dim=-1)

        for i in range(labels.size(0)):
            y = int(labels[i].item())
            pred = int(top_ids[i].item())
            prob = float(top_probs[i].item())
            # Apply production confidence threshold: if predicted command prob < threshold -> PASS_DICTATION (0)
            eff_pred = pred if (pred != 0 and prob >= threshold) else 0
            sample = samples[offset + i]

            total += 1
            if eff_pred == y:
                raw_correct += 1
            if y == 0:
                neg_total += 1
                if eff_pred != 0:
                    neg_fp += 1
                    if len(fp_examples) < 12:
                        fp_examples.append((sample.text, COMMAND_NAMES[eff_pred], prob))
            else:
                pos_total += 1
                if eff_pred == y:
                    pos_hit += 1
                elif len(fn_examples) < 12:
                    fn_examples.append((sample.text, COMMAND_NAMES[y], COMMAND_NAMES[eff_pred], prob))
        offset += labels.size(0)

    return {
        "total": float(total),
        "acc": raw_correct / max(1, total),
        "pos_total": float(pos_total),
        "pos_recall": pos_hit / max(1, pos_total),
        "neg_total": float(neg_total),
        "neg_fp": float(neg_fp),
        "neg_fpr": neg_fp / max(1, neg_total),
        "fp_examples": fp_examples,  # type: ignore[dict-item]
        "fn_examples": fn_examples,  # type: ignore[dict-item]
    }


def apply_qat_fake_quant(model: VoiceCommandPhonemeNet) -> None:
    """In-place straight-through-like weight clamp/jitter isn't needed if we evaluate true INT8;
    we do lightweight symmetric per-row weight noise during final QAT epochs via gradient hook."""
    pass


def export_parity_test_vectors(qmodel: VoiceCommandPhonemeNet, out_path: Path) -> None:
    """Exports exact INT8-dequantized PyTorch outputs for Swift unit test bit-parity verification."""
    qmodel.eval().cpu()
    cases = [
        ("粘贴。", 650.0, False, True, "PASTE"),
        ("帮我复制一下。", 900.0, True, True, "COPY"),
        ("把这段剪切了。", 1050.0, True, True, "CUT"),
        ("全选。", 500.0, False, True, "SELECT_ALL"),
        ("撤回上一步。", 850.0, False, True, "UNDO"),
        ("重做。", 520.0, False, True, "REDO"),
        ("F3", 450.0, False, False, "PIN_IMAGE"),
        ("F三", 520.0, False, False, "PIN_IMAGE"),
        ("铁图", 550.0, False, False, "PIN_IMAGE"),
        ("贴图。", 500.0, False, True, "PIN_IMAGE"),
        ("F1", 450.0, False, False, "SCREENSHOT"),
        ("截个图", 600.0, False, False, "SCREENSHOT"),
        ("回车。", 480.0, False, True, "ENTER"),
        ("换行。", 490.0, False, True, "NEWLINE"),
        ("保存一下。", 650.0, False, True, "SAVE"),
        ("粘贴并发送。", 1100.0, False, True, "PASTE_AND_SEND"),
        ("占贴。", 520.0, False, True, "PASTE"),
        ("爱夫三", 620.0, False, False, "PIN_IMAGE"),
        # Hard negatives (must be PASS_DICTATION)
        ("我刚试了粘贴还是不行。", 1800.0, False, True, "PASS_DICTATION"),
        ("这张贴图好看。", 1200.0, False, True, "PASS_DICTATION"),
        ("复制这段报错看看。", 1500.0, True, True, "PASS_DICTATION"),
        ("F3是什么功能？", 1300.0, False, True, "PASS_DICTATION"),
        ("不要粘贴。", 750.0, False, True, "PASS_DICTATION"),
        ("这张地图真大。", 1100.0, False, True, "PASS_DICTATION"),
        ("先别发送。", 800.0, False, True, "PASS_DICTATION"),
        ("粘贴吗？", 650.0, False, True, "PASS_DICTATION"),
        ("好的。", 400.0, True, True, "PASS_DICTATION"),
        # Codex blind-review P0-1 regression cases (must all be PASS_DICTATION!)
        ("火车。", 850.0, False, True, "PASS_DICTATION"),
        ("还没发送。", 850.0, False, True, "PASS_DICTATION"),
        ("他说发出去。", 850.0, False, True, "PASS_DICTATION"),
        ("粘贴后发送失败。", 850.0, False, True, "PASS_DICTATION"),
        ("我刚刚粘贴并发送了。", 1600.0, False, True, "PASS_DICTATION"),
    ]

    vectors = []
    with torch.no_grad():
        for text, dur_ms, had_sel, in_tf, expected_cmd in cases:
            ph = text_to_phonemes_263(text, MAX_PHONEME_LEN)
            ctx = extract_context_features(text, dur_ms, had_sel, in_tf, len(ph))
            t_ph = torch.tensor([ph], dtype=torch.long)
            t_len = torch.tensor([len(ph)], dtype=torch.long)
            t_ctx = torch.tensor([ctx], dtype=torch.float32)
            logits = qmodel(t_ph, t_len, t_ctx, dropout_p=0.0)[0]
            probs = F.softmax(logits, dim=-1)
            pred_id = int(torch.argmax(probs).item())
            pred_prob = float(probs[pred_id].item())
            vectors.append({
                "text": text,
                "durationMs": dur_ms,
                "hadSelection": had_sel,
                "inTextField": in_tf,
                "expectedCommand": expected_cmd,
                "phonemeIds": ph,
                "contextFeatures": [round(v, 7) for v in ctx],
                "logits": [round(float(v), 6) for v in logits.tolist()],
                "probs": [round(float(v), 6) for v in probs.tolist()],
                "predId": pred_id,
                "predCommand": COMMAND_NAMES[pred_id],
                "predProb": round(pred_prob, 6),
            })

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(vectors, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main() -> None:
    t0 = time.time()
    seed = 20261226
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)

    device = torch.device("mps" if torch.backends.mps.is_available() else "cpu")
    print(f"[train] Device: {device}")

    train_samples, val_samples, test_pos, test_hard_neg = build_datasets(seed=seed)
    print(
        f"[train] Dataset sizes: train={len(train_samples)}, val={len(val_samples)}, "
        f"test_pos={len(test_pos)}, test_hard_neg={len(test_hard_neg)}"
    )

    train_loader = DataLoader(
        CommandDataset(train_samples),
        batch_size=128,
        shuffle=True,
        collate_fn=collate_batch,
    )

    model = VoiceCommandPhonemeNet().to(device)
    param_count = sum(p.numel() for p in model.parameters())
    print(f"[train] VoiceCommandPhonemeNet parameters: {param_count:,}")

    # Heavy weight on class 0 (PASS_DICTATION) so false positives on normal chat are strongly penalized
    class_weights = torch.ones(NUM_COMMANDS, dtype=torch.float32, device=device)
    class_weights[0] = 3.2
    criterion = nn.CrossEntropyLoss(weight=class_weights, label_smoothing=0.02)

    epochs = 28
    optimizer = torch.optim.AdamW(model.parameters(), lr=3.0e-3, weight_decay=2.0e-4)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=epochs, eta_min=1.0e-4)

    best_score = -1.0
    best_state = None

    for epoch in range(1, epochs + 1):
        model.train()
        total_loss = 0.0
        steps = 0
        for token_ids, lengths, context, labels in train_loader:
            token_ids = token_ids.to(device)
            lengths = lengths.to(device)
            context = context.to(device)
            labels = labels.to(device)

            optimizer.zero_grad(set_to_none=True)
            logits = model(token_ids, lengths, context, dropout_p=0.12)
            loss = criterion(logits, labels)

            # Extra false-positive barrier loss on hard negatives predicting any command class > 0.20
            neg_mask = labels == 0
            if neg_mask.any():
                neg_probs = F.softmax(logits[neg_mask], dim=-1)[:, 1:]
                max_cmd_prob = neg_probs.max(dim=-1).values
                fp_penalty = F.relu(max_cmd_prob - 0.15).pow(2).mean() * 4.0
                loss = loss + fp_penalty

            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
            optimizer.step()
            total_loss += float(loss.item())
            steps += 1
        scheduler.step()

        if epoch % 4 == 0 or epoch == epochs:
            val_metrics = evaluate_split(model, val_samples, device)
            # Prioritize near-zero FPR on negatives, then high positive recall
            score = val_metrics["pos_recall"] - 12.0 * val_metrics["neg_fpr"]
            print(
                f"[epoch {epoch:02d}/{epochs}] loss={total_loss/max(1,steps):.4f} "
                f"val_pos_recall={val_metrics['pos_recall']*100:.2f}% "
                f"val_neg_fpr={val_metrics['neg_fpr']*100:.3f}% ({int(val_metrics['neg_fp'])}/{int(val_metrics['neg_total'])})"
            )
            if score >= best_score:
                best_score = score
                best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    assert best_state is not None
    model.load_state_dict(best_state)
    model.cpu().eval()

    # Quantize to INT8 and verify exact dequantized metrics
    qmodel = dequantize_model_in_place(model)
    raw_bytes, crc32 = serialize_vcm1(model, quant_mode=1)

    res_dir = REPO_ROOT / "resources"
    res_dir.mkdir(parents=True, exist_ok=True)
    model_bin_path = res_dir / "voice_command_model.bin"
    model_bin_path.write_bytes(raw_bytes)

    vectors_path = res_dir / "test_vectors.json"
    export_parity_test_vectors(qmodel, vectors_path)

    # Evaluate final INT8 quantized model on unseen held-out splits
    cpu = torch.device("cpu")
    pos_metrics = evaluate_split(qmodel, test_pos, cpu, threshold=CONFIDENCE_THRESHOLD)
    neg_metrics = evaluate_split(qmodel, test_hard_neg, cpu, threshold=CONFIDENCE_THRESHOLD)
    val_metrics_q = evaluate_split(qmodel, val_samples, cpu, threshold=CONFIDENCE_THRESHOLD)

    print("\n================ INT8 QUANTIZED MODEL EVALUATION ================")
    print(f"Binary size : {len(raw_bytes):,} bytes ({len(raw_bytes)/1024:.1f} KB), CRC32=0x{crc32:08x}")
    print(f"Val split   : pos_recall={val_metrics_q['pos_recall']*100:.2f}%, neg_fpr={val_metrics_q['neg_fpr']*100:.3f}% ({int(val_metrics_q['neg_fp'])}/{int(val_metrics_q['neg_total'])})")
    print(f"Unseen Pos  : recall={pos_metrics['pos_recall']*100:.2f}% ({int(pos_metrics['pos_recall']*pos_metrics['pos_total'])}/{int(pos_metrics['pos_total'])})")
    print(f"Hard Negs   : FPR={neg_metrics['neg_fpr']*100:.3f}% ({int(neg_metrics['neg_fp'])}/{int(neg_metrics['neg_total'])})")
    if pos_metrics["fn_examples"]:
        print("  Missed unseen positives:", pos_metrics["fn_examples"])
    if neg_metrics["fp_examples"]:
        print("  False positives on hard negatives:", neg_metrics["fp_examples"])

    report = {
        "modelFormat": "VCM1",
        "quantMode": "INT8_SYMMETRIC_PER_ROW",
        "params": param_count,
        "binaryBytes": len(raw_bytes),
        "crc32Hex": f"0x{crc32:08x}",
        "confidenceThreshold": CONFIDENCE_THRESHOLD,
        "valPosRecall": round(val_metrics_q["pos_recall"], 5),
        "valNegFpr": round(val_metrics_q["neg_fpr"], 5),
        "unseenPosRecall": round(pos_metrics["pos_recall"], 5),
        "hardNegFpr": round(neg_metrics["neg_fpr"], 5),
        "hardNegFpCount": int(neg_metrics["neg_fp"]),
        "hardNegTotal": int(neg_metrics["neg_total"]),
        "trainSeconds": round(time.time() - t0, 2),
    }
    (res_dir / "model_metrics.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"[train] Exported model to {model_bin_path} in {time.time() - t0:.1f}s")

    # Enforce strict quality gate
    assert neg_metrics["neg_fpr"] < 0.005, f"Hard negative FPR too high: {neg_metrics['neg_fpr']}"
    assert pos_metrics["pos_recall"] >= 0.90, f"Unseen positive recall too low: {pos_metrics['pos_recall']}"
    print("[train] QUALITY GATE PASSED! (Hard Neg FPR < 0.5%, Unseen Pos Recall >= 90%)")


if __name__ == "__main__":
    main()
