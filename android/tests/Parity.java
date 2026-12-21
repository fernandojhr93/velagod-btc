package app.velagod;

import java.nio.file.*;
import java.time.*;
import java.util.*;

class Parity {
  static String file(String name) throws Exception {
    return Files.readString(Path.of("DXYBitcoinTests/Fixtures/" + name + ".json"));
  }

  public static void main(String[] args) throws Exception {
    Market m = new Market();
    m.b = Market.yahoo(file("yahoo-btc"));
    m.d = Market.yahoo(file("yahoo-dxy"));
    LocalDate now = LocalDate.parse("2026-12-21");
    Market.validate(m.b, false, now);
    Market.validate(m.d, true, now);
    assert new Market(m.save()).b.equals(m.b);
    int[] thresholds = {60, 60};
    List<Engine.Row> rows = Engine.analyze(m.d, m.b, m.f, 8, thresholds);
    assert rows.size() == 641;
    m.time = System.currentTimeMillis();
    Files.writeString(
        Path.of("/tmp/vela.xml"),
        "<map><boolean name=\"accepted\" value=\"true\"/><string name=\"market\">"
            + m.save()
            + "</string></map>");
    System.out.println("Venta final: " + rows.get(640).score[1]);
    assert Math.abs(rows.get(640).score[0] - 56.2641) < .001;
    // Valores de referencia de SignalEngineTests y SellEngineTests en iOS.
    List<String> expected = Files.readAllLines(Path.of("android/tests/signals.txt"));
    int count = 0;
    for (int i = 52; i < rows.size(); i++) {
      Engine.Row row = rows.get(i);
      List<Engine.Row> prefix =
          Engine.analyze(m.d, new TreeMap<>(m.b.headMap(row.date, true)), m.f, 8, thresholds);
      assert Arrays.equals(prefix.get(i).score, row.score);
      assert Arrays.equals(prefix.get(i).signal, row.signal);
      for (boolean signal : row.signal) if (signal) count++;
      double price = row.target(60);
      if (Double.isFinite(price)) assert Engine.total(row.sale(price)) >= 60;
    }
    assert expected.size() == count;
    for (String line : expected) {
      String[] parts = line.split(" ");
      int k = Integer.parseInt(parts[0]);
      Engine.Row row =
          rows.stream().filter(x -> x.date.toString().equals(parts[1])).findFirst().orElseThrow();
      assert row.signal[k] : line;
      assert Math.abs(row.score[k] - Double.parseDouble(parts[2])) < .01 : line;
      assert Math.abs(row.btc - Double.parseDouble(parts[3])) < .01 : line;
      double[] stats = Engine.forward(rows, rows.indexOf(row));
      for (int j = 4; j < parts.length; j++) {
        double v = stats[k == 0 ? j - 4 : 2];
        assert parts[j].equals("nil")
                ? Double.isNaN(v)
                : Math.abs(v - Double.parseDouble(parts[j])) < .0001
            : line;
      }
    }
    Market.Series fed = new Market.Series();
    fed.put(now.minusWeeks(13), 5000.0);
    fed.put(now, 4700.0);
    Engine.Row latest = Engine.analyze(m.d, m.b, fed, 8, thresholds).get(640);
    assert Math.abs(latest.deltaFed + .06) < 1e-8;
    assert latest.liquidity() == 35;
    fed.put(now, 5200.0);
    assert Engine.analyze(m.d, m.b, fed, 8, thresholds).get(640).liquidity() == 20;
    assert Engine.announced(57, 60, 2) == 2 && Engine.announced(56.9, 60, 2) == 1;
    assert Engine.event(2, 3).equals("subida") && Engine.event(3, 2) == null;
    assert Engine.level(59.99, 60) == 1 && Engine.level(70, 60) == 3;
    assert !Market.coin(file("coinbase")).isEmpty() && !Market.ecb(file("frankfurter")).isEmpty();
    assert Market.csv("date,x\n2024-01-03,7713598\n2024-01-10,.").firstEntry().getValue()
        == 7713.598;
    System.out.println("641 semanas, 9 compras y 8 ventas verificadas");
    if (args.length > 0) {
      Market live = Market.fetch(new Market());
      System.out.println(
          "DXY "
              + live.d.lastKey()
              + " BTC "
              + live.b.lastKey()
              + " Fed "
              + live.f.size()
              + " BCE "
              + live.altD
              + " Coinbase "
              + live.altB);
    }
  }
}
