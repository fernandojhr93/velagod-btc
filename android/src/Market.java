package app.velagod;

import static java.lang.Math.*;

import java.io.*;
import java.net.*;
import java.time.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

final class Market {
  static class Series extends TreeMap<LocalDate, Double> {
    Series weekly() {
      Series out = new Series();
      for (LocalDate day : keySet())
        out.put(day.minusDays(day.getDayOfWeek().getValue() - 1), get(day));
      return out;
    }

    Series() {}

    Series(JSONObject o) throws Exception {
      for (Iterator<String> it = o.keys(); it.hasNext(); ) {
        String k = it.next();
        put(LocalDate.parse(k), o.getDouble(k));
      }
    }

    JSONObject json() throws Exception {
      JSONObject o = new JSONObject();
      for (LocalDate k : keySet()) o.put(k.toString(), get(k));
      return o;
    }
  }

  Series d = new Series(), b = new Series(), f = new Series();
  long time;
  boolean altD, altB, oldFed;

  Market() {}

  Market(String data) throws Exception {
    JSONObject o = new JSONObject(data);
    d = new Series(o.getJSONObject("d"));
    b = new Series(o.getJSONObject("b"));
    f = new Series(o.getJSONObject("f"));
    time = o.getLong("time");
    altD = o.getBoolean("altD");
    altB = o.getBoolean("altB");
    oldFed = o.getBoolean("oldFed");
  }

  String save() throws Exception {
    return new JSONObject()
        .put("d", d.json())
        .put("b", b.json())
        .put("f", f.json())
        .put("time", time)
        .put("altD", altD)
        .put("altB", altB)
        .put("oldFed", oldFed)
        .toString();
  }

  static String get(String url) throws Exception {
    HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
    h.setConnectTimeout(10000);
    h.setReadTimeout(15000);
    h.setRequestProperty(
        "User-Agent",
        "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/130.0 Mobile Safari/537.36");
    try (BufferedReader in =
        new BufferedReader(new InputStreamReader(h.getInputStream(), "UTF-8"))) {
      StringBuilder s = new StringBuilder();
      String line;
      while ((line = in.readLine()) != null) {
        s.append(line).append('\n');
        if (s.length() > 8000000) throw new IOException();
      }
      return s.toString();
    } finally {
      h.disconnect();
    }
  }

  static LocalDate day(long timestamp) {
    return Instant.ofEpochSecond(timestamp).atZone(ZoneOffset.UTC).toLocalDate();
  }

  static Series yahoo(String text) throws Exception {
    JSONObject r =
        new JSONObject(text).getJSONObject("chart").getJSONArray("result").getJSONObject(0);
    if (r.has("meta") && !"1wk".equals(r.getJSONObject("meta").optString("dataGranularity", "1wk")))
      throw new IOException();
    JSONArray t = r.getJSONArray("timestamp"),
        v =
            r.getJSONObject("indicators")
                .getJSONArray("quote")
                .getJSONObject(0)
                .getJSONArray("close");
    Series out = new Series();
    for (int i = 0; i < t.length(); i++)
      if (v.optDouble(i) > 0) out.put(day(t.getLong(i)), v.getDouble(i));
    return out.weekly();
  }

  static Series ecb(String text) throws Exception {
    JSONObject rates = new JSONObject(text).getJSONObject("rates");
    Series out = new Series();
    for (Iterator<String> it = rates.keys(); it.hasNext(); ) {
      String key = it.next();
      JSONObject r = rates.getJSONObject(key);
      double v =
          50.14348112
              * pow(1 / r.optDouble("EUR"), -.576)
              * pow(r.optDouble("JPY"), .136)
              * pow(1 / r.optDouble("GBP"), -.119)
              * pow(r.optDouble("CAD"), .091)
              * pow(r.optDouble("SEK"), .042)
              * pow(r.optDouble("CHF"), .036);
      if (Double.isFinite(v) && v > 0) out.put(LocalDate.parse(key), v);
    }
    return out.weekly();
  }

  static Series coin(String text) throws Exception {
    Series out = new Series();
    JSONArray candles = new JSONArray(text);
    for (int i = 0; i < candles.length(); i++) {
      JSONArray a = candles.getJSONArray(i);
      out.put(day(a.getLong(0)), a.getDouble(4));
    }
    return out;
  }

  static Series csv(String data) throws Exception {
    Series out = new Series();
    for (String line : data.split("\n")) {
      String[] p = line.trim().split(",");
      if (p.length == 2 && p[0].matches("[0-9]{4}-[0-9]{2}-[0-9]{2}") && !p[1].equals("."))
        out.put(LocalDate.parse(p[0]), Double.parseDouble(p[1]));
    }
    if (out.isEmpty()) throw new IOException();
    if (Collections.max(out.values()) > 20000) out.replaceAll((key, v) -> v / 1000);
    return out.weekly();
  }

  static Series fed(String name) throws Exception {
    return csv(
        get("https://fred.stlouisfed.org/graph/fredgraph.csv?id=" + name + "&cosd=2014-01-01"));
  }

  static Series liquidity(Series a, Series t, Series r) {
    Series out = new Series();
    for (LocalDate k : a.keySet())
      if (t.floorKey(k) != null) {
        double v =
            a.get(k)
                - t.floorEntry(k).getValue()
                - (r.floorKey(k) == null ? 0 : r.floorEntry(k).getValue());
        if (v > 0 && Double.isFinite(v)) out.put(k, v);
      }
    return out;
  }

  static void validate(Series s, boolean dollar, LocalDate now) throws IOException {
    if (s.size() < 400
        || s.firstKey().isAfter(LocalDate.parse(dollar ? "2014-09-15" : "2015-08-01"))
        || s.lastKey().isBefore(now.minusDays(dollar ? 21 : 14))
        || s.lastKey().isAfter(now)) throw new IOException();
    LocalDate prev = null;
    for (LocalDate k : s.keySet()) {
      double v = s.get(k);
      if (!(v >= 50 && v <= (dollar ? 200 : 10000000))
          || (prev != null
              && k.isAfter(LocalDate.parse("2014-09-15"))
              && !prev.plusWeeks(1).equals(k))) throw new IOException();
      prev = k;
    }
  }

  Series load(boolean dollar, Series cache) throws Exception {
    LocalDate now = LocalDate.now(ZoneOffset.UTC);
    for (int host = 1; host <= 2; host++)
      try {
        Series s =
            yahoo(
                get(
                    "https://query"
                        + host
                        + ".finance.yahoo.com/v8/finance/chart/"
                        + (dollar ? "DX-Y.NYB" : "BTC-USD")
                        + "?period1=0&period2="
                        + Instant.now().getEpochSecond()
                        + "&interval=1wk"));
        validate(s, dollar, now);
        return s;
      } catch (Exception ignored) {
      }
    Series s = new Series();
    s.putAll(cache);
    LocalDate start =
        s.isEmpty() ? LocalDate.parse(dollar ? "2014-09-15" : "2015-07-20") : s.lastKey();
    if (dollar) {
      altD = true;
      s.putAll(
          ecb(get(
                  "https://api.frankfurter.dev/v1/"
                      + start
                      + "..?from=USD&to=EUR,JPY,GBP,CAD,SEK,CHF"))
              .tailMap(start));
    } else {
      altB = true;
      Series days = new Series();
      while (!start.isAfter(now)) {
        LocalDate end = start.plusDays(299);
        if (end.isAfter(now)) end = now.plusDays(1);
        days.putAll(
            coin(
                get(
                    "https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=86400&start="
                        + start
                        + "T00:00:00Z&end="
                        + end
                        + "T00:00:00Z")));
        start = end;
      }
      if (days.isEmpty()) throw new IOException();
      s.putAll(
          days.weekly().tailMap(cache.isEmpty() ? LocalDate.parse("2015-07-20") : cache.lastKey()));
    }
    validate(s, dollar, now);
    return s;
  }

  static Market fetch(Market old) throws Exception {
    Market m = new Market();
    ExecutorService pool = Executors.newFixedThreadPool(5);
    try {
      Future<Series> d = pool.submit(() -> m.load(true, old.d)),
          b = pool.submit(() -> m.load(false, old.b));
      Future<Series> a = pool.submit(() -> fed("WALCL")),
          t = pool.submit(() -> fed("WTREGEN")),
          r = pool.submit(() -> fed("RRPONTSYD"));
      m.d = d.get();
      m.b = b.get();
      try {
        m.f = liquidity(a.get(), t.get(), r.get());
        if (m.f.isEmpty() || (!old.f.isEmpty() && m.f.lastKey().isBefore(old.f.lastKey())))
          throw new IOException();
      } catch (Exception e) {
        m.f = old.f;
        m.oldFed = true;
      }
      m.time = System.currentTimeMillis();
      return m;
    } finally {
      pool.shutdownNow();
    }
  }
}
