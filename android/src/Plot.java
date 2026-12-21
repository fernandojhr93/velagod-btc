package app.velagod;

import static app.velagod.Engine.*;
import static java.lang.Math.*;

import android.graphics.*;
import android.os.Bundle;
import android.view.*;
import android.view.accessibility.*;
import java.util.*;

final class Plot extends View {
  final Main m;
  final int kind, first;
  final Runnable update;
  final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
  final GestureDetector detector;
  boolean dragging;
  float left, right, top, bottom;
  double low, high;

  Plot(Main m, int kind, int first, Runnable update) {
    super(m);
    this.m = m;
    this.kind = kind;
    this.first = first;
    this.update = update;
    setFocusable(true);
    setClickable(true);
    detector =
        new GestureDetector(
            m,
            new GestureDetector.SimpleOnGestureListener() {
              public boolean onDown(MotionEvent e) {
                return true;
              }

              public boolean onSingleTapUp(MotionEvent e) {
                choose(e.getX());
                performClick();
                return true;
              }

              public void onLongPress(MotionEvent e) {
                dragging = true;
                getParent().requestDisallowInterceptTouchEvent(true);
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
                choose(e.getX());
              }
            });
  }

  void choose(float pos) {
    int i =
        first
            + round(
                (max(left, min(right, pos)) - left) / (right - left) * (m.data.size() - 1 - first));
    select(i);
  }

  void select(int i) {
    m.selected = max(first, min(i, m.data.size() - 1));
    update.run();
  }

  public boolean onTouchEvent(MotionEvent e) {
    detector.onTouchEvent(e);
    if (dragging && e.getActionMasked() == 2) choose(e.getX());
    if (e.getActionMasked() == 1 || e.getActionMasked() == 3) dragging = false;
    return true;
  }

  public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo n) {
    super.onInitializeAccessibilityNodeInfo(n);
    n.setScrollable(true);
    n.addAction(4096);
    n.addAction(8192);
  }

  public boolean performAccessibilityAction(int a, Bundle b) {
    if (a == 4096 || a == 8192) {
      select(m.selected + (a == 4096 ? 1 : -1));
      announceForAccessibility(Main.date(m.data.get(m.selected)) + " " + valueLabel());
      return true;
    }
    return super.performAccessibilityAction(a, b);
  }

  double value(Row r) {
    return kind == 0 ? r.dxy : kind == 1 ? log(r.btc) : kind == 2 ? r.fed : r.score[kind - 3];
  }

  String format(double v) {
    return kind == 1 ? Main.money(exp(v)) : Main.num(v);
  }

  String valueLabel() {
    return format(value(m.data.get(m.selected)));
  }

  float x(int i) {
    return left + (right - left) * (i - first) / (m.data.size() - 1 - first);
  }

  float y(double v) {
    return bottom - (float) ((v - low) / (high - low)) * (bottom - top);
  }

  public void onDraw(Canvas c) {
    super.onDraw(c);
    int end = m.data.size() - 1;
    left = m.dp(6);
    right = getWidth() - left;
    top = m.dp(36);
    bottom = getHeight() - m.dp(24);
    low = Double.POSITIVE_INFINITY;
    high = Double.NEGATIVE_INFINITY;
    for (int i = first; i <= end; i++) {
      double v = value(m.data.get(i));
      if (Double.isFinite(v)) {
        low = min(low, v);
        high = max(high, v);
      }
    }
    if (!Double.isFinite(low)) return;
    if (kind >= 3) {
      low = 0;
      high = 100;
    }
    if (high <= low) high = low + 1;
    p.setStyle(Paint.Style.FILL);
    p.setTextSize(m.dp(12));
    p.setColor(m.muted);
    c.drawText(format(high), left, top - 5, p);
    c.drawText(format(low), left, getHeight() - 6, p);
    String range = m.data.get(first).date.getYear() + " a " + m.data.get(end).date.getYear();
    c.drawText(range, right - p.measureText(range), getHeight() - 6, p);
    int color = kind == 1 ? 0xffd98217 : kind == 3 ? m.green : kind == 4 ? m.red : m.accent;
    p.setColor(color);
    p.setTextSize(m.dp(13));
    String label = Main.date(m.data.get(m.selected)) + " · " + valueLabel();
    c.drawText(label, right - p.measureText(label), m.dp(14), p);
    p.setStrokeWidth(1);
    for (int j = 0; j <= 4; j++) {
      float yy = top + (bottom - top) * j / 4;
      p.setColor(0x39808090);
      c.drawLine(left, yy, right, yy, p);
    }
    if (kind >= 3) {
      p.setColor(color);
      float yy = y(Refresh.thresholds(m)[kind - 3]);
      c.drawLine(left, yy, right, yy, p);
    }
    Path path = new Path();
    boolean start = true;
    for (int i = first; i <= end; i++) {
      Row r = m.data.get(i);
      double v = value(r);
      float xx = x(i);
      if (kind < 2 && r.band != 0) {
        p.setColor(r.band == 1 ? 0x32e53755 : 0x39848491);
        c.drawRect(xx, top, x(i + 1), bottom, p);
      }
      if (!Double.isFinite(v)) {
        start = true;
        continue;
      }
      if (start) path.moveTo(xx, y(v));
      else path.lineTo(xx, y(v));
      start = false;
      if (kind == 1)
        for (int k = 0; k < 2; k++)
          if (r.signal[k]) {
            float dy = m.dp(6) * (k == 0 ? 1 : -1);
            Path t = new Path();
            t.moveTo(xx, y(v) + dy / 2);
            t.lineTo(xx - m.dp(4), y(v) + dy * 1.7f);
            t.lineTo(xx + m.dp(4), y(v) + dy * 1.7f);
            t.close();
            p.setColor(k == 0 ? m.green : m.red);
            c.drawPath(t, p);
          }
    }
    p.setStyle(Paint.Style.STROKE);
    p.setStrokeWidth(m.dp(2));
    p.setColor(color);
    c.drawPath(path, p);
    float xx = x(m.selected);
    p.setColor(m.muted);
    p.setStrokeWidth(m.dp(1));
    c.drawLine(xx, top, xx, bottom, p);
    double v = value(m.data.get(m.selected));
    if (Double.isFinite(v)) {
      p.setStyle(Paint.Style.FILL);
      p.setColor(color);
      c.drawCircle(xx, y(v), m.dp(4), p);
    }
  }
}
