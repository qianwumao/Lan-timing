#!/usr/bin/env python3
"""
打包脚本：生成插件图标并将 woltimer/ 打包为 KoolCenter 软件中心离线安装包 woltimer.tar.gz
特性：
  - 纯 Python 标准库，无第三方依赖
  - 自动将所有文本文件（.sh / .asp / .valid）转换为 Linux LF 换行符
  - 自动在 tar 包内设置正确的 Unix 权限（.sh 与目录为 0755，其余为 0644）
"""

import hashlib
import io
import math
import os
import struct
import tarfile
import zlib

ROOT_DIR = os.path.dirname(os.path.abspath(__file__))
PLUGIN_NAME = "woltimer"
PLUGIN_DIR = os.path.join(ROOT_DIR, PLUGIN_NAME)
ICON_PATH = os.path.join(PLUGIN_DIR, "res", f"icon-{PLUGIN_NAME}.png")
OUTPUT_TAR = os.path.join(ROOT_DIR, f"{PLUGIN_NAME}.tar.gz")

TEXT_EXTS = {".sh", ".asp", ".valid", ".js", ".css", ".txt"}


def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    chunk = chunk_type + data
    return struct.pack("!I", len(data)) + chunk + struct.pack("!I", zlib.crc32(chunk) & 0xFFFFFFFF)


def generate_icon(path: str, size: int = 64) -> None:
    """生成一个 64x64 的电源/定时唤醒矢量风格 PNG 图标（无需 Pillow）。"""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    cx = cy = (size - 1) / 2.0
    radius = size * 0.44
    ring_r = size * 0.23
    ring_w = size * 0.055

    rows = []
    for y in range(size):
        row = bytearray([0])  # filter type 0
        for x in range(size):
            dx = x - cx
            dy = y - cy
            dist = math.hypot(dx, dy)

            # 圆角方形背景（渐变深蓝到青绿）
            box_d = max(abs(dx) - (size * 0.36), abs(dy) - (size * 0.36), 0.0)
            corner_d = math.hypot(max(abs(dx) - size * 0.34, 0.0), max(abs(dy) - size * 0.34, 0.0)) - size * 0.14
            bg_alpha = max(0.0, min(1.0, 0.5 - corner_d))

            t = (x + y) / (2.0 * size)
            r = int(20 + 18 * t)
            g = int(75 + 95 * t)
            b = int(130 + 60 * t)
            a = int(round(bg_alpha * 255))

            if bg_alpha > 0.0:
                # 电源圆弧（顶部开口 ±38°）
                angle = math.degrees(math.atan2(dx, -dy))  # 0° 在正上方
                ring_dist = abs(dist - ring_r) - ring_w
                in_arc = abs(angle) >= 34.0
                fg_alpha = 0.0
                if in_arc:
                    fg_alpha = max(fg_alpha, max(0.0, min(1.0, 0.8 - ring_dist)))

                # 顶部电源竖线
                if -size * 0.31 <= dy <= -size * 0.06:
                    stem_d = abs(dx) - ring_w
                    fg_alpha = max(fg_alpha, max(0.0, min(1.0, 0.8 - stem_d)))

                # 右下角小定时圆点（亮琥珀色）
                dot_dist = math.hypot(dx - size * 0.24, dy - size * 0.24) - size * 0.075
                dot_alpha = max(0.0, min(1.0, 0.8 - dot_dist))

                if fg_alpha > 0.0:
                    r = int(r * (1.0 - fg_alpha) + 255 * fg_alpha)
                    g = int(g * (1.0 - fg_alpha) + 255 * fg_alpha)
                    b = int(b * (1.0 - fg_alpha) + 255 * fg_alpha)

                if dot_alpha > 0.0:
                    r = int(r * (1.0 - dot_alpha) + 255 * dot_alpha)
                    g = int(g * (1.0 - dot_alpha) + 205 * dot_alpha)
                    b = int(b * (1.0 - dot_alpha) + 64 * dot_alpha)

            row.extend((r, g, b, a))
        rows.append(bytes(row))

    raw = b"".join(rows)
    ihdr = struct.pack("!IIBBBBB", size, size, 8, 6, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", zlib.compress(raw, 9))
        + _png_chunk(b"IEND", b"")
    )
    with open(path, "wb") as f:
        f.write(png)


def is_text_file(filename: str) -> bool:
    if filename == ".valid":
        return True
    _, ext = os.path.splitext(filename.lower())
    return ext in TEXT_EXTS


def build_tarball() -> None:
    if not os.path.exists(ICON_PATH):
        generate_icon(ICON_PATH)
        print(f"[INFO] 已生成插件图标: {ICON_PATH}")

    with tarfile.open(OUTPUT_TAR, "w:gz", format=tarfile.USTAR_FORMAT) as tar:
        for dirpath, dirnames, filenames in os.walk(PLUGIN_DIR):
            dirnames.sort()
            filenames.sort()

            rel_dir = os.path.relpath(dirpath, ROOT_DIR).replace("\\", "/")
            dir_info = tarfile.TarInfo(name=rel_dir)
            dir_info.type = tarfile.DIRTYPE
            dir_info.mode = 0o755
            dir_info.uid = 0
            dir_info.gid = 0
            dir_info.uname = "root"
            dir_info.gname = "root"
            tar.addfile(dir_info)

            for fname in filenames:
                full_path = os.path.join(dirpath, fname)
                arcname = os.path.relpath(full_path, ROOT_DIR).replace("\\", "/")

                with open(full_path, "rb") as f:
                    data = f.read()

                if is_text_file(fname):
                    data = data.replace(b"\r\n", b"\n")

                info = tarfile.TarInfo(name=arcname)
                info.size = len(data)
                info.mode = 0o755 if fname.endswith(".sh") else 0o644
                info.uid = 0
                info.gid = 0
                info.uname = "root"
                info.gname = "root"
                info.mtime = int(os.path.getmtime(full_path))

                tar.addfile(info, io.BytesIO(data))
                print(f"  + {arcname} (mode={oct(info.mode)}, size={info.size}B)")

    sha256 = hashlib.sha256()
    with open(OUTPUT_TAR, "rb") as f:
        sha256.update(f.read())
    size = os.path.getsize(OUTPUT_TAR)
    print(f"\n[OK] 离线安装包已生成: {OUTPUT_TAR}")
    print(f"     文件大小: {size} bytes")
    print(f"     SHA256 : {sha256.hexdigest()}")


if __name__ == "__main__":
    build_tarball()
