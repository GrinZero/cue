"""
PyTorch VoiceCommandPhonemeNet — Super-LOOI-inspired Phoneme Causal DS-Conv + UniGRU + Context Fusion.

Architecture:
- Token Embedding (263 -> 64) + LayerNorm(64)
- 3x Causal Dilated Depthwise-Separable Conv1d (d_model=64, k=3, dilations=[1, 2, 4])
- 2x Causal UniGRU (input=64, hidden=64)
- Context Branch: Linear(8 -> 16) + SiLU
- Fusion: Concat([last_hidden_64, ctx_16]) -> Linear(80 -> 64) + LayerNorm(64) + SiLU
- Classifier Head: Linear(64 -> 13)

Compact (~87k params, ~136 KB total with 20,902 CJK G2P table + INT8 weights) and < 0.5 ms pure-Swift CPU inference.
"""

from __future__ import annotations

import torch
import torch.nn as nn
import torch.nn.functional as F

from vocab_263 import CONTEXT_DIM, NUM_COMMANDS, VOCAB_SIZE

D_MODEL = 64
DILATIONS = (1, 2, 4)
NUM_GRU_LAYERS = 2
CTX_HIDDEN = 16


class CausalDsConvBlock(nn.Module):
    def __init__(self, d_model: int, dilation: int) -> None:
        super().__init__()
        self.dilation = dilation
        self.dw_conv = nn.Conv1d(d_model, d_model, kernel_size=3, dilation=dilation, groups=d_model)
        self.ln = nn.LayerNorm(d_model, eps=1e-5)
        self.pw_conv = nn.Conv1d(d_model, d_model, kernel_size=1)

    def forward(self, h: torch.Tensor) -> torch.Tensor:
        # h: [B, C, L]
        padded = F.pad(h, (2 * self.dilation, 0))
        x = self.dw_conv(padded)
        x = self.ln(x.transpose(1, 2)).transpose(1, 2)
        x = F.silu(x)
        x = self.pw_conv(x)
        return h + x


class VoiceCommandPhonemeNet(nn.Module):
    def __init__(self) -> None:
        super().__init__()
        self.token_emb = nn.Embedding(VOCAB_SIZE, D_MODEL)
        self.emb_ln = nn.LayerNorm(D_MODEL, eps=1e-5)
        self.ds_blocks = nn.ModuleList([CausalDsConvBlock(D_MODEL, d) for d in DILATIONS])
        self.gru = nn.GRU(D_MODEL, D_MODEL, num_layers=NUM_GRU_LAYERS, batch_first=True)

        self.ctx_proj = nn.Linear(CONTEXT_DIM, CTX_HIDDEN)
        self.fusion_fc = nn.Linear(D_MODEL + CTX_HIDDEN, D_MODEL)
        self.fusion_ln = nn.LayerNorm(D_MODEL, eps=1e-5)
        self.head_cmd = nn.Linear(D_MODEL, NUM_COMMANDS)

    def forward(
        self,
        token_ids: torch.Tensor,
        lengths: torch.Tensor,
        context: torch.Tensor,
        dropout_p: float = 0.0,
    ) -> torch.Tensor:
        """
        token_ids: [B, L] int64 in [0, 262]
        lengths:   [B] int64 in [1, L]
        context:   [B, 8] float32
        returns:   logits [B, 13]
        """
        bsz, seq_len = token_ids.shape
        x = self.emb_ln(self.token_emb(token_ids))  # [B, L, D]
        if dropout_p > 0.0 and self.training:
            x = F.dropout(x, p=dropout_p, training=True)

        x_c = x.transpose(1, 2)  # [B, D, L]
        for blk in self.ds_blocks:
            x_c = blk(x_c)
            if dropout_p > 0.0 and self.training:
                x_c = F.dropout(x_c, p=dropout_p * 0.75, training=True)

        h_seq, _ = self.gru(x_c.transpose(1, 2))  # [B, L, D]
        if dropout_p > 0.0 and self.training:
            h_seq = F.dropout(h_seq, p=dropout_p, training=True)

        clamped_len = torch.clamp(lengths, min=1, max=seq_len)
        last_idx = (clamped_len - 1).view(bsz, 1, 1).expand(bsz, 1, D_MODEL)
        h_last = h_seq.gather(1, last_idx).squeeze(1)  # [B, D]

        ctx_h = F.silu(self.ctx_proj(context))  # [B, 16]
        fused = torch.cat([h_last, ctx_h], dim=-1)  # [B, 80]
        fused = F.silu(self.fusion_ln(self.fusion_fc(fused)))  # [B, 64]
        if dropout_p > 0.0 and self.training:
            fused = F.dropout(fused, p=dropout_p, training=True)

        return self.head_cmd(fused)  # [B, 13]
