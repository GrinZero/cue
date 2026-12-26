"""
Exports `VoiceCommandPhonemeNet` + packed 20,902-entry CJK G2P table into compact `VCM1` binary format
with IEEE CRC32 integrity verification.

Binary layout (Little-Endian):
  Header (32 bytes):
    [0..4]   magic = b"VCM1"
    [4..6]   version = 1 (u16)
    [6..8]   quant_mode (u16: 0=FP32, 1=INT8 symmetric per-row)
    [8..10]  vocab_size = 263 (u16)
    [10..12] d_model = 64 (u16)
    [12]     num_ds_blocks = 3 (u8)
    [13]     num_gru_layers = 2 (u8)
    [14]     ctx_dim = 8 (u8)
    [15]     ctx_hidden = 16 (u8)
    [16]     num_commands = 13 (u8)
    [17..20] reserved (3 bytes = 0)
    [20..24] cjk_table_count = 20902 (u32)
    [24..28] payload_len (u32)  -- bytes following the 32-byte header
    [28..32] crc32 (u32)        -- IEEE CRC32 over header[0..28] + payload
  Payload:
    1. cjk_table: cjk_table_count * uint16 (little-endian)
    2. token_emb.weight [263, 64] (quant)
    3. emb_ln.weight [64] (f32), emb_ln.bias [64] (f32)
    4. For each DS block (0..3):
         dw_conv.weight [64, 3] (quant), dw_conv.bias [64] (f32)
         ln.weight [64] (f32), ln.bias [64] (f32)
         pw_conv.weight [64, 64] (quant), pw_conv.bias [64] (f32)
    5. For each GRU layer (0..2):
         weight_ih [192, 64] (quant), bias_ih [192] (f32)
         weight_hh [192, 64] (quant), bias_hh [192] (f32)
    6. ctx_proj.weight [16, 8] (quant), ctx_proj.bias [16] (f32)
    7. fusion_fc.weight [64, 80] (quant), fusion_fc.bias [64] (f32)
    8. fusion_ln.weight [64] (f32), fusion_ln.bias [64] (f32)
    9. head_cmd.weight [13, 64] (quant), head_cmd.bias [13] (f32)
"""

from __future__ import annotations

import struct
import zlib
from typing import Tuple

import numpy as np
import torch

from model import CTX_HIDDEN, D_MODEL, DILATIONS, NUM_GRU_LAYERS, VoiceCommandPhonemeNet
from vocab_263 import CJK_COUNT, CONTEXT_DIM, NUM_COMMANDS, VOCAB_SIZE, build_cjk_packed_table

VCM_MAGIC = b"VCM1"
VCM_VERSION = 1
VCM_HEADER_SIZE = 32


def _write_f32_vec(buf: bytearray, arr: np.ndarray) -> None:
    buf.extend(np.asarray(arr, dtype="<f4").ravel().tobytes())


def _quantize_matrix_int8(mat_2d: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    arr = np.asarray(mat_2d, dtype=np.float32)
    assert arr.ndim == 2
    max_abs = np.max(np.abs(arr), axis=1)
    scales = np.where(max_abs > 1e-12, max_abs / 127.0, 1.0).astype(np.float32)
    q = np.clip(np.rint(arr / scales[:, None]), -127.0, 127.0).astype(np.int8)
    return scales, q


def _write_quant_matrix(buf: bytearray, mat_2d: np.ndarray, quant_mode: int) -> None:
    arr = np.asarray(mat_2d, dtype=np.float32)
    assert arr.ndim == 2
    if quant_mode == 0:
        buf.extend(arr.astype("<f4").ravel().tobytes())
    elif quant_mode == 1:
        scales, q = _quantize_matrix_int8(arr)
        buf.extend(scales.astype("<f4").tobytes())
        buf.extend(q.ravel().tobytes())
    else:
        raise ValueError(f"Unsupported quant_mode={quant_mode}")


def dequantize_model_in_place(model: VoiceCommandPhonemeNet) -> VoiceCommandPhonemeNet:
    """Applies exact INT8 round-trip to a copy of the model so PyTorch outputs match Swift INT8 bit-for-bit."""
    import copy

    qmodel = copy.deepcopy(model).cpu().eval()
    sd = qmodel.state_dict()
    quant_keys = [
        "token_emb.weight",
        "ctx_proj.weight",
        "fusion_fc.weight",
        "head_cmd.weight",
    ]
    for i in range(len(DILATIONS)):
        quant_keys.append(f"ds_blocks.{i}.dw_conv.weight")
        quant_keys.append(f"ds_blocks.{i}.pw_conv.weight")
    for l in range(NUM_GRU_LAYERS):
        quant_keys.append(f"gru.weight_ih_l{l}")
        quant_keys.append(f"gru.weight_hh_l{l}")

    for k in quant_keys:
        t = sd[k].detach().cpu().float().numpy()
        orig_shape = t.shape
        mat = t.reshape(orig_shape[0], -1)
        scales, q = _quantize_matrix_int8(mat)
        deq = (q.astype(np.float32) * scales[:, None]).reshape(orig_shape)
        sd[k] = torch.from_numpy(deq)
    qmodel.load_state_dict(sd)
    return qmodel


def serialize_vcm1(model: VoiceCommandPhonemeNet, quant_mode: int = 1) -> Tuple[bytes, int]:
    sd = {k: v.detach().cpu().float().numpy() for k, v in model.state_dict().items()}
    payload = bytearray()

    # 1. CJK G2P packed UInt16 table
    cjk_table = build_cjk_packed_table()
    assert len(cjk_table) == CJK_COUNT
    payload.extend(np.asarray(cjk_table, dtype="<u2").tobytes())

    # 2. Token embedding + LayerNorm
    _write_quant_matrix(payload, sd["token_emb.weight"], quant_mode)  # [263, 64]
    _write_f32_vec(payload, sd["emb_ln.weight"])
    _write_f32_vec(payload, sd["emb_ln.bias"])

    # 3. 3x Causal DS-Conv blocks
    for i in range(len(DILATIONS)):
        p = f"ds_blocks.{i}"
        _write_quant_matrix(payload, sd[f"{p}.dw_conv.weight"].reshape(D_MODEL, 3), quant_mode)
        _write_f32_vec(payload, sd[f"{p}.dw_conv.bias"])
        _write_f32_vec(payload, sd[f"{p}.ln.weight"])
        _write_f32_vec(payload, sd[f"{p}.ln.bias"])
        _write_quant_matrix(payload, sd[f"{p}.pw_conv.weight"].reshape(D_MODEL, D_MODEL), quant_mode)
        _write_f32_vec(payload, sd[f"{p}.pw_conv.bias"])

    # 4. 2x UniGRU layers
    for layer in range(NUM_GRU_LAYERS):
        _write_quant_matrix(payload, sd[f"gru.weight_ih_l{layer}"], quant_mode)
        _write_f32_vec(payload, sd[f"gru.bias_ih_l{layer}"])
        _write_quant_matrix(payload, sd[f"gru.weight_hh_l{layer}"], quant_mode)
        _write_f32_vec(payload, sd[f"gru.bias_hh_l{layer}"])

    # 5. Context projection + Fusion + Head
    _write_quant_matrix(payload, sd["ctx_proj.weight"], quant_mode)
    _write_f32_vec(payload, sd["ctx_proj.bias"])
    _write_quant_matrix(payload, sd["fusion_fc.weight"], quant_mode)
    _write_f32_vec(payload, sd["fusion_fc.bias"])
    _write_f32_vec(payload, sd["fusion_ln.weight"])
    _write_f32_vec(payload, sd["fusion_ln.bias"])
    _write_quant_matrix(payload, sd["head_cmd.weight"], quant_mode)
    _write_f32_vec(payload, sd["head_cmd.bias"])

    payload_len = len(payload)
    header_no_crc = struct.pack(
        "<4sHHHHBBBBBBBBII",
        VCM_MAGIC,
        VCM_VERSION,
        quant_mode,
        VOCAB_SIZE,
        D_MODEL,
        len(DILATIONS),
        NUM_GRU_LAYERS,
        CONTEXT_DIM,
        CTX_HIDDEN,
        NUM_COMMANDS,
        0, 0, 0,
        CJK_COUNT,
        payload_len,
    )
    assert len(header_no_crc) == 28
    crc = zlib.crc32(header_no_crc)
    crc = zlib.crc32(payload, crc) & 0xFFFFFFFF

    full = header_no_crc + struct.pack("<I", crc) + bytes(payload)
    assert len(full) == VCM_HEADER_SIZE + payload_len
    return full, crc
