#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ncm_ref.py —— AstraNCM Dump 的独立参考实现（只用于测试 / 差分校验，不进产品包）
 
为什么要它：解码器和夹具如果出自同一份理解，错也会错得一模一样。
这个脚本与 Rust 核心互相独立，三件事：
 
  make    把任意 MP3/FLAC 包成合成 .ncm（含各种边界变体），仓库里就不必放真实歌曲
  decode  参考解码：打印各段长度、嗅探出的真实格式、解密载荷的 SHA-256
  vector  打印密钥流黄金向量，Rust 侧单测直接断言
 
依赖: pip install cryptography
 
可信度说明: make 产出的夹具已用 PyPI 上两个第三方解码器交叉验证——
  ncmdump 0.1.1      normal / cover-pad 均还原出逐包一致的音频
  ncmdump-py 1.1.6   normal 逐字节一致；cover-pad 会多出填充垃圾（它不跳封面填充，正好当反例）
合成夹具只能证明"实现与公开格式一致"，真实文件仍要用 decode 的 sha256 与产品输出比对。
 
示例:
  python ncm_ref.py make a.flac a.ncm --cover c.jpg
  python ncm_ref.py make a.flac pad.ncm --cover c.jpg --variant cover-pad --pad 4096
  python ncm_ref.py make a.mp3 dj.ncm --variant dj
  python ncm_ref.py make a.flac cut.ncm --truncate 300
  python ncm_ref.py decode a.ncm --json
  python ncm_ref.py decode real.ncm -o payload.bin      # 真实文件：与 Rust 输出比对 sha256
"""
import argparse
import base64
import hashlib
import json
import struct
import sys
from pathlib import Path
 
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
 
MAGIC = b"CTENFDAM"
CORE_KEY = bytes.fromhex("687A4852416D736F356B496E62617857")   # 解 RC4 密钥种子用
META_KEY = bytes.fromhex("2331346C6A6B5F215C5D2630553C2728")   # 解元数据用
KEY_PREFIX = b"neteasecloudmusic"            # 密钥明文固定前缀（17 字节）
META_PREFIX = b"163 key(Don't modify):"      # 元数据固定前缀（22 字节）
DEFAULT_SEED = b"AstraNCM-fixture-seed-0123456789-abcdefghijklmnopqrstuvwxyz"
 
# 防御上限：长度字段来自不可信文件，先卡上限再分配内存
MAX_KEY_LEN = 4096
MAX_META_LEN = 4 * 1024 * 1024
MAX_COVER_LEN = 64 * 1024 * 1024
 
 
class NcmError(Exception):
    def __init__(self, code, msg):
        super().__init__(f"{code}: {msg}")
        self.code = code
 
 
def _aes_ecb(key, data, encrypt):
    cipher = Cipher(algorithms.AES(key), modes.ECB())
    op = cipher.encryptor() if encrypt else cipher.decryptor()
    return op.update(data) + op.finalize()
 
 
def _pad(data):
    n = 16 - len(data) % 16
    return data + bytes([n]) * n
 
 
def _unpad(data, code):
    if not data or len(data) % 16:
        raise NcmError(code, "密文长度不是 16 的倍数")
    n = data[-1]
    if not 1 <= n <= 16 or data[-n:] != bytes([n]) * n:
        raise NcmError(code, "PKCS7 填充非法")
    return data[:-n]
 
 
def keystream(seed):
    """标准 RC4 KSA + 改造版 PRGA（不交换）=> 周期恰为 256 的密钥流。"""
    if not seed:
        raise NcmError("E_KEY_INVALID", "密钥种子为空")
    s = bytearray(range(256))
    j = 0
    for i in range(256):
        j = (j + s[i] + seed[i % len(seed)]) & 0xFF
        s[i], s[j] = s[j], s[i]
    ks = bytearray(256)
    for i in range(256):
        j = (i + 1) & 0xFF
        ks[i] = s[(s[j] + s[(s[j] + j) & 0xFF]) & 0xFF]
    return bytes(ks)
 
 
def xor_stream(data, ks, offset=0):
    """offset 是该块在音频载荷里的绝对偏移；分块/并行时必须带上它。"""
    if not data:
        return b""
    start = offset & 0xFF
    key = (ks * (len(data) // 256 + 2))[start:start + len(data)]
    return (int.from_bytes(data, "little") ^ int.from_bytes(key, "little")).to_bytes(len(data), "little")
 
 
def sniff(head):
    """只认魔数，不认扩展名、不认 meta.format。"""
    if head[:4] == b"fLaC":
        return "flac"
    if head[:3] == b"ID3" and len(head) >= 10:
        size = (head[6] & 0x7F) << 21 | (head[7] & 0x7F) << 14 | (head[8] & 0x7F) << 7 | (head[9] & 0x7F)
        end = 10 + size + (10 if head[5] & 0x10 else 0)
        if head[end:end + 4] == b"fLaC":      # 带 ID3 头的 FLAC（不规范但存在）
            return "flac"
        return "mp3"
    if len(head) >= 4 and head[0] == 0xFF and (head[1] & 0xE0) == 0xE0:
        layer, bitrate, rate = (head[1] >> 1) & 3, head[2] >> 4, (head[2] >> 2) & 3
        if layer != 0 and bitrate not in (0, 15) and rate != 3:
            return "mp3"
    return "unknown"
 
 
# ----------------------------------------------------------------------------- decode
def decode(blob):
    pos = 0
 
    def take(n, what):
        nonlocal pos
        if n < 0 or pos + n > len(blob):
            raise NcmError("E_TRUNCATED", f"读取 {what} 时文件提前结束（需要 {n} 字节，偏移 {pos}）")
        out = blob[pos:pos + n]
        pos += n
        return out
 
    def u32(what):
        return struct.unpack("<I", take(4, what))[0]
 
    if take(8, "魔数") != MAGIC:
        raise NcmError("E_NOT_NCM", "文件头不是 CTENFDAM")
    take(2, "头部保留字节")
 
    key_len = u32("密钥长度")
    if not 0 < key_len <= MAX_KEY_LEN:
        raise NcmError("E_KEY_INVALID", f"密钥长度异常: {key_len}")
    key_plain = _unpad(_aes_ecb(CORE_KEY, bytes(b ^ 0x64 for b in take(key_len, "密钥")), False), "E_KEY_INVALID")
    if not key_plain.startswith(KEY_PREFIX) or len(key_plain) == len(KEY_PREFIX):
        raise NcmError("E_KEY_INVALID", "密钥明文前缀不是 neteasecloudmusic")
    ks = keystream(key_plain[len(KEY_PREFIX):])
 
    info = {"key_len": key_len, "meta_kind": None, "meta": None, "identifier": None, "warnings": []}
 
    meta_len = u32("元数据长度")
    if meta_len > MAX_META_LEN:
        raise NcmError("E_META_INVALID", f"元数据长度异常: {meta_len}")
    info["meta_len"] = meta_len
    if meta_len:
        raw = bytes(b ^ 0x63 for b in take(meta_len, "元数据"))
        try:                                   # 元数据坏了只降级成警告，音频照样解
            if not raw.startswith(META_PREFIX):
                raise ValueError("缺少 163 key 前缀")
            plain = _unpad(_aes_ecb(META_KEY, base64.b64decode(raw[len(META_PREFIX):], validate=True), False),
                           "E_META_INVALID")
            kind, _, body = plain.partition(b":")   # 按第一个冒号切，别写死跳 6 字节
            obj = json.loads(body.decode("utf-8"))
            if kind == b"dj":
                obj = obj.get("mainMusic") or {}
            elif kind != b"music":
                raise ValueError(f"未知元数据类型 {kind!r}")
            info.update(meta_kind=kind.decode(), meta=obj, identifier=raw.decode("ascii", "replace"))
        except Exception as exc:               # noqa: BLE001
            info["warnings"].append(f"W_META_PARSE: {exc}")
 
    info["crc32_field"] = u32("CRC32")
    take(1, "封面版本字节")
    frame_len = u32("封面帧长度")
    image_len = u32("封面图片长度")
    if image_len > MAX_COVER_LEN or frame_len > MAX_COVER_LEN:
        raise NcmError("E_COVER_INVALID", f"封面长度异常: frame={frame_len} image={image_len}")
    cover = take(image_len, "封面数据")
    if frame_len > image_len:                  # 关键边界：封面帧可以比图片大，剩余是填充
        take(frame_len - image_len, "封面填充")
    elif frame_len < image_len:
        info["warnings"].append("W_COVER_FRAME: 封面帧长度小于图片长度，按图片长度处理")
 
    audio_offset = pos
    audio = xor_stream(blob[pos:], ks)
    fmt = sniff(audio[:64 * 1024])
    meta_fmt = (info["meta"] or {}).get("format")
    if not audio:
        raise NcmError("E_TRUNCATED", "没有音频数据")
    if fmt == "unknown":
        raise NcmError("E_UNKNOWN_AUDIO", "解密结果不是可识别的 MP3/FLAC（密钥错位或文件损坏）")
    if meta_fmt and meta_fmt != fmt:
        info["warnings"].append(f"W_FORMAT_MISMATCH: meta 写的是 {meta_fmt}，实际是 {fmt}，以实际为准")
 
    info.update(cover_frame_len=frame_len, cover_len=image_len, audio_offset=audio_offset, audio_len=len(audio),
                format=fmt, audio_sha256=hashlib.sha256(audio).hexdigest(),
                cover_sha256=hashlib.sha256(cover).hexdigest() if cover else None)
    return info, audio, cover
 
 
# ----------------------------------------------------------------------------- make
def make(audio, cover=b"", variant="normal", pad=4096, seed=DEFAULT_SEED, meta=None):
    fmt = sniff(audio[:64 * 1024])
    if fmt == "unknown":
        raise SystemExit("输入音频不是 MP3/FLAC")
    music = {
        "musicId": 1234567890, "musicName": "测试曲目 Test ♪", "artist": [["歌手甲", 1], ["Artist B", 2]],
        "albumId": 987654, "album": "测试专辑", "albumPicDocId": "109951160000000000",
        "albumPic": "https://example.invalid/cover.jpg", "bitrate": 320000, "mp3DocId": "0" * 32,
        "duration": 5000, "mvId": 0, "alias": ["别名"], "transNames": ["译名"],
        "format": {"flac": "mp3", "mp3": "flac"}[fmt] if variant == "lying-format" else fmt,
    }
    music.update(meta or {})
 
    out = bytearray(b"XXXXXXXX" if variant == "bad-magic" else MAGIC) + b"\x01\x70"
 
    prefix = b"neteasecloudmusiX" if variant == "bad-key" else KEY_PREFIX
    key = bytes(b ^ 0x64 for b in _aes_ecb(CORE_KEY, _pad(prefix + seed), True))
    out += struct.pack("<I", len(key)) + key
 
    if variant == "no-meta":
        out += struct.pack("<I", 0)
    else:
        if variant == "dj":
            body = b"dj:" + json.dumps({"programId": 1, "programName": music["musicName"], "mainMusic": music},
                                       ensure_ascii=False, separators=(",", ":")).encode()
        else:
            body = b"music:" + json.dumps(music, ensure_ascii=False, separators=(",", ":")).encode()
        if variant == "bad-meta":
            body = b"music:{not json"
        block = bytes(b ^ 0x63 for b in META_PREFIX + base64.b64encode(_aes_ecb(META_KEY, _pad(body), True)))
        out += struct.pack("<I", len(block)) + block
 
    if variant == "no-cover":
        cover = b""
    frame_len = len(cover) + (pad if variant == "cover-pad" else 0)
    out += struct.pack("<I", 0) + b"\x01"                      # CRC32（解码器不校验）+ 封面版本字节
    out += struct.pack("<II", frame_len, len(cover)) + cover + bytes(frame_len - len(cover))
    out += xor_stream(audio, keystream(seed))
    return bytes(out)
 
 
# ----------------------------------------------------------------------------- cli
def main():
    ap = argparse.ArgumentParser(description="AstraNCM Dump 独立参考实现（测试用）")
    sub = ap.add_subparsers(dest="cmd", required=True)
 
    mk = sub.add_parser("make", help="把 MP3/FLAC 包成合成 .ncm")
    mk.add_argument("audio")
    mk.add_argument("out")
    mk.add_argument("--cover")
    mk.add_argument("--variant", default="normal",
                    choices=["normal", "no-meta", "no-cover", "cover-pad", "dj", "lying-format",
                             "bad-meta", "bad-magic", "bad-key"])
    mk.add_argument("--pad", type=int, default=4096, help="cover-pad 变体的填充字节数")
    mk.add_argument("--truncate", type=int, help="生成后截断到 N 字节（负数表示从末尾砍掉 N 字节）")
    mk.add_argument("--seed", default=DEFAULT_SEED.decode())
 
    dc = sub.add_parser("decode", help="参考解码并打印校验信息")
    dc.add_argument("ncm")
    dc.add_argument("-o", "--out", help="把解密载荷原样写出（不写任何标签）")
    dc.add_argument("--cover-out")
    dc.add_argument("--json", action="store_true")
 
    sub.add_parser("vector", help="打印密钥流黄金向量")
    args = ap.parse_args()
 
    if args.cmd == "vector":
        ks = keystream(DEFAULT_SEED)
        print("seed       :", DEFAULT_SEED.decode())
        print("ks[0..16]  :", ks[:16].hex())
        print("ks[240..256]:", ks[240:].hex())
        print("sha256(ks) :", hashlib.sha256(ks).hexdigest())
        return 0
 
    if args.cmd == "make":
        cover = Path(args.cover).read_bytes() if args.cover else b""
        blob = make(Path(args.audio).read_bytes(), cover, args.variant, args.pad, args.seed.encode())
        if args.truncate is not None:
            blob = blob[:args.truncate]
        Path(args.out).write_bytes(blob)
        print(f"wrote {args.out} ({len(blob)} bytes, variant={args.variant})")
        return 0
 
    try:
        info, audio, cover = decode(Path(args.ncm).read_bytes())
    except NcmError as exc:
        print(json.dumps({"error": exc.code, "message": str(exc)}, ensure_ascii=False) if args.json else f"失败 {exc}")
        return 2
    if args.out:
        Path(args.out).write_bytes(audio)
    if args.cover_out and cover:
        Path(args.cover_out).write_bytes(cover)
    if args.json:
        print(json.dumps(info, ensure_ascii=False, indent=2))
    else:
        for k in ("format", "audio_offset", "audio_len", "audio_sha256", "key_len", "meta_len", "meta_kind",
                  "cover_frame_len", "cover_len", "warnings"):
            print(f"{k:16}: {info[k]}")
    return 0
 
 
if __name__ == "__main__":
    sys.exit(main())
 