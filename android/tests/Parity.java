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
    String[] dates = {
      "2015-09-14 2018-11-19 2019-12-09 2020-06-15 2022-06-13 2023-03-20 2023-12-11 2024-09-02"
          + " 2026-02-02",
      "2016-12-19 2017-07-17 2018-05-07 2019-05-20 2020-12-14 2021-10-04 2024-03-04 2024-11-18"
    };
    for (int k = 0; k < 2; k++) {
      StringJoiner found = new StringJoiner(" ");
      for (int i = 0; i < rows.size(); i++) {
        Engine.Row row = rows.get(i);
        if (row.signal[k]) {
          found.add(row.date.toString());
          double[] a = Engine.forward(rows, i);
          assert a[2] <= 0;
          if (i == 52) {
            assert Math.abs(a[0] - .7895) < .0001;
            assert Math.abs(a[1] - 1.6377) < .0001;
          }
        }
        if (i >= 52) {
          double p = row.target(60);
          if (Double.isFinite(p)) assert Engine.total(row.sale(p)) >= 60;
        }
      }
      assert dates[k].equals(found.toString()) : found;
    }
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
