# -*- coding: utf-8 -*-
"""多尺度归一化模板匹配（纯 numpy 实现）。

为什么不用颜色：镜牢的地牢背景本身就是橙黄色，颜色阈值分不开。
为什么不用单一尺度：VICTORY 字样是固定像素尺寸，窗口放大后它在画面里的占比会变小。
"""
import numpy as np


def _xcorr_valid(f, t):
    """valid 卷积：sum(f[i:i+th, j:j+tw] * t)。"""
    shape = (f.shape[0] + t.shape[0] - 1, f.shape[1] + t.shape[1] - 1)
    ff = np.fft.rfft2(f, shape)
    tt = np.fft.rfft2(t[::-1, ::-1], shape)
    conv = np.fft.irfft2(ff * tt, shape)
    return conv[t.shape[0] - 1:f.shape[0], t.shape[1] - 1:f.shape[1]]


def _integral(a):
    out = np.zeros((a.shape[0] + 1, a.shape[1] + 1), dtype=np.float64)
    out[1:, 1:] = a.cumsum(0).cumsum(1)
    return out


def _window_sum(I, th, tw):
    return (I[th:, tw:] - I[:-th, tw:] - I[th:, :-tw] + I[:-th, :-tw])


def ncc(f, t):
    """返回 (最大相关, (y, x))。f 与 t 都是 float 灰度。"""
    f = np.asarray(f, dtype=np.float64)
    t = np.asarray(t, dtype=np.float64)
    th, tw = t.shape
    if f.shape[0] < th or f.shape[1] < tw:
        return -1.0, (0, 0)

    t0 = t - t.mean()
    tn = np.sqrt((t0 ** 2).sum())
    if tn < 1e-6:
        return -1.0, (0, 0)

    num = _xcorr_valid(f, t0)

    I1 = _integral(f)
    I2 = _integral(f * f)
    n = float(th * tw)
    s1 = _window_sum(I1, th, tw)
    s2 = _window_sum(I2, th, tw)
    var = np.maximum(s2 - s1 * s1 / n, 0.0)
    std = np.sqrt(var)
    # 平坦区域没有可比形状，直接判为不匹配
    meaningful = std > 2.0
    den = std * tn + 1e-9
    with np.errstate(divide="ignore", invalid="ignore"):
        m = np.where(meaningful, num / den, -1.0)
    m = np.clip(m, -1.0, 1.0)
    idx = int(np.argmax(m))
    y, x = np.unravel_index(idx, m.shape)
    return float(m[y, x]), (int(y), int(x))


def best_over_scales(f, template, scales):
    """在若干缩放比例里找最优匹配。template 为原始尺寸的 float 数组。"""
    best = (-1.0, 1.0, (0, 0))
    from PIL import Image

    for s in scales:
        th = max(8, int(round(template.shape[0] * s)))
        tw = max(8, int(round(template.shape[1] * s)))
        if th > f.shape[0] or tw > f.shape[1]:
            continue
        t = np.asarray(
            Image.fromarray(template.astype(np.float32), mode="F").resize((tw, th), Image.BOX),
            dtype=np.float32,
        )
        v, pos = ncc(f, t)
        if v > best[0]:
            best = (v, s, pos)
    return best
