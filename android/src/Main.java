package app.velagod;

import static app.velagod.Engine.*;
import static app.velagod.Refresh.*;

import android.app.*;
import android.content.*;
import android.content.res.*;
import android.graphics.*;
import android.graphics.drawable.*;
import android.net.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.time.*;
import java.time.format.*;
import java.util.*;

public class Main extends Activity {
  static final String[] tabs = {"¿Compro?", "¿Vendo?", "Señal", "Gráficos", "Histórico"};
  static final String legal =
      "Herramienta de análisis personal. La correlación entre el dólar y Bitcoin puede romperse."
          + " Hay pocos ciclos históricos. No es asesoramiento financiero.";
  static final Locale es = new Locale("es", "ES");

  static String num(double x) {
    return Double.isFinite(x) ? String.format(es, "%,.2f", x) : "Sin datos";
  }

  static String money(double x) {
    return String.format(es, "%,.0f $", x);
  }

  static String pct(double x) {
    return Double.isFinite(x) ? String.format(es, "%+.1f %%", 100 * x) : "Pendiente";
  }

  static String relative(long time) {
    long mins = Math.max(0, System.currentTimeMillis() - time) / 60000;
    if (mins == 0) return "ahora";
    if (mins < 60) return "hace " + mins + " min";
    if (mins < 1440) return "hace " + mins / 60 + " h";
    return "hace " + mins / 1440 + (mins / 1440 == 1 ? " día" : " días");
  }

  static String date(Row r) {
    return r.date.format(DateTimeFormatter.ofPattern("d MMM yyyy", es));
  }

  int tab, years, history, selected = -1;
  int bg, card, ink, muted, accent, green, red;
  LinearLayout root, body, section;
  ScrollView scroll;
  SharedPreferences p;
  Market m;
  List<Row> data;
  boolean busy, active;
  Handler handler = new Handler(Looper.getMainLooper());
  Runnable timer =
      new Runnable() {
        public void run() {
          refresh(false);
          handler.postDelayed(this, 900000);
        }
      };
  ConnectivityManager.NetworkCallback network =
      new ConnectivityManager.NetworkCallback() {
        public void onAvailable(Network n) {
          handler.post(
              () -> {
                if (active && p.getBoolean("failed", false)) refresh(true);
              });
        }
      };

  int dp(int n) {
    return Math.round(n * getResources().getDisplayMetrics().density);
  }

  GradientDrawable shape(int color, int radius) {
    GradientDrawable g = new GradientDrawable();
    g.setColor(color);
    g.setCornerRadius(dp(radius));
    return g;
  }

  LinearLayout box(boolean horizontal) {
    LinearLayout l = new LinearLayout(this);
    l.setOrientation(horizontal ? 0 : 1);
    l.setGravity(Gravity.CENTER_VERTICAL);
    return l;
  }

  TextView label(String s, int size, int color) {
    TextView t = new TextView(this);
    t.setText(s);
    t.setTextColor(color);
    t.setTextSize(size);
    t.setLineSpacing(dp(2), 1);
    t.setPadding(0, dp(4), 0, dp(4));
    if (size >= 18) t.setTypeface(Typeface.create("sans-serif-medium", 0));
    return t;
  }

  TextView button(String s, Runnable action) {
    TextView t = label(s, 15, accent);
    t.setGravity(Gravity.CENTER);
    t.setMinHeight(dp(48));
    t.setMinWidth(dp(48));
    t.setFocusable(true);
    t.setBackgroundResource(android.R.drawable.list_selector_background);
    t.setOnClickListener(
        v -> {
          v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
          action.run();
        });
    return t;
  }

  void equal(LinearLayout l, View v) {
    l.addView(v, new LinearLayout.LayoutParams(0, -2, 1));
  }

  void group(String title) {
    section = box(false);
    section.setPadding(dp(16), dp(12), dp(16), dp(12));
    section.setBackground(shape(card, 20));
    LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, -2);
    params.topMargin = dp(12);
    body.addView(section, params);
    if (!title.isEmpty()) section.addView(label(title, 19, ink));
  }

  void line(String s) {
    section.addView(label(s, 16, ink));
  }

  void note(String s) {
    section.addView(label(s, 14, muted));
  }

  void check(boolean yes, String s) {
    section.addView(label((yes ? "✓  " : "○  ") + s, 15, yes ? green : muted));
  }

  void segments(String[] titles, int which, java.util.function.IntConsumer click) {
    LinearLayout bar = box(true);
    bar.setBackground(shape(card, 22));
    bar.setPadding(dp(3), dp(3), dp(3), dp(3));
    for (int i = 0; i < titles.length; i++) {
      int j = i;
      TextView v = button(titles[i], () -> click.accept(j));
      if (i == which) {
        v.setBackground(shape(bg, 20));
        v.setSelected(true);
      }
      equal(bar, v);
    }
    body.addView(bar);
  }

  protected void onCreate(Bundle state) {
    boolean dark =
        (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
            == Configuration.UI_MODE_NIGHT_YES;
    if (dark) setTheme(android.R.style.Theme_Material_NoActionBar);
    super.onCreate(state);
    p = prefs(this);
    tab = state == null ? getIntent().getIntExtra("tab", 0) : state.getInt("tab");
    if (tab < 0 || tab >= tabs.length) tab = 0;
    bg = dark ? 0xff101116 : 0xfff2f3f8;
    card = dark ? 0xff1d1e26 : Color.WHITE;
    ink = dark ? 0xfff6f5ff : 0xff181826;
    muted = dark ? 0xffb7bacb : 0xff585a6c;
    accent = dark ? 0xffbfb0ff : 0xff5837bc;
    green = dark ? 0xff63dfa8 : 0xff00754d;
    red = dark ? 0xffff8c96 : 0xffb22643;
    getSystemService(NotificationManager.class)
        .createNotificationChannel(
            new NotificationChannel(
                channel, "Señales de mercado", NotificationManager.IMPORTANCE_DEFAULT));
    root = box(false);
    root.setBackgroundColor(bg);
    root.setGravity(Gravity.TOP);
    setContentView(root);
    getWindow().setStatusBarColor(bg);
    getWindow().setNavigationBarColor(bg);
    if (!dark)
      root.setSystemUiVisibility(
          View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
    root.setOnApplyWindowInsetsListener(
        (v, i) -> {
          v.setPadding(
              i.getSystemWindowInsetLeft(),
              i.getSystemWindowInsetTop(),
              i.getSystemWindowInsetRight(),
              i.getSystemWindowInsetBottom());
          return i;
        });
    if (!p.getBoolean("accepted", false)) intro();
  }

  protected void onSaveInstanceState(Bundle s) {
    super.onSaveInstanceState(s);
    s.putInt("tab", tab);
  }

  protected void onNewIntent(Intent i) {
    super.onNewIntent(i);
    setIntent(i);
    tab = i.getIntExtra("tab", 0);
    if (tab < 0 || tab >= tabs.length) tab = 0;
    if (m != null) render(false);
  }

  protected void onResume() {
    super.onResume();
    active = true;
    getSystemService(ConnectivityManager.class).registerDefaultNetworkCallback(network);
    if (p.getBoolean("accepted", false)) start();
  }

  protected void onPause() {
    active = false;
    handler.removeCallbacks(timer);
    getSystemService(ConnectivityManager.class).unregisterNetworkCallback(network);
    super.onPause();
  }

  void start() {
    schedule(this);
    m = read(this);
    render(true);
    handler.removeCallbacks(timer);
    handler.post(timer);
  }

  void refresh(boolean force) {
    if (busy || !p.getBoolean("accepted", false)) return;
    if (!force && !p.getBoolean("failed", false) && System.currentTimeMillis() - m.time < 600000)
      return;
    busy = true;
    render(true);
    Context c = getApplicationContext();
    queue.execute(
        () -> {
          update(c, force);
          handler.post(
              () -> {
                busy = false;
                if (active) {
                  m = read(this);
                  render(true);
                }
              });
        });
  }

  void intro() {
    boolean first = !p.getBoolean("accepted", false);
    new AlertDialog.Builder(this)
        .setTitle("VelaGod 2.0")
        .setMessage(
            "¿Compro? y ¿Vendo? resumen el modelo semanal. En Señal puedes revisar los niveles y en"
                + " Gráficos tocar cada semana. Histórico muestra qué pasó después de cada"
                + " cruce.\n\n"
                + "La semana en curso puede cambiar. Activa los avisos si quieres recibir cambios"
                + " de zona.\n\n"
                + legal)
        .setCancelable(!first)
        .setPositiveButton(
            first ? "Acepto el aviso legal" : "Cerrar",
            (d, w) -> {
              if (first) {
                p.edit().putBoolean("accepted", true).apply();
                start();
                new AlertDialog.Builder(this)
                    .setTitle("Avisos de mercado")
                    .setMessage("¿Quieres recibir avisos de compra y venta?")
                    .setPositiveButton("Activar", (a, b) -> enable())
                    .setNegativeButton("Ahora no", null)
                    .show();
              }
            })
        .show();
  }

  void enable() {
    p.edit().putBoolean("alerts", true).apply();
    if (Build.VERSION.SDK_INT >= 33
        && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != 0)
      requestPermissions(new String[] {"android.permission.POST_NOTIFICATIONS"}, 1);
    else if (!allowed(this))
      startActivity(
          new Intent("android.settings.APP_NOTIFICATION_SETTINGS")
              .putExtra("android.provider.extra.APP_PACKAGE", getPackageName()));
  }

  void menu(View anchor) {
    PopupMenu menu = new PopupMenu(this, anchor);
    for (String s : new String[] {"Ajustes y avisos", "Introducción", "Acerca de"})
      menu.getMenu().add(s);
    menu.setOnMenuItemClickListener(
        item -> {
          String title = item.getTitle().toString();
          if (title.startsWith("Ajustes")) settings();
          else if (title.startsWith("Intro")) intro();
          else
            new AlertDialog.Builder(this)
                .setTitle("VelaGod 2.0")
                .setMessage(
                    "Patrón DXY y BTC de @GustavoBolsa y @MengerMindOpnr. Datos de Yahoo Finance,"
                        + " FRED, BCE y Coinbase.\n\n"
                        + legal)
                .setPositiveButton("Cerrar", null)
                .show();
          return true;
        });
    menu.show();
  }

  void settings() {
    LinearLayout l = box(false);
    l.setPadding(dp(22), dp(10), dp(22), dp(10));
    int[] th = thresholds(this);
    int[] values = {p.getInt("dollar", 8), th[0], th[1]};
    SeekBar[] sliders = new SeekBar[3];
    for (int i = 0; i < 3; i++) {
      int j = i;
      TextView title = label("", 16, muted);
      l.addView(title);
      SeekBar s = sliders[i] = new SeekBar(this);
      s.setMin(i == 0 ? 4 : 40);
      s.setMax(i == 0 ? 20 : 85);
      s.setMinimumHeight(dp(48));
      s.setOnSeekBarChangeListener(
          new SeekBar.OnSeekBarChangeListener() {
            public void onProgressChanged(SeekBar s, int v, boolean user) {
              values[j] = v;
              title.setText(
                  j == 0
                      ? "Dólar fuerte   " + num(v / 2.0) + " %"
                      : (j == 1 ? "Compra   " : "Venta   ") + v + " puntos");
              s.setContentDescription(title.getText());
            }

            public void onStartTrackingTouch(SeekBar s) {}

            public void onStopTrackingTouch(SeekBar s) {}
          });
      s.setProgress(values[i] == s.getMin() ? s.getMax() : s.getMin());
      s.setProgress(i == 0 ? p.getInt("dollar", 8) : th[i - 1]);
      l.addView(s);
    }
    TextView reset =
        button(
            "Restablecer valores",
            () -> {
              sliders[0].setProgress(8);
              sliders[1].setProgress(60);
              sliders[2].setProgress(60);
            });

    l.addView(reset);
    Switch sw = new Switch(this);
    sw.setText("Avisos de mercado");
    sw.setChecked(p.getBoolean("alerts", false) && allowed(this));
    sw.setMinimumHeight(dp(48));
    l.addView(sw);
    TextView test =
        button(
            "Enviar aviso de prueba",
            () -> {
              if (allowed(this))
                send(this, tab == 1 ? 1 : 0, "Prueba de VelaGod", "Toca para abrir la app.");
              else {
                sw.setChecked(true);
                enable();
              }
            });

    l.addView(test);
    if (p.contains("last"))
      l.addView(label(p.getString("last", "") + " · " + relative(p.getLong("sent", 0)), 14, muted));
    ScrollView sv = new ScrollView(this);
    sv.addView(l);
    new AlertDialog.Builder(this)
        .setTitle("Ajustes y avisos")
        .setView(sv)
        .setNegativeButton("Cancelar", null)
        .setPositiveButton(
            "Guardar",
            (a, b) -> {
              synchronized (Refresh.class) {
                boolean changed =
                    values[0] != p.getInt("dollar", 8) || values[1] != th[0] || values[2] != th[1];
                p.edit()
                    .putInt("dollar", values[0])
                    .putInt("buy", values[1])
                    .putInt("sell", values[2])
                    .putBoolean("alerts", sw.isChecked())
                    .apply();
                if (changed) evaluate(this, read(this), true);
              }
              if (sw.isChecked()) enable();
              render(true);
            })
        .show();
  }

  void render(boolean keep) {
    int y = keep && scroll != null ? scroll.getScrollY() : 0;
    root.removeAllViews();
    LinearLayout bar = box(true);
    bar.setPadding(dp(18), 0, dp(6), 0);
    TextView title = label(tabs[tab], 25, ink);
    equal(bar, title);
    TextView reload = button(busy ? "…" : "↻", () -> refresh(true));
    reload.setTextSize(26);
    reload.setContentDescription("Actualizar");
    bar.addView(reload);
    TextView more = button("•••", () -> {});
    more.setContentDescription("Menú");
    more.setOnClickListener(this::menu);
    bar.addView(more);
    root.addView(bar);
    scroll =
        new ScrollView(this) {
          float start;

          public boolean dispatchTouchEvent(MotionEvent e) {
            if (e.getActionMasked() == 0) start = getScrollY() == 0 ? e.getY() : Float.MAX_VALUE;
            if (e.getActionMasked() == 1 && e.getY() - start > dp(95))
              handler.post(() -> refresh(true));
            return super.dispatchTouchEvent(e);
          }
        };
    body = box(false);
    body.setPadding(dp(14), 0, dp(14), dp(18));
    scroll.addView(body);
    root.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
    if (p.getBoolean("failed", false))
      body.addView(
          label(
              "Sin actualización. "
                  + (m.time > 0
                      ? "Se muestran los datos guardados."
                      : "Comprueba la conexión e inténtalo de nuevo."),
              15,
              red));
    if (m.time == 0) {
      group(busy ? "Descargando el histórico…" : "Sin datos");
      if (busy) section.addView(new ProgressBar(this));
      else section.addView(button("Reintentar", () -> refresh(true)));
    } else {
      data = rows(this, m);
      Row r = data.get(data.size() - 1);
      body.addView(
          label("Actualizado " + relative(m.time) + (busy ? " · Actualizando…" : ""), 14, muted));
      if (m.altD || m.altB)
        body.addView(
            label(
                "Fuente alternativa"
                    + (m.altD ? " · DXY del BCE" : "")
                    + (m.altB ? " · BTC de Coinbase" : ""),
                14,
                accent));
      if (m.oldFed && tab == 1)
        body.addView(
            label(
                m.f.isEmpty()
                    ? "FRED no disponible. Solo dólar."
                    : "FRED sin actualizar. Última serie guardada.",
                14,
                muted));
      if (tab == 3) charts();
      else if (tab == 4) history();
      else decision(r);
    }
    body.addView(label(legal, 13, muted));
    LinearLayout nav = box(true);
    nav.setBackground(shape(card, 25));
    nav.setPadding(dp(3), dp(4), dp(3), dp(4));
    String[] icons = {"↙", "↗", "◎", "▥", "◷"};
    for (int i = 0; i < 5; i++) {
      int k = i;
      TextView v =
          button(
              icons[i] + "\n" + tabs[i],
              () -> {
                tab = k;
                render(false);
              });
      v.setTextSize(12);
      v.setContentDescription(tabs[i]);
      v.setTextColor(i == tab ? accent : muted);
      v.setSelected(i == tab);
      if (i == tab) v.setBackground(shape(bg, 22));
      equal(nav, v);
    }
    root.addView(nav);
    ScrollView target = scroll;
    target.post(() -> target.scrollTo(0, y));
  }

  void decision(Row r) {
    int k = tab == 1 ? 1 : 0, th = thresholds(this)[k], lvl = level(r.score[k], th);
    group("Semana del " + date(r));
    if (r.date.plusWeeks(1).isAfter(LocalDate.now(ZoneOffset.UTC)))
      note("En curso · Señal provisional");
    section.addView(label(calls[k][lvl], 29, lvl >= 2 ? (k == 0 ? green : red) : accent));
    line((int) r.score[k] + " / 100   ·   Umbral " + th);
    if (lvl < 2) {
      int gap = (int) Math.ceil(th - r.score[k]);
      note(gap == 1 ? "Falta 1 punto" : "Faltan " + gap + " puntos");
    }
    line("BTC " + money(r.btc) + "   ·   DXY " + num(r.dxy));
    String[][] plans = {
      {
        "Espera a que el modelo detecte una zona de suelo.",
        "Vigila el cierre semanal y prepara las compras.",
        "Compras pequeñas y regulares. Refuerza si llega a " + (th + 10) + " puntos.",
        "Reparte la compra en tres o cuatro semanas."
      },
      {
        "El modelo no detecta un techo.",
        "Prepara los precios de venta y vigila la liquidez.",
        "Recoge beneficios por tramos.",
        "El modelo indica una zona de techo. Revisa los tramos alcanzados."
      }
    };
    line(plans[k][lvl]);
    if (k == 0 && r.state == 0)
      section.addView(
          label(
              "El dólar todavía aprieta. BTC puede seguir cayendo incluso en zona de compra.",
              15,
              red));
    if (k == 1) {
      group("Precio de venta recomendado");
      boolean pending = false;
      String plan = "";
      for (int i = 0; i < 3; i++) {
        double price = r.target(th + i * 10);
        String value =
            Double.isNaN(price)
                ? "Depende de la liquidez"
                : price == r.btc ? "Alcanzado" : money(price);
        if (!pending && price != r.btc) {
          section.addView(label(value, 24, accent));
          pending = true;
        }
        plan +=
            (i > 0 ? "\n" : "")
                + (i + 1)
                + "  ·  25 %  ·  "
                + (th + i * 10)
                + " puntos  ·  "
                + value;
      }
      if (!pending) line("Tres tramos alcanzados");
      line(plan);
      note("Con el dólar y la liquidez actuales. El 25 % restante queda en reserva.");
      line("Protección al cerrar por debajo de " + money(r.ma20) + " (media de 20 semanas).");
    }
    group("Qué mueve la señal");
    line(states[r.state] + " · " + pct(r.dollarChange) + " en 26 semanas");
    if (k == 1)
      line(
          Double.isNaN(r.deltaFed)
              ? "Liquidez · Solo dólar"
              : "Liquidez · Dólar y Fed · " + pct(r.deltaFed) + " en 13 semanas");
    line("BTC " + pct(r.btc / r.ath - 1) + " desde " + money(r.ath));
    line(num(r.btc / r.ma200) + " veces la media de 200 semanas (" + money(r.ma200) + ")");
    line("BTC en 26 semanas · " + pct(r.change));
    if (tab == 0) {
      group("Cuándo comprar");
      line(
          "1. El dólar gira tras una subida fuerte y cierra por debajo de su media de 13 semanas,"
              + " que también baja.");
      line("2. BTC ha caído desde máximos. La caída puntúa al completo al llegar al 70 %.");
      line("3. El precio se acerca a la media de 200 semanas.");
      group("Cuándo esperar");
      line(
          "Si el dólar sigue subiendo, BTC puede seguir cayendo. Cerca de máximos el riesgo de"
              + " comprar caro sigue siendo alto aunque el dólar baje.");
      section.addView(
          button(
              "Ver el desglose de la señal",
              () -> {
                tab = 2;
                render(false);
              }));
    } else {
      if (tab == 2) {
        line("Correlación a 52 semanas · " + num(correlation(data)));
        group("Qué hacer");
        line(
            r.dxy >= r.ma13
                ? "Vigila un cierre del DXY por debajo de " + num(r.ma13) + " con su media bajando."
                : "El DXY está por debajo de su media. Comprueba la pendiente y la valoración de"
                    + " BTC.");
      }
      group("Puntuación de " + (k == 0 ? "compra" : "venta"));
      String[][] names = {
        {"Giro del dólar", "Caída desde máximos", "Valoración", "Castigo reciente"},
        {"Liquidez", "Valoración", "Cerca de máximos", "Euforia"}
      };
      int[][] weights = {{35, 30, 20, 15}, {35, 30, 15, 20}};
      for (int i = 0; i < 4; i++) {
        double v = r.parts[k][i];
        line(names[k][i] + "   " + num(v) + " / " + weights[k][i]);
        ProgressBar pb = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        pb.setProgressTintList(ColorStateList.valueOf(accent));
        pb.setMax(1000);
        pb.setProgress((int) (v * 1000 / weights[k][i]));
        section.addView(pb);
      }
      if (k == 0) {
        group("Cuándo comprar");
        boolean rally = false;
        for (int i = data.size() - 40; i < data.size(); i++) rally |= data.get(i).band != 0;
        check(rally, "Rally fuerte del dólar en los últimos 9 meses");
        check(r.dxy < r.ma13, "DXY bajo su media de 13 semanas · " + num(r.ma13));
        check(r.ma13 < data.get(data.size() - 5).ma13, "Media del dólar bajando");
        check(r.btc <= r.ath * .5, "BTC al 50 % del máximo · " + money(r.ath * .5));
        check(r.btc <= r.ma200 * 1.2, "BTC hasta 1,2 veces su media · " + money(r.ma200 * 1.2));
      } else {
        group("Señales de techo");
        check(
            r.btc >= 2.5 * r.ma200,
            "BTC alcanza " + money(2.5 * r.ma200) + " (2,5 veces su media)");
        check(r.btc >= r.ath * .9, "A menos del 10 % del máximo · " + money(r.ath * .9));
        check(r.change >= .6, "Subida del 60 % en 26 semanas");
        check(r.state <= 1, "Dólar firme o al alza");
        if (Double.isFinite(r.deltaFed)) check(r.deltaFed < 0, "Cae la liquidez de la Fed");
        check(r.btc < r.ma20, "BTC pierde la media de 20 semanas");
      }
    }
    for (int i = data.size() - 1; i >= 0; i--) {
      Row a = data.get(i);
      if (a.signal[k]) {
        group("Última señal");
        line(date(a) + " · " + money(a.btc) + " · " + pct(r.btc / a.btc - 1) + " desde entonces");
        double year = forward(data, i)[1];
        note("Un año después · " + pct(year));
        break;
      }
    }
  }

  void history() {
    segments(
        new String[] {"Compras", "Ventas"},
        history,
        i -> {
          history = i;
          render(false);
        });
    List<Double> returns = new ArrayList<>();
    double sum = 0, drop = 0;
    int hits = 0, completed = 0, total = 0;
    for (int i = 0; i < data.size(); i++)
      if (data.get(i).signal[history]) {
        total++;
        double[] stats = forward(data, i);
        if (i + 1 < data.size()) {
          drop += stats[2];
          completed++;
        }
        if (Double.isFinite(stats[1])) {
          returns.add(stats[1]);
          sum += stats[1];
          if (history == 0 ? stats[1] > 0 : stats[1] < 0) hits++;
        }
      }
    group("Resumen histórico · " + total + " señales");
    int n = returns.size();
    if (n > 0) {
      Collections.sort(returns);
      line((history == 0 ? "En positivo" : "BTC más barato") + " al año · " + hits + " de " + n);
      line("Mediana a 52 semanas · " + pct((returns.get(n / 2) + returns.get((n - 1) / 2)) / 2));
      if (history == 0) line("Rentabilidad media · " + pct(sum / n));
    }
    if (history == 1 && completed > 0) line("Caída media evitada · " + pct(drop / completed));
    note(
        "Cruces desde abajo de "
            + thresholds(this)[history]
            + " puntos con al menos 26 semanas entre señales. Hay pocos ciclos y los resultados"
            + " pasados no garantizan los futuros.");
    int count = 0;
    for (int i = data.size() - 1; i >= 0; i--) {
      Row r = data.get(i);
      if (!r.signal[history]) continue;
      count++;
      group(date(r) + " · " + money(r.btc));
      note((int) r.score[history] + " puntos · DXY " + num(r.dxy));
      double[] v = forward(data, i);
      line("26 semanas   " + pct(v[0]) + "\n52 semanas   " + pct(v[1]));
      line(
          (history == 0 ? "Peor caída   " : "Caída evitada   ")
              + (i + 1 < data.size() ? pct(v[2]) : "Pendiente"));
      if (history == 1) line("Subida perdida   " + (i + 1 < data.size() ? pct(v[3]) : "Pendiente"));
      if (r.date.plusWeeks(52).isAfter(data.get(data.size() - 1).date))
        note("Provisional · Ventana incompleta");
    }
    if (count == 0) group("Aún no hay señales");
  }

  void charts() {
    int[] ranges = {0, 10, 5, 2};
    segments(
        new String[] {"Todo", "10 años", "5 años", "2 años"},
        years == 0 ? 0 : years == 10 ? 1 : years == 5 ? 2 : 3,
        i -> {
          years = ranges[i];
          selected = -1;
          render(false);
        });
    int first = years == 0 ? 0 : Math.max(0, data.size() - years * 52);
    if (selected < first || selected >= data.size()) selected = data.size() - 1;
    group("Semana seleccionada");
    TextView values = label("", 15, ink);
    section.addView(values);
    note(
        "Toca o mantén pulsado y desliza. Rojo indica dólar fuerte con BTC a la baja y gris con BTC"
            + " al alza. ▲ Compra   ▼ Venta");
    List<Plot> plots = new ArrayList<>();
    Runnable update =
        () -> {
          Row r = data.get(selected);
          values.setText(
              date(r)
                  + " · DXY "
                  + num(r.dxy)
                  + " · BTC "
                  + money(r.btc)
                  + "\nCompra "
                  + num(r.score[0])
                  + " · Venta "
                  + num(r.score[1])
                  + "\nFed "
                  + (Double.isFinite(r.fed) ? num(r.fed) + " mil M $" : "sin datos"));
          for (Plot v : plots) v.invalidate();
        };
    String[] titles = {
      "Índice del dólar",
      "Bitcoin · Escala logarítmica",
      "Liquidez neta de la Fed",
      "Puntuación de compra",
      "Puntuación de venta"
    };
    for (int i = 0; i < 5; i++) {
      group(titles[i]);
      if (i == 2 && m.f.isEmpty()) {
        note("Sin datos de FRED");
        continue;
      }
      Plot v = new Plot(this, i, first, update);
      plots.add(v);
      section.addView(v, new LinearLayout.LayoutParams(-1, dp(170)));
    }
    update.run();
    note("Correlación a 52 semanas · " + num(correlation(data)));
  }
}
