package com.termux.view;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.View;

import java.io.File;
import java.io.FileOutputStream;

/**
 * 现场取帧（2026-11-30）。
 *
 * <p>为什么要有：终端滚动的"残影"已经排除了像素层（每帧整屏重画）与绘制耗时（onDraw 1ms），
 * 剩下只能靠现场看。这个类不猜——把滚动中的顶部/底部各一条带子按 1:1 抓成 png，
 * 外加一串几何数字，落到 `files/termcap/` 与 `files/term_cap.txt`。
 *
 * <p>开关是 `files/term_rec_on` 这个文件（由会话侧在手机上创建/删除，不需要出两个包）。
 * 抓满 {@link #MAX} 张就不再抓，避免拖慢他正常用。
 */
final class TermCap {

    static final String FLAG = "term_rec_on";
    private static final int MAX = 6;
    private static int sTaken;
    private static int sComposite;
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
        if (LOG.length() > 24000) return;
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

    /**
     * 抓「合成之后」的那一帧（屏幕上的样子）。走 `PixelCopy.request(Window)`——
     * `view.draw(Bitmap)` 只能证明"我们画了什么"，抓不到合成层；这一条能。
     * Window 从 `ViewRootImpl.mWindow` 反射拿（targetSdk 28，灰名单接口还能用）。
     */
    static void compositeBottom(final View v, final Context c, final String tag) {
        if (sComposite >= 2) return;
        sComposite++;
        try {
            final View root = v.getRootView();
            final android.view.ViewParent p = root.getParent();
            final java.lang.reflect.Field f = p.getClass().getDeclaredField("mWindow");
            f.setAccessible(true);
            final android.view.Window w = (android.view.Window) f.get(p);
            if (w == null) return;
            final View decor = w.getDecorView();
            final int ww = decor.getWidth(), wh = decor.getHeight();
            final int[] loc = new int[2];
            v.getLocationInWindow(loc);
            final int vx = loc[0], vy = loc[1], vw = v.getWidth(), vh = v.getHeight();
            if (ww <= 0 || wh <= 0 || vw <= 0 || vh <= 0) return;
            final int band = Math.min(560, vh);
            final int y0 = Math.max(0, vy + vh - band);
            final Bitmap full = Bitmap.createBitmap(ww, wh, Bitmap.Config.ARGB_8888);
            android.view.PixelCopy.request(w, full,
                new android.view.PixelCopy.OnPixelCopyFinishedListener() {
                    @Override
                    public void onPixelCopyFinished(int result) {
                        try {
                            if (result != android.view.PixelCopy.SUCCESS) return;
                            final int h = Math.min(band, wh - y0);
                            if (h <= 0) return;
                            Bitmap cut = Bitmap.createBitmap(full, Math.max(0, vx), y0, Math.min(vw, ww), h);
                            save(c, "comp_" + tag, cut);
                            cut.recycle();
                        } catch (Throwable ignored) {
                        } finally {
                            full.recycle();
                        }
                    }
                }, new android.os.Handler(android.os.Looper.getMainLooper()));
        } catch (Throwable ignored) {
        }
    }

    private static void save(Context c, String tag, Bitmap bmp) {
        try {
            File dir = new File(c.getFilesDir(), "termcap");
            if (!dir.exists() && !dir.mkdirs()) return;
            try (FileOutputStream fo = new FileOutputStream(new File(dir, tag + ".png"))) {
                bmp.compress(Bitmap.CompressFormat.PNG, 100, fo);
            }
        } catch (Throwable ignored) {
        }
    }

    /** 抓一条横带：bottom=true 取底部，否则取顶部。1:1，够看清一行字与一条边。 */
    static void strip(View v, Context c, String tag, boolean bottom) {
        if (sTaken >= MAX) return;
        final int w = v.getWidth(), h = v.getHeight();
        if (w <= 0 || h <= 0) return;
        final int band = Math.min(560, h);
        final int y0 = bottom ? h - band : 0;
        try {
            Bitmap bmp = Bitmap.createBitmap(w, band, Bitmap.Config.ARGB_8888);
            Canvas cv = new Canvas(bmp);
            cv.translate(0, -y0);
            v.draw(cv);
            save(c, tag, bmp);
            bmp.recycle();
            sTaken++;
        } catch (Throwable ignored) {
        }
    }
}
