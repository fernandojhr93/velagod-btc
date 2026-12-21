package app.velagod;

import static java.lang.Math.*;

import java.time.*;
import java.util.*;

final class Engine {
  static final String[][] calls = {
    {"Espera", "Espera, se acerca", "Compra poco a poco", "Compra"},
    {"Mantén", "Vigila, se acerca", "Vende por tramos", "Vende"}
  };
  static final String[] states = {
    "El dólar aprieta", "Dólar firme", "Dólar neutral", "El dólar baja", "Giro tras un rally"
  };

  static int level(double score, int threshold) {
    return score >= threshold + 10 ? 3 : score >= threshold ? 2 : score >= threshold - 10 ? 1 : 0;
  }

  static int announced(double score, int threshold, int old) {
    int raw = level(score, threshold);
    if (old == 3 && score >= threshold + 7) return 3;
    if (old >= 2 && raw < 2 && score >= threshold - 3) return 2;
    return raw;
  }

  static String event(int old, int current) {
    if (old < 0) return null;
    if (old < 2 && current >= 2) return "entrada";
    if (old >= 2 && current < 2) return "salida";
    if (old == 2 && current == 3) return "subida";
    if (old == 0 && current == 1) return "cerca";
    return null;
  }

  static double unit(double v) {
    return min(1, max(0, v));
  }

  static class Row {
    LocalDate date;
    double btc,
        dxy,
        fed = Double.NaN,
        deltaFed = Double.NaN,
        ma13,
        ma20,
        ma200,
        ath,
        prevHigh,
        base,
        sum,
        change,
        dollarChange,
        peak;
    int window, state, band;
    double[][] parts = new double[2][];
    double[] score = {Double.NaN, Double.NaN};
    boolean[] signal = new boolean[2];

    double[] sale(double p) {
      double ratio = p / ((sum + p) / window);
      double drawdown = 1 - p / max(p, prevHigh);
      return new double[] {
        liquidity(),
        30 * unit((ratio - 1.5) / (2.8 - 1.5)),
        15 * unit((.25 - drawdown) / .20),
        20 * unit((p / base - 1 - .20) / .80)
      };
    }

    double liquidity() {
      double dollar = new double[] {20, 14, 7, 0, 0}[state];
      return Double.isNaN(deltaFed) ? dollar * 35 / 20 : dollar + 15 * unit((.02 - deltaFed) / .07);
    }

    double target(int threshold) {
      if (score[1] >= threshold) return btc;
      double lo = btc, hi = btc * 8;
      if (total(sale(hi)) < threshold) return Double.NaN;
      for (int i = 0; i < 60; i++) {
        double mid = (lo + hi) / 2;
        if (total(sale(mid)) >= threshold) hi = mid;
        else lo = mid;
      }
      return hi;
    }
  }

  static double total(double[] values) {
    double s = 0;
    for (double v : values) s += v;
    return s;
  }

  static List<Row> analyze(
      TreeMap<LocalDate, Double> d,
      TreeMap<LocalDate, Double> b,
      TreeMap<LocalDate, Double> f,
      int strength,
      int[] thresholds) {
    ArrayList<Row> rows = new ArrayList<>();
    int rally = -100;
    int[] last = {-26, -26};
    double high = 1000;
    for (LocalDate day : b.keySet()) {
      if (!d.containsKey(day)) continue;
      int i = rows.size();
      Row r = new Row();
      rows.add(r);
      r.date = day;
      r.dxy = d.get(day);
      r.btc = b.get(day);
      r.prevHigh = high;
      high = r.ath = max(high, r.btc);
      Map.Entry<LocalDate, Double> fed = f.floorEntry(day);
      if (fed != null && !fed.getKey().plusWeeks(3).isBefore(day)) r.fed = fed.getValue();
      if (i >= 12) {
        for (int j = i - 12; j <= i; j++) r.ma13 += rows.get(j).dxy;
        r.ma13 /= 13;
      }
      if (i < 26) continue;
      r.base = rows.get(i - 26).btc;
      r.change = r.btc / r.base - 1;
      r.dollarChange = r.dxy / rows.get(i - 26).dxy - 1;
      if (r.dollarChange >= strength / 200.0) {
        rally = i;
        r.band = r.change < 0 ? 1 : 2;
      }
      if (i < 52) continue;
      double before = rows.get(i - 13).fed;
      if (before > 0) r.deltaFed = r.fed / before - 1;
      for (int j = i - 51; j <= i; j++) r.peak = max(r.peak, rows.get(j).dxy);
      for (int j = i - 19; j <= i; j++) r.ma20 += rows.get(j).btc;
      r.ma20 /= 20;
      r.window = min(200, i + 1);
      for (int j = i + 1 - r.window; j < i; j++) r.sum += rows.get(j).btc;
      r.ma200 = (r.sum + r.btc) / r.window;
      boolean below = r.dxy < r.ma13, falling = r.ma13 < rows.get(i - 4).ma13;
      r.state =
          below && falling
              ? (i - rally <= 39 ? 4 : 3)
              : r.band != 0 ? 0 : !below && !falling ? 1 : 2;
      double off = 1 - r.dxy / r.peak;
      double turn =
          new double[] {0, 4, 8, 10 + min(5, off * 250), 20 + min(15, off * 500)}[r.state];
      r.parts[0] =
          new double[] {
            turn,
            30 * unit((1 - r.btc / high) / .70),
            20 * unit(2 - r.btc / r.ma200),
            15 * unit(-r.change / .40)
          };
      r.parts[1] = r.sale(r.btc);
      for (int k = 0; k < 2; k++) {
        r.score[k] = total(r.parts[k]);
        if (r.score[k] >= thresholds[k]
            && !(rows.get(i - 1).score[k] >= thresholds[k])
            && i - last[k] >= 26) {
          last[k] = i;
          r.signal[k] = true;
        }
      }
    }
    return rows;
  }

  static double[] forward(List<Row> rows, int i) {
    Row start = rows.get(i);
    double[] a = {Double.NaN, Double.NaN, 0, 0};
    for (int j = i + 1; j < rows.size(); j++) {
      Row r = rows.get(j);
      long days = r.date.toEpochDay() - start.date.toEpochDay();
      if (days > 371) break;
      double v = r.btc / start.btc - 1;
      if (days >= 181 && days <= 189 && Double.isNaN(a[0])) a[0] = v;
      if (days >= 363 && Double.isNaN(a[1])) a[1] = v;
      if (days <= 365) {
        a[2] = min(a[2], v);
        a[3] = max(a[3], v);
      }
    }
    return a;
  }

  static double correlation(List<Row> rows) {
    double x = 0, y = 0, xx = 0, yy = 0, xy = 0;
    for (int i = rows.size() - 52; i < rows.size(); i++) {
      Row a = rows.get(i), b = rows.get(i - 1);
      double u = log(a.dxy / b.dxy), v = log(a.btc / b.btc);
      x += u;
      y += v;
      xx += u * u;
      yy += v * v;
      xy += u * v;
    }
    return (xy - x * y / 52) / sqrt((xx - x * x / 52) * (yy - y * y / 52));
  }
}
