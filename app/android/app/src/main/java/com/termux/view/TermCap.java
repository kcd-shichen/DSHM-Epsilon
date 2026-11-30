package com.termux.view;

import android.content.Context;

import java.io.File;
import java.io.FileOutputStream;

/**
 * 现场日志（2026-11-30 重写）。
 *
 * <p>现在只做一件事：把滚动**位置**逐帧记进 `files/term_cap.txt`，外加一个屏上 HUD。
 * 上一版的 png 抓帧（`strip` / `compositeBottom`）已经整段删掉——实测抓一帧要 40–90ms，
 * 是在污染要测的帧率，而且早就证明了"我们画出来的像素是干净的"。
 *
 * <p>开关是 `files/term_rec_on` 这个文件（会话侧在手机上建/删，不用为看一眼再出包）。
 * 旗标不在时 {@link #enabled(Context)} 每 300ms 才 stat 一次，其余路径零成本。
 *
 * <p>落盘只在三个时刻发生（抬手 / 惯性收尾 / 补间收尾），滚动中途一个字节都不写——
 * 这条是上一轮"探针自己值 87ms"的教训。
 */
final class TermCap {

    static final String FLAG = "term_rec_on";

    /** 缓冲上限：一条惯性约 120 行 × 60 字符，留够两次手势的余量。 */
    private static final int LOG_LIMIT = 96_000;

    private static long sNextCheckNs;
    private static boolean sOn;
    private static final StringBuilder LOG = new StringBuilder();

    static boolean enabled(Context c) {
        final long now = System.nanoTime();
        if (now < sNextCheckNs) return sOn;
        sNextCheckNs = now + 300_000_000L;
        sOn = new File(c.getFilesDir(), FLAG).exists();
        return sOn;
    }

    static void log(String s) {
        if (LOG.length() > LOG_LIMIT) return;
        LOG.append(s).append('\n');
    }

    static void dumpLog(Context c) {
        if (LOG.length() == 0) return;
        try (FileOutputStream fo = new FileOutputStream(new File(c.getFilesDir(), "term_cap.txt"), true)) {
            fo.write(LOG.toString().getBytes("UTF-8"));
        } catch (Throwable ignored) {
        }
        LOG.setLength(0);
    }
}
