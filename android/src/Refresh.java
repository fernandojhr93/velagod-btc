package app.velagod;

import static app.velagod.Engine.*;

import android.app.*;
import android.app.job.*;
import android.content.*;
import java.util.*;
import java.util.concurrent.*;

public class Refresh extends JobService {
  static final ExecutorService queue = Executors.newSingleThreadExecutor();
  static final String channel = "mercado";

  static SharedPreferences prefs(Context c) {
    return c.getSharedPreferences("vela", MODE_PRIVATE);
  }

  static Market read(Context c) {
    try {
      return new Market(prefs(c).getString("market", ""));
    } catch (Exception e) {
      return new Market();
    }
  }

  static int[] thresholds(Context c) {
    return new int[] {prefs(c).getInt("buy", 60), prefs(c).getInt("sell", 60)};
  }

  static List<Row> rows(Context c, Market m) {
    return analyze(m.d, m.b, m.f, prefs(c).getInt("dollar", 8), thresholds(c));
  }

  static void schedule(Context c) {
    JobScheduler js = c.getSystemService(JobScheduler.class);
    if (js.getPendingJob(2) == null)
      js.schedule(
          new JobInfo.Builder(2, new ComponentName(c, Refresh.class))
              .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
              .setPeriodic(7200000L)
              .setPersisted(true)
              .build());
  }

  static boolean allowed(Context c) {
    NotificationManager nm = c.getSystemService(NotificationManager.class);
    return nm.areNotificationsEnabled()
        && nm.getNotificationChannel(channel).getImportance()
            != NotificationManager.IMPORTANCE_NONE;
  }

  static void send(Context c, int k, String title, String body) {
    Intent i =
        new Intent(c, Main.class).putExtra("tab", k).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP);
    PendingIntent p =
        PendingIntent.getActivity(
            c, k, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    Notification n =
        new Notification.Builder(c, channel)
            .setSmallIcon(R.drawable.notice)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(new Notification.BigTextStyle().bigText(body))
            .setContentIntent(p)
            .setAutoCancel(true)
            .build();
    c.getSystemService(NotificationManager.class).notify(k + 10, n);
  }

  static synchronized void evaluate(Context c, Market m, boolean reset) {
    if (m.time == 0) return;
    SharedPreferences p = prefs(c);
    SharedPreferences.Editor out = p.edit();
    List<Row> list = rows(c, m);
    Row r = list.get(list.size() - 1);
    boolean enabled = !reset && p.getBoolean("alerts", false) && allowed(c);
    long now = System.currentTimeMillis();
    int prior = p.getInt("state", -1);
    boolean turn = enabled && prior >= 0 && prior != 4 && r.state == 4;
    if (!turn) out.putInt("state", r.state);
    for (int k = 0; k < 2; k++) {
      int th = thresholds(c)[k], old = p.getInt("level" + k, -1);
      int next = reset ? level(r.score[k], th) : announced(r.score[k], th, old);
      String event = event(old, next), key = k + "." + event;
      boolean due = enabled && event != null && now - p.getLong(key, 0) >= 259200000L;
      boolean dollar = k == 0 && turn && now - p.getLong("turn", 0) >= 259200000L;
      if (due || dollar) {
        String title =
            due
                ? (event.equals("salida")
                    ? "Fin de la zona de " + (k == 0 ? "compra" : "venta")
                    : calls[k][next])
                : "El dólar gira tras su rally";
        String body =
            (int) r.score[k]
                + "/100 · BTC "
                + Math.round(r.btc)
                + " $ · DXY "
                + String.format(Locale.FRANCE, "%.2f", r.dxy);
        if (dollar && due) body += ". El dólar ha girado.";
        if (k == 1)
          for (int j = 0; j < 3; j++) {
            double target = r.target(th + j * 10);
            if (target > r.btc) {
              body += ". Siguiente tramo a " + Math.round(target) + " $.";
              break;
            }
          }
        send(c, k, title, body);
        out.putString("last", title).putLong("sent", now);
        if (due) out.putLong(key, now);
        if (dollar) out.putLong("turn", now).putInt("state", r.state);
      }
      if (!enabled || event == null || due) out.putInt("level" + k, next);
    }
    out.apply();
  }

  static boolean update(Context c, boolean force) {
    Market old = read(c);
    if (!force
        && System.currentTimeMillis() - old.time < 600000
        && !prefs(c).getBoolean("failed", false)) return true;
    try {
      Market fresh = Market.fetch(old);
      if (rows(c, fresh).size() < 400) throw new IllegalStateException();
      if (!prefs(c).edit().putString("market", fresh.save()).putBoolean("failed", false).commit())
        return false;
      evaluate(c, fresh, false);
      return true;
    } catch (Exception e) {
      prefs(c).edit().putBoolean("failed", true).apply();
      return false;
    }
  }

  private Future<?> job;

  public boolean onStartJob(JobParameters params) {
    job =
        queue.submit(
            () -> {
              boolean ok = update(this, false);
              if (!Thread.currentThread().isInterrupted()) jobFinished(params, !ok);
            });
    return true;
  }

  public boolean onStopJob(JobParameters params) {
    if (job != null) job.cancel(true);
    return true;
  }
}
