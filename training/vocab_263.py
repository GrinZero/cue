"""
263-token tone-marked Mandarin + English ARPAbet phoneme vocabulary and deterministic G2P.

Design goal:
- Python training and Swift runtime share the EXACT same 263-token vocabulary,
  20,902-entry CJK U+4E00..U+9FA5 lookup table (packed UInt16), polyphone overrides,
  English word/letter ARPAbet dictionary, and digit-to-Mandarin mapping.
- Guarantees 100% bit-for-bit identical phoneme token IDs between PyTorch training
  and pure-Swift on-device inference.
"""

from __future__ import annotations

from typing import Dict, List, Optional, Tuple

from pypinyin import Style, pinyin

PHONEME_VOCAB_263: List[str] = [
    "<blk>", "<sos/eos>", "<unk>",
    "AA0", "AA1", "AA2", "AE0", "AE1", "AE2", "AH0", "AH1", "AH2",
    "AO0", "AO1", "AO2", "AW0", "AW1", "AW2", "AY0", "AY1", "AY2",
    "B", "CH", "D", "DH", "EH0", "EH1", "EH2", "ER0", "ER1", "ER2",
    "EY0", "EY1", "EY2", "F", "G", "HH", "IH0", "IH1", "IH2",
    "IY0", "IY1", "IY2", "JH", "K", "L", "M", "N", "NG",
    "OW0", "OW1", "OW2", "OY0", "OY1", "OY2", "P", "R", "S", "SH",
    "T", "TH", "UH0", "UH1", "UH2", "UW0", "UW1", "UW2", "V", "W", "Y", "Z", "ZH",
    "a", "ai", "an", "ang", "ao", "b", "c", "ch", "d", "e", "ei", "en", "eng", "er",
    "f", "g", "h", "hm", "i", "ia", "ian", "iang", "iao", "ie", "in", "ing", "iu",
    "ià", "iàn", "iàng", "iào", "iá", "ián", "iáng", "iáo", "iè", "ié", "iòng", "ióng",
    "iù", "iú", "iā", "iān", "iāng", "iāo", "iē", "iě", "iōng", "iū", "iǎ", "iǎn",
    "iǎng", "iǎo", "iǒng", "iǔ", "j", "k", "l", "m", "n", "o", "ong", "ou", "p", "q",
    "r", "s", "sh", "t", "u", "ua", "uai", "uan", "uang", "ue", "ui", "un", "uo",
    "uà", "uài", "uàn", "uàng", "uá", "uái", "uán", "uáng", "uè", "ué", "uì", "uí",
    "uò", "uó", "uā", "uāi", "uān", "uāng", "uē", "uě", "uī", "uō", "uǎ", "uǎi",
    "uǎn", "uǎng", "uǐ", "uǒ", "w", "x", "y", "z", "zh",
    "à", "ài", "àn", "àng", "ào", "á", "ái", "án", "áng", "áo",
    "è", "èi", "èn", "èng", "èr", "é", "éi", "én", "éng", "ér",
    "ì", "ìn", "ìng", "í", "ín", "íng",
    "ò", "òng", "òu", "ó", "óng", "óu",
    "ù", "ùn", "ú", "ún", "üè", "üě",
    "ā", "āi", "ān", "āng", "āo",
    "ē", "ēi", "ēn", "ēng", "ě", "ěi", "ěn", "ěng", "ěr",
    "ī", "īn", "īng", "ń", "ň", "ō", "ōng", "ōu", "ū", "ūn",
    "ǎ", "ǎi", "ǎn", "ǎng", "ǎo", "ǐ", "ǐn", "ǐng", "ǒ", "ǒng", "ǒu", "ǔ", "ǔn",
    "ǘ", "ǚ", "ǜ", "ǹ", "ḿ",
]

assert len(PHONEME_VOCAB_263) == 263
VOCAB_SIZE = 263
VOCAB_TO_ID: Dict[str, int] = {sym: idx for idx, sym in enumerate(PHONEME_VOCAB_263)}

BLK_ID = 0
SOS_EOS_ID = 1
UNK_ID = 2

CJK_START = 0x4E00
CJK_END = 0x9FA5
CJK_COUNT = CJK_END - CJK_START + 1  # 20,902

MANDARIN_INITIALS: List[str] = [
    "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h",
    "j", "q", "x", "zh", "ch", "sh", "r", "z", "c", "s", "y", "w",
]
INITIAL_TO_PACK_IDX: Dict[str, int] = {ini: i + 1 for i, ini in enumerate(MANDARIN_INITIALS)}
MANDARIN_INITIALS_SORTED = sorted(MANDARIN_INITIALS, key=len, reverse=True)

COMMAND_NAMES: List[str] = [
    "PASS_DICTATION",
    "PASTE",
    "COPY",
    "CUT",
    "SELECT_ALL",
    "UNDO",
    "REDO",
    "PIN_IMAGE",
    "SCREENSHOT",
    "ENTER",
    "NEWLINE",
    "SAVE",
    "PASTE_AND_SEND",
]
NUM_COMMANDS = len(COMMAND_NAMES)
assert NUM_COMMANDS == 13
COMMAND_TO_ID: Dict[str, int] = {name: i for i, name in enumerate(COMMAND_NAMES)}

CONTEXT_DIM = 8
MAX_PHONEME_LEN = 64

# Desktop-command + common English words -> ARPAbet tokens in PHONEME_VOCAB_263
# Must stay 1:1 synced with `PhonemeTokenizer.swift`.
ENGLISH_WORD_PHONEMES: Dict[str, List[str]] = {
    "paste": ["P", "EY1", "S", "T"],
    "copy": ["K", "AA1", "P", "IY0"],
    "cut": ["K", "AH1", "T"],
    "undo": ["AH0", "N", "D", "UW1"],
    "redo": ["R", "IY0", "D", "UW1"],
    "save": ["S", "EY1", "V"],
    "enter": ["EH1", "N", "T", "ER0"],
    "return": ["R", "IH0", "T", "ER1", "N"],
    "send": ["S", "EH1", "N", "D"],
    "select": ["S", "AH0", "L", "EH1", "K", "T"],
    "all": ["AO1", "L"],
    "screenshot": ["S", "K", "R", "IY1", "N", "SH", "AA2", "T"],
    "screen": ["S", "K", "R", "IY1", "N"],
    "shot": ["SH", "AA1", "T"],
    "pin": ["P", "IH1", "N"],
    "image": ["IH1", "M", "IH0", "JH"],
    "newline": ["N", "UW1", "L", "AY2", "N"],
    "line": ["L", "AY1", "N"],
    "one": ["W", "AH1", "N"],
    "two": ["T", "UW1"],
    "three": ["TH", "R", "IY1"],
    "cmd": ["K", "AH0", "M", "AE1", "N", "D"],
    "command": ["K", "AH0", "M", "AE1", "N", "D"],
    "ctrl": ["K", "AH0", "N", "T", "R", "OW1", "L"],
    "shift": ["SH", "IH1", "F", "T"],
    "delete": ["D", "IH0", "L", "IY1", "T"],
    "backspace": ["B", "AE1", "K", "S", "P", "EY2", "S"],
    "escape": ["IH0", "S", "K", "EY1", "P"],
    "esc": ["EH1", "S", "K"],
    "ok": ["OW2", "K", "EY1"],
    "cancel": ["K", "AE1", "N", "S", "AH0", "L"],
    "stop": ["S", "T", "AA1", "P"],
    "please": ["P", "L", "IY1", "Z"],
    "it": ["IH1", "T"],
    "this": ["DH", "IH1", "S"],
    "that": ["DH", "AE1", "T"],
    "and": ["AE1", "N", "D"],
    "code": ["K", "OW1", "D"],
    "text": ["T", "EH1", "K", "S", "T"],
    "error": ["EH1", "R", "ER0"],
    "bug": ["B", "AH1", "G"],
    "file": ["F", "AY1", "L"],
    "app": ["AE1", "P"],
    "mac": ["M", "AE1", "K"],
    "orca": ["AO1", "R", "K", "AH0"],
}

ENGLISH_LETTER_PHONEMES: Dict[str, List[str]] = {
    "a": ["EY1"], "b": ["B", "IY1"], "c": ["S", "IY1"], "d": ["D", "IY1"],
    "e": ["IY1"], "f": ["EH1", "F"], "g": ["JH", "IY1"], "h": ["EY1", "CH"],
    "i": ["AY1"], "j": ["JH", "EY1"], "k": ["K", "EY1"], "l": ["EH1", "L"],
    "m": ["EH1", "M"], "n": ["EH1", "N"], "o": ["OW1"], "p": ["P", "IY1"],
    "q": ["K", "Y", "UW1"], "r": ["AA1", "R"], "s": ["EH1", "S"], "t": ["T", "IY1"],
    "u": ["Y", "UW1"], "v": ["V", "IY1"], "w": ["D", "AH1", "B", "AH0", "L", "Y", "UW0"],
    "x": ["EH1", "K", "S"], "y": ["W", "AY1"], "z": ["Z", "IY1"],
}

DIGIT_TO_SYLLABLE: Dict[str, Tuple[Optional[str], str]] = {
    "0": ("l", "íng"),
    "1": ("y", "ī"),
    "2": (None, "èr"),
    "3": ("s", "ān"),
    "4": ("s", "ì"),
    "5": ("w", "ǔ"),
    "6": ("l", "iù"),
    "7": ("q", "ī"),
    "8": ("b", "ā"),
    "9": ("j", "iǔ"),
}

TONE_STRIP_TABLE = str.maketrans({
    "ā": "a", "á": "a", "ǎ": "a", "à": "a",
    "ē": "e", "é": "e", "ě": "e", "è": "e",
    "ī": "i", "í": "i", "ǐ": "i", "ì": "i",
    "ō": "o", "ó": "o", "ǒ": "o", "ò": "o",
    "ū": "u", "ú": "u", "ǔ": "u", "ù": "u",
    "ǖ": "u", "ǘ": "u", "ǚ": "u", "ǜ": "u", "ü": "u",
    "ń": "n", "ň": "n", "ǹ": "n", "ḿ": "m",
})


def split_pinyin_to_tokens(syl: str) -> Optional[Tuple[Optional[str], str]]:
    s = syl.strip().lower().replace("ɡ", "g")
    if not s:
        return None
    if s in VOCAB_TO_ID and s not in INITIAL_TO_PACK_IDX:
        return (None, s)

    ini: Optional[str] = None
    fin = s
    for cand in MANDARIN_INITIALS_SORTED:
        if s.startswith(cand) and len(s) > len(cand):
            ini = cand
            fin = s[len(cand):]
            break

    fin_fixes = {
        "ǖ": "ū", "ü": "u", "üē": "uē", "üé": "ué", "üe": "ue",
        "üān": "uān", "üán": "uán", "üǎn": "uǎn", "üàn": "uàn", "üan": "uan",
        "üēn": "ūn", "üén": "ún", "üěn": "ǔn", "üèn": "ùn",
        "iǒu": "iǔ", "iōu": "iū", "ióu": "iú", "iòu": "iù",
        "uēi": "uī", "uéi": "uí", "uěi": "uǐ", "uèi": "uì",
        "uēn": "ūn", "uén": "ún", "uěn": "ǔn", "uèn": "ùn",
        "wēng": "ēng", "wéng": "éng", "wěng": "ěng", "wèng": "èng",
        "uēng": "ēng", "uéng": "éng", "uěng": "ěng", "uèng": "èng", "ueng": "eng",
        "io": "o", "iō": "ō", "ió": "ó", "iǒ": "ǒ", "iò": "ò",
        "ê": "e", "ế": "é", "ề": "è", "ê̄": "ē", "ê̌": "ě",
        "m̄": "m", "m̀": "m", "n̄": "n",
    }
    if fin in fin_fixes:
        fin = fin_fixes[fin]

    if fin in VOCAB_TO_ID and fin not in INITIAL_TO_PACK_IDX:
        return (ini, fin)

    stripped = fin.translate(TONE_STRIP_TABLE)
    if stripped in VOCAB_TO_ID and stripped not in INITIAL_TO_PACK_IDX:
        return (ini, stripped)

    if stripped == "ng":
        return (None, "eng")
    if stripped in ("m", "n"):
        return (None, "en")
    if stripped == "hng":
        return ("h", "eng")
    if stripped == "hm":
        return (None, "hm")
    return None


def cjk_char_to_tokens(ch: str) -> Optional[Tuple[Optional[str], str]]:
    res = pinyin(ch, style=Style.TONE, heteronym=False, errors="ignore")
    if not res or not res[0]:
        return None
    return split_pinyin_to_tokens(res[0][0])


def polyphone_override(ch: str, prev_ch: Optional[str], next_ch: Optional[str]) -> Optional[Tuple[Optional[str], str]]:
    """Domain-aware polyphone rules. Must stay 1:1 synced with `PhonemeTokenizer.swift`."""
    if ch == "粘":
        return ("zh", "ān")
    if ch == "行":
        if prev_ch in {"换", "起", "一", "下", "空", "新", "整", "首", "尾", "多", "单", "个", "每", "这", "那"}:
            return ("h", "áng")
        return ("x", "íng")
    if ch == "重":
        if next_ch in {"新", "启", "置", "复", "播", "做", "写", "试", "来", "命"}:
            return ("ch", "óng")
        return ("zh", "òng")
    if ch == "切":
        return ("q", "iē")
    if ch == "长":
        if (next_ch in {"度", "期", "按", "时"}) or (prev_ch in {"波", "时"}):
            return ("ch", "áng")
        return ("zh", "ǎng")
    if ch == "调":
        if next_ch in {"高", "低", "大", "小", "到", "节", "整", "成", "为", "一", "试"}:
            return ("t", "iáo")
        return ("d", "iào")
    if ch == "不":
        if next_ch in {"要", "用", "对", "是", "会", "够", "动", "看", "放", "算", "必", "去", "让", "错"}:
            return ("b", "ú")
        return ("b", "ù")
    if ch == "还":
        if next_ch in {"是", "有", "要", "没", "在", "能", "不", "行"}:
            return ("h", "ái")
        return ("h", "uán")
    if ch == "的":
        return ("d", "e")
    if ch == "了":
        return ("l", "e")
    if ch == "吗":
        return ("m", "a")
    if ch == "呢":
        return ("n", "e")
    if ch == "吧":
        return ("b", "a")
    if ch == "啊":
        return (None, "a")
    if ch == "么":
        return ("m", "e")
    if ch == "把":
        return ("b", "ǎ")
    if ch == "给":
        return ("g", "ěi")
    if ch == "别":
        return ("b", "ié")
    if ch == "没":
        return ("m", "éi")
    if ch == "和":
        return ("h", "é")
    if ch == "着":
        return ("zh", "e")
    if ch == "都":
        return ("d", "ōu")
    if ch == "得":
        return ("d", "e")
    if ch == "发":
        return ("f", "ā")
    if ch == "钉":
        return ("d", "īng")
    return None


_CJK_TABLE_PACKED: Optional[List[int]] = None


def pack_pair(pair: Optional[Tuple[Optional[str], str]]) -> int:
    if pair is None:
        return 0
    ini, fin = pair
    ini_idx = INITIAL_TO_PACK_IDX[ini] if ini is not None else 0
    fin_id = VOCAB_TO_ID[fin]
    assert 0 <= ini_idx <= 23 and 0 < fin_id < VOCAB_SIZE
    return (ini_idx << 9) | fin_id


def unpack_pair_to_ids(packed: int) -> List[int]:
    if packed == 0:
        return []
    ini_idx = (packed >> 9) & 0x1F
    fin_id = packed & 0x1FF
    out: List[int] = []
    if ini_idx > 0:
        ini_sym = MANDARIN_INITIALS[ini_idx - 1]
        out.append(VOCAB_TO_ID[ini_sym])
    if 0 < fin_id < VOCAB_SIZE:
        out.append(fin_id)
    return out


def build_cjk_packed_table() -> List[int]:
    global _CJK_TABLE_PACKED
    if _CJK_TABLE_PACKED is None:
        table: List[int] = [0] * CJK_COUNT
        for idx in range(CJK_COUNT):
            ch = chr(CJK_START + idx)
            pair = cjk_char_to_tokens(ch)
            table[idx] = pack_pair(pair)
        _CJK_TABLE_PACKED = table
    return _CJK_TABLE_PACKED


def text_to_phonemes_263(text: str, max_len: int = MAX_PHONEME_LEN) -> List[int]:
    """Deterministic text -> 263-vocab phoneme ID sequence matching Swift bit-for-bit."""
    cjk_table = build_cjk_packed_table()
    chars = list(text)
    n = len(chars)
    out: List[int] = []
    i = 0
    while i < n and len(out) < max_len:
        ch = chars[i]
        # ASCII alphabetic word
        if ch.isascii() and ch.isalpha():
            start = i
            while i < n and chars[i].isascii() and chars[i].isalpha():
                i += 1
            word = "".join(chars[start:i]).lower()
            syms = ENGLISH_WORD_PHONEMES.get(word)
            if syms is None:
                syms = []
                for c in word:
                    syms.extend(ENGLISH_LETTER_PHONEMES.get(c, ["<unk>"]))
            for s in syms:
                out.append(VOCAB_TO_ID.get(s, UNK_ID))
                if len(out) >= max_len:
                    break
            continue

        # ASCII digit -> Mandarin digit syllable
        if ch.isascii() and ch.isdigit():
            ini, fin = DIGIT_TO_SYLLABLE[ch]
            if ini is not None and len(out) < max_len:
                out.append(VOCAB_TO_ID[ini])
            if len(out) < max_len:
                out.append(VOCAB_TO_ID[fin])
            i += 1
            continue

        # CJK Unified Ideograph
        cp = ord(ch)
        if CJK_START <= cp <= CJK_END:
            prev_ch = chars[i - 1] if i > 0 else None
            next_ch = chars[i + 1] if i + 1 < n else None
            ov = polyphone_override(ch, prev_ch, next_ch)
            if ov is not None:
                ini, fin = ov
                if ini is not None and len(out) < max_len:
                    out.append(VOCAB_TO_ID[ini])
                if len(out) < max_len:
                    out.append(VOCAB_TO_ID[fin])
            else:
                packed = cjk_table[cp - CJK_START]
                for tid in unpack_pair_to_ids(packed):
                    if len(out) < max_len:
                        out.append(tid)
            i += 1
            continue

        if ch == "〇":
            if len(out) < max_len:
                out.append(VOCAB_TO_ID["l"])
            if len(out) < max_len:
                out.append(VOCAB_TO_ID["íng"])
        i += 1

    if not out:
        out.append(UNK_ID)
    return out[:max_len]


def extract_context_features(
    text: str,
    duration_ms: float,
    had_selection: bool,
    in_text_field: bool,
    phoneme_len: int,
) -> List[float]:
    """
    8-dim continuous context feature vector matching Swift `PhonemeTokenizer.extractContextFeatures` bit-for-bit.
    """
    import math

    stripped = text.strip()
    # Strip trailing standard sentence-ending punctuation for clean length measurement
    core = stripped.rstrip("。！？.!? \t\r\n")
    char_len = len(core)

    dur_sec = max(0.0, min(float(duration_ms), 15000.0)) / 1000.0
    log_dur = math.log1p(dur_sec) / math.log1p(15.0)
    had_sel_f = 1.0 if had_selection else 0.0
    norm_char_len = min(float(char_len), 30.0) / 30.0
    norm_ph_len = min(float(phoneme_len), float(MAX_PHONEME_LEN)) / float(MAX_PHONEME_LEN)
    has_q = 1.0 if ("?" in stripped or "？" in stripped) else 0.0
    has_quote = 1.0 if any(q in stripped for q in ('"', "'", "“", "”", "「", "」", "`", "《", "》")) else 0.0
    has_inner_punct = 1.0 if any(p in core for p in ("，", ",", "：", ":", "；", ";", "、", "。")) else 0.0
    in_tf_f = 1.0 if in_text_field else 0.0

    return [
        log_dur,
        had_sel_f,
        norm_char_len,
        norm_ph_len,
        has_q,
        has_quote,
        has_inner_punct,
        in_tf_f,
    ]


# Tone-jitter table for homophone / ASR-drift data augmentation during training
_TONELESS_GROUPS: Optional[Dict[str, List[int]]] = None


def get_toneless_group(token_id: int) -> List[int]:
    """Returns all token IDs sharing the same base Mandarin final ignoring tone."""
    global _TONELESS_GROUPS
    if _TONELESS_GROUPS is None:
        groups: Dict[str, List[int]] = {}
        for idx, sym in enumerate(PHONEME_VOCAB_263):
            if idx < 3 or sym[0].isupper() or sym in INITIAL_TO_PACK_IDX:
                continue
            base = sym.translate(TONE_STRIP_TABLE)
            groups.setdefault(base, []).append(idx)
        _TONELESS_GROUPS = groups
    sym = PHONEME_VOCAB_263[token_id]
    if token_id < 3 or sym[0].isupper() or sym in INITIAL_TO_PACK_IDX:
        return [token_id]
    return _TONELESS_GROUPS.get(sym.translate(TONE_STRIP_TABLE), [token_id])
