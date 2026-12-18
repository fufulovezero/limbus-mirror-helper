# -*- coding: utf-8 -*-
"""VICTORY 哨兵：屏幕上出现 VICTORY 字样时，给连点器落一个停止标记。

连点器每轮会检查 limbus_stop.flag，看到就自动暂停。
判定方式是「多尺度模板匹配」——镜牢背景本身是橙黄的，颜色阈值分不开，
而 VICTORY 字样是固定像素尺寸，窗口变大后它在画面里的占比会变小，所以要多尺度。

用法：
    python -u victory_watch.py                 # 实时盯着边狱窗口
    python -u victory_watch.py --image a.png   # 只对一张图判定（自测）
"""
import argparse
import ctypes
import os
import sys
import time
from ctypes import wintypes

import numpy as np
from PIL import Image, ImageGrab

import vmatcher

USER32 = ctypes.windll.user32

HERE = os.path.dirname(os.path.abspath(__file__))
STOP_FLAG = os.path.join(HERE, "limbus_stop.flag")
REF_PATH = os.path.join(HERE, "victory_ref.png")
BEST_PATH = os.path.join(HERE, "victory_best.png")

TITLE_KEY = "limbus"
TEMPLATE_PATH = os.path.join(HERE, "victory_template.png")   # 紧贴字样的模板
TPL_BOX = (0.40, 0.42, 0.62, 0.60)   # 没有模板文件时，从参考图里按这个比例切
DS = 4                               # 匹配前先缩小多少倍
SCALES = (1.0, 1.15, 1.3, 1.5, 1.73, 2.0)  # 覆盖「固定像素」到「随窗口缩放」两种可能
NCC_HIT = 0.72                       # 连续两帧都超过它 -> 认
NCC_STRONG = 0.80                    # 单帧就超过它 -> 直接认（闪现只有一两帧时靠这条）
CENTER_TOL = 0.30                    # 命中位置必须靠近画面水平中心（±30% 宽）
CONFIRM_FRAMES = 2                   # 连续命中几帧才认（走 NCC_HIT 那条线时）
POLL = 0.40                          # 采样间隔（秒）


def dpi_aware():
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except Exception:
        try:
            USER32.SetProcessDPIAware()
        except Exception:
            pass


def find_window(keyword):
    found = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def cb(hwnd, _):
        if not USER32.IsWindowVisible(hwnd) or USER32.IsIconic(hwnd):
            return True
        n = USER32.GetWindowTextLengthW(hwnd)
        if n <= 0:
            return True
        buf = ctypes.create_unicode_buffer(n + 1)
        USER32.GetWindowTextW(hwnd, buf, n + 1)
        if keyword in buf.value.lower():
            found.append((hwnd, buf.value))
            return False
        return True

    USER32.EnumWindows(cb, 0)
    return found[0] if found else (None, None)


def client_rect(hwnd):
    rect = wintypes.RECT()
    USER32.GetClientRect(hwnd, ctypes.byref(rect))
    pt = wintypes.POINT(0, 0)
    USER32.ClientToScreen(hwnd, ctypes.byref(pt))
    return (pt.x, pt.y, pt.x + rect.right, pt.y + rect.bottom)


def load_template():
    if os.path.exists(TEMPLATE_PATH):
        crop = Image.open(TEMPLATE_PATH).convert("L")
    else:
        ref = Image.open(REF_PATH).convert("L")
        w, h = ref.size
        crop = ref.crop((int(TPL_BOX[0] * w), int(TPL_BOX[1] * h),
                         int(TPL_BOX[2] * w), int(TPL_BOX[3] * h)))
    tw, th = crop.size
    small = crop.resize((max(8, tw // DS), max(8, th // DS)), Image.BOX)
    return np.asarray(small, dtype=np.float64)


def prep(img):
    g = img.convert("L")
    w, h = g.size
    return np.asarray(g.resize((max(8, w // DS), max(8, h // DS)), Image.BOX), dtype=np.float32)


def score_frame(img):
    """返回 (相关系数, 尺度, 位置, 是否居中)。"""
    g = prep(img)
    v, s, (y, x) = vmatcher.best_over_scales(g, TPL, SCALES)
    tw = max(8, TPL.shape[1] * s)
    cx = x + tw / 2.0
    centered = abs(cx - g.shape[1] / 2.0) <= CENTER_TOL * g.shape[1]
    return v, s, (y, x), centered


def is_hit(v, centered):
    """单帧高分直接认；中等分要连着两帧。"""
    return centered and v >= NCC_HIT


def grab(hwnd):
    l, t, r, b = client_rect(hwnd)
    if r - l < 200 or b - t < 200:
        return None
    return ImageGrab.grab(bbox=(l, t, r, b)).convert("RGB")


def window_alive(hwnd):
    return bool(hwnd) and bool(USER32.IsWindow(hwnd))


def main():
    global TPL
    ap = argparse.ArgumentParser()
    ap.add_argument("--image")
    ap.add_argument("--once", action="store_true")
    ap.add_argument("--title", default=TITLE_KEY)
    ap.add_argument("--seconds", type=float, default=0)
    args = ap.parse_args()

    TPL = load_template()

    if args.image:
        img = Image.open(args.image)
        v, s, pos, centered = score_frame(img)
        ok = is_hit(v, centered)
        print(f"{os.path.basename(args.image)}: ncc={v:.3f} scale={s} at={pos} "
              f"centered={centered} -> {'VICTORY' if ok else '不是'}")
        return 0 if ok else 1

    dpi_aware()
    hwnd, title = find_window(args.title)
    while hwnd is None:
        print("还没看到 Limbus 窗口，等着（每 5 秒找一次）")
        time.sleep(5)
        hwnd, title = find_window(args.title)

    print(f"盯着：{title}")
    print(f"命中条件：模板相关 >={NCC_HIT}，连续 {CONFIRM_FRAMES} 帧")
    print(f"触发后写：{STOP_FLAG}")
    print("")

    streak = 0
    armed = True
    last_log = 0.0
    best = -1.0
    t0 = time.time()

    while True:
        if args.seconds and time.time() - t0 > args.seconds:
            print("  到时退出")
            return 3

        if not window_alive(hwnd):
            print("  窗口没了，重新找…")
            time.sleep(2)
            hwnd, new_title = find_window(args.title)
            if hwnd is None:
                time.sleep(3)
                continue
            print(f"  重新盯上：{new_title}")

        try:
            img = grab(hwnd)
        except OSError:
            # 锁屏 / 息屏 / 切换桌面时抓不了屏，等一下再试
            if last_log and time.time() - last_log > 20:
                print("  抓屏失败（可能锁屏或息屏），5 秒后重试")
                last_log = time.time()
            time.sleep(5)
            continue

        if img is None:
            time.sleep(POLL)
            continue

        v, s, pos, centered = score_frame(img)

        if v > best:
            best = v
            try:
                img.save(BEST_PATH)
            except Exception:
                pass

        if is_hit(v, centered):
            streak += 1
        else:
            streak = 0
            if not armed:
                armed = True
                print("  VICTORY 消失，重新待命")

        strong = centered and v >= NCC_STRONG
        if armed and (strong or streak >= CONFIRM_FRAMES):
            with open(STOP_FLAG, "w", encoding="utf-8") as f:
                f.write(f"{time.strftime('%H:%M:%S')} victory ncc={v:.3f} scale={s}\n")
            print(f"  [{time.strftime('%H:%M:%S')}] 命中 VICTORY（ncc={v:.3f} scale={s}），已落停止标记")
            armed = False
            best = -1.0
            if args.once:
                return 0

        if time.time() - last_log > 10:
            last_log = time.time()
            print(f"  …监视中 ncc={v:.3f} 最高={best:.3f}")

        time.sleep(POLL)


TPL = None
if __name__ == "__main__":
    sys.exit(main())
