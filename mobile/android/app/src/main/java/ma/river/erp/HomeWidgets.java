package ma.river.erp;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.text.format.DateFormat;
import android.view.View;
import android.webkit.CookieManager;
import android.widget.RemoteViews;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * What the home-screen widgets share: the session they read with, the
 * snapshot they keep, and how a snapshot is drawn.
 *
 * The widgets read the RIVER server this phone chose (ServerStore) with
 * the WebView's own session cookie, so they see exactly what the signed-in
 * person sees on the dashboard: the server composes each snapshot from the
 * dashboard widget's own source and gates
 * (GET /api/mobile/home-widgets/{key}). Nothing is stored here but the
 * widget's chosen key, the last snapshot (shown offline) and the context the
 * page pushes (company, language, quick-action tiles).
 */
final class HomeWidgets {

    static final String PREFS = "river_widgets";
    static final String ACTION_REFRESH = "ma.river.erp.WIDGET_REFRESH";

    private static final int[] LINE_IDS = { R.id.line1, R.id.line2, R.id.line3, R.id.line4, R.id.line5 };
    private static final int[] LABEL_IDS = { R.id.line1_label, R.id.line2_label, R.id.line3_label, R.id.line4_label, R.id.line5_label };
    private static final int[] VALUE_IDS = { R.id.line1_value, R.id.line2_value, R.id.line3_value, R.id.line4_value, R.id.line5_value };

    private HomeWidgets() {}

    static SharedPreferences prefs(Context ctx) {
        return ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    // ------------------------------------------------------------ context

    /** Pushed by the page (RiverShell.setWidgetContext). */
    static void saveContext(Context ctx, String companyId, String locale, String quickActions) {
        SharedPreferences.Editor e = prefs(ctx).edit();
        e.putString("company_id", companyId);
        e.putString("locale", locale);
        if (quickActions != null) e.putString("quick_actions", quickActions);
        e.apply();
    }

    /**
     * The blocks chosen for a placed widget, in the chosen order. Stored as
     * « treasury,revenue_month » (a widget placed before blocks existed has
     * one key and reads the same).
     */
    /** The ready-made widgets' blocks, by provider class (until reconfigured). */
    static final java.util.Map<String, String[]> PRESETS = new java.util.HashMap<>();
    static {
        PRESETS.put(RiverAgendaWidget.class.getName(), new String[] { "agenda" });
        PRESETS.put(RiverTasksWidget.class.getName(), new String[] { "my_tasks" });
        PRESETS.put(RiverDueWidget.class.getName(), new String[] { "upcoming_due" });
        PRESETS.put(RiverRevenueWidget.class.getName(), new String[] { "revenue_month", "income_trend" });
        PRESETS.put(RiverTreasuryWidget.class.getName(), new String[] { "treasury" });
    }

    /** Every provider showing RIVER blocks: the configurable one and the presets. */
    static final Class<?>[] DATA_PROVIDERS = {
        RiverWidgetProvider.class, RiverAgendaWidget.class, RiverTasksWidget.class, RiverDueWidget.class, RiverRevenueWidget.class, RiverTreasuryWidget.class
    };

    static List<String> keysOf(Context ctx, int widgetId) {
        String s = prefs(ctx).getString("key_" + widgetId, null);
        List<String> out = new ArrayList<>();
        if (s == null) {
            // A ready-made widget shows its preset blocks until reconfigured.
            try {
                android.appwidget.AppWidgetProviderInfo info = AppWidgetManager.getInstance(ctx).getAppWidgetInfo(widgetId);
                String[] preset = info != null && info.provider != null ? PRESETS.get(info.provider.getClassName()) : null;
                if (preset != null) java.util.Collections.addAll(out, preset);
            } catch (RuntimeException ignored) { /* no widget host info: nothing preset */ }
            return out;
        }
        for (String k : s.split(",")) if (!k.trim().isEmpty()) out.add(k.trim());
        return out;
    }

    static void setKeys(Context ctx, int widgetId, List<String> keys) {
        SharedPreferences.Editor e = prefs(ctx).edit().putString("key_" + widgetId, String.join(",", keys));
        dropSnapshots(ctx, e, widgetId);
        e.apply();
    }

    static void forget(Context ctx, int widgetId) {
        SharedPreferences.Editor e = prefs(ctx).edit().remove("key_" + widgetId);
        dropSnapshots(ctx, e, widgetId);
        e.apply();
    }

    private static void dropSnapshots(Context ctx, SharedPreferences.Editor e, int widgetId) {
        String prefix = "snap_" + widgetId;
        for (String k : prefs(ctx).getAll().keySet()) {
            if (k.equals(prefix) || k.startsWith(prefix + "_")) e.remove(k);
        }
    }

    // --------------------------------------------------------------- read

    static final class Result {
        final int status;          // HTTP status; 0 = no network / no server; -1 = not the widget API (old server)
        final JSONObject body;
        Result(int status, JSONObject body) { this.status = status; this.body = body; }
        boolean ok() { return status >= 200 && status < 300 && body != null; }
    }

    /** GET {server}/api{path} with the WebView's session. Call off the main thread. */
    static Result fetch(Context ctx, String path) {
        String origin = ServerStore.get(ctx);
        if (origin == null) return new Result(0, null);
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(origin + "/api" + path).openConnection();
            c.setConnectTimeout(8000);
            c.setReadTimeout(8000);
            c.setInstanceFollowRedirects(false);
            String cookie = CookieManager.getInstance().getCookie(origin);
            if (cookie != null) c.setRequestProperty("Cookie", cookie);
            // Sanctum's stateful session: a request from the app's own origin.
            c.setRequestProperty("Referer", origin + "/");
            c.setRequestProperty("Origin", origin);
            c.setRequestProperty("Accept", "application/json");
            c.setRequestProperty("X-Requested-With", "XMLHttpRequest");
            SharedPreferences p = prefs(ctx);
            String company = p.getString("company_id", null);
            if (company != null && !company.isEmpty()) c.setRequestProperty("X-Company-Id", company);
            String locale = p.getString("locale", null);
            if (locale != null && !locale.isEmpty()) {
                c.setRequestProperty("X-Locale", locale);
                c.setRequestProperty("Accept-Language", locale);
            }
            int status = c.getResponseCode();
            JSONObject body = null;
            if (status >= 200 && status < 300) {
                try (InputStream in = c.getInputStream()) {
                    ByteArrayOutputStream out = new ByteArrayOutputStream();
                    byte[] buf = new byte[8192];
                    int n;
                    while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                    try {
                        body = new JSONObject(out.toString(StandardCharsets.UTF_8.name()));
                    } catch (org.json.JSONException notJson) {
                        // 2xx but a web page: the server answers this path
                        // with its SPA, i.e. it predates the widget API.
                        return new Result(-1, null);
                    }
                }
            }
            return new Result(status, body);
        } catch (Exception e) {
            return new Result(0, null);
        } finally {
            if (c != null) c.disconnect();
        }
    }

    // ------------------------------------------------------------- render

    /** Why a block could not be read now, worst first; null when it was. */
    private static String noteFor(Context ctx, int status) {
        if (status == -1) return ctx.getString(R.string.widget_server_outdated);
        if (status == 401 || status == 419) return ctx.getString(R.string.widget_signed_out);
        return ctx.getString(R.string.widget_offline);
    }

    private static int severity(int status) {
        if (status == -1) return 3;
        if (status == 401 || status == 419) return 2;
        return 1;
    }

    /** Fetches every chosen block and draws them (each falls back to its last snapshot). */
    static void refresh(Context ctx, AppWidgetManager mgr, int widgetId) {
        List<String> keys = keysOf(ctx, widgetId);
        if (keys.isEmpty()) {
            mgr.updateAppWidget(widgetId, message(ctx, widgetId, ctx.getString(R.string.widget_config_title)));
            return;
        }
        if (ServerStore.get(ctx) == null) {
            mgr.updateAppWidget(widgetId, message(ctx, widgetId, ctx.getString(R.string.widget_no_server)));
            return;
        }
        List<JSONObject> snaps = new ArrayList<>();
        int worst = 0;
        String note = null;
        boolean refused = false;
        for (String key : keys) {
            Result r = fetch(ctx, "/mobile/home-widgets/" + Uri.encode(key));
            if (r.ok()) {
                snaps.add(r.body);
                prefs(ctx).edit().putString(snapKey(widgetId, key), r.body.toString()).apply();
                continue;
            }
            if (r.status == 403 || r.status == 404) { refused = true; continue; }
            JSONObject old = cached(ctx, widgetId, key);
            if (old != null) snaps.add(old);
            if (severity(r.status) > worst) { worst = severity(r.status); note = noteFor(ctx, r.status); }
        }
        if (snaps.isEmpty()) {
            mgr.updateAppWidget(widgetId, message(ctx, widgetId,
                note != null ? note : ctx.getString(refused ? R.string.widget_refused : R.string.widget_loading)));
            return;
        }
        mgr.updateAppWidget(widgetId, render(ctx, mgr, widgetId, snaps, note));
    }

    private static String snapKey(int widgetId, String key) {
        return "snap_" + widgetId + "_" + key;
    }

    private static JSONObject cached(Context ctx, int widgetId, String key) {
        String s = prefs(ctx).getString(snapKey(widgetId, key), null);
        if (s == null) s = prefs(ctx).getString("snap_" + widgetId, null); // a widget from before blocks
        if (s == null) return null;
        try {
            JSONObject o = new JSONObject(s);
            return key.equals(o.optString("key", key)) ? o : null;
        } catch (Exception e) { return null; }
    }

    /** The cached snapshots at once (no network), e.g. right after placing. */
    static void drawCached(Context ctx, AppWidgetManager mgr, int widgetId) {
        List<JSONObject> snaps = new ArrayList<>();
        for (String key : keysOf(ctx, widgetId)) {
            JSONObject o = cached(ctx, widgetId, key);
            if (o != null) snaps.add(o);
        }
        mgr.updateAppWidget(widgetId, snaps.isEmpty()
            ? message(ctx, widgetId, ctx.getString(R.string.widget_loading))
            : render(ctx, mgr, widgetId, snaps, null));
    }

    private static String foot(Context ctx, String note) {
        return note != null ? note
            : ctx.getString(R.string.widget_updated, DateFormat.getTimeFormat(ctx).format(new Date()));
    }

    /**
     * Android 12+: every block in a scrolling list (RemoteCollectionItems,
     * no service). Older Android: the first block, in the single layout.
     */
    private static RemoteViews render(Context ctx, AppWidgetManager mgr, int widgetId, List<JSONObject> snaps, String note) {
        int chartW = chartWidth(ctx, mgr, widgetId);
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return draw(ctx, widgetId, snaps.get(0), note, chartW);
        }
        RemoteViews v = new RemoteViews(ctx.getPackageName(), R.layout.widget_stack);
        v.setOnClickPendingIntent(android.R.id.background, openApp(ctx, widgetId, null));
        v.setOnClickPendingIntent(R.id.refresh, refreshIntent(ctx, widgetId));
        v.setTextViewText(R.id.header, snaps.size() == 1
            ? snaps.get(0).optString("title", ctx.getString(R.string.app_name))
            : ctx.getString(R.string.widget_data_label));
        v.setTextViewText(R.id.message, foot(ctx, note));

        Intent template = new Intent(ctx, MainActivity.class)
            .setAction(Intent.ACTION_VIEW)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        v.setPendingIntentTemplate(R.id.list, PendingIntent.getActivity(ctx, 30_000 + widgetId, template,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE));

        RemoteViews.RemoteCollectionItems.Builder items = new RemoteViews.RemoteCollectionItems.Builder()
            .setHasStableIds(true)
            .setViewTypeCount(1);
        for (int i = 0; i < snaps.size(); i++) {
            JSONObject s = snaps.get(i);
            RemoteViews row = new RemoteViews(ctx.getPackageName(), R.layout.widget_section);
            fill(ctx, row, s, chartW, snaps.size() > 1);
            String link = s.optString("link", "");
            Intent fillIn = new Intent()
                .setData(Uri.parse("river-widget://open/" + widgetId + "/" + i + "/" + Uri.encode(link)));
            if (!link.isEmpty()) fillIn.putExtra(RiverShellPlugin.EXTRA_OPEN_URL, link);
            row.setOnClickFillInIntent(R.id.section, fillIn);
            items.addItem(i, row);
        }
        v.setRemoteAdapter(R.id.list, items.build());
        return v;
    }

    /** The chart's pixel width: the widget's current width minus its padding (capped, bitmaps are shipped). */
    private static int chartWidth(Context ctx, AppWidgetManager mgr, int widgetId) {
        Bundle o = mgr.getAppWidgetOptions(widgetId);
        int dp = o != null ? o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0) : 0;
        if (dp <= 0) dp = 280;
        float d = ctx.getResources().getDisplayMetrics().density;
        return Math.max(80, Math.min(720, Math.round((dp - 32) * d)));
    }

    private static PendingIntent refreshIntent(Context ctx, int widgetId) {
        Intent refresh = new Intent(ctx, RiverWidgetProvider.class)
            .setAction(ACTION_REFRESH)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId);
        return PendingIntent.getBroadcast(ctx, widgetId, refresh,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private static RemoteViews base(Context ctx, int widgetId, String link) {
        RemoteViews v = new RemoteViews(ctx.getPackageName(), R.layout.widget_data);
        v.setOnClickPendingIntent(android.R.id.background, openApp(ctx, widgetId, link));
        v.setOnClickPendingIntent(R.id.refresh, refreshIntent(ctx, widgetId));
        return v;
    }

    static RemoteViews message(Context ctx, int widgetId, String text) {
        RemoteViews v = base(ctx, widgetId, null);
        v.setViewVisibility(R.id.value, View.GONE);
        v.setViewVisibility(R.id.caption, View.GONE);
        v.setViewVisibility(R.id.chart, View.GONE);
        for (int id : LINE_IDS) v.setViewVisibility(id, View.GONE);
        v.setTextViewText(R.id.message, text);
        v.setViewVisibility(R.id.message, View.VISIBLE);
        return v;
    }

    static RemoteViews draw(Context ctx, int widgetId, JSONObject s, String note, int chartW) {
        RemoteViews v = base(ctx, widgetId, s.optString("link", null));
        fill(ctx, v, s, chartW, false);
        v.setTextViewText(R.id.message, foot(ctx, note));
        v.setViewVisibility(R.id.message, View.VISIBLE);
        return v;
    }

    /** One block's title, figure, caption, chart and lines into a layout with the widget_data ids. */
    private static void fill(Context ctx, RemoteViews v, JSONObject s, int chartW, boolean compact) {
        v.setTextViewText(R.id.title, s.optString("title", ctx.getString(R.string.app_name)));
        String value = s.optString("value", "");
        v.setTextViewText(R.id.value, value);
        v.setViewVisibility(R.id.value, value.isEmpty() || "null".equals(value) ? View.GONE : View.VISIBLE);
        String caption = s.isNull("caption") ? "" : s.optString("caption", "");
        v.setTextViewText(R.id.caption, caption);
        v.setViewVisibility(R.id.caption, caption.isEmpty() ? View.GONE : View.VISIBLE);

        JSONObject chart = s.optJSONObject("chart");
        float d = ctx.getResources().getDisplayMetrics().density;
        Bitmap bmp = chart != null ? WidgetChart.render(ctx, chart, chartW, Math.round((compact ? 52 : 60) * d)) : null;
        if (bmp != null) {
            v.setImageViewBitmap(R.id.chart, bmp);
            v.setViewVisibility(R.id.chart, View.VISIBLE);
        } else {
            v.setViewVisibility(R.id.chart, View.GONE);
        }

        JSONArray lines = s.optJSONArray("lines");
        // In a list of blocks, a block with a chart keeps three lines: the chart says the rest.
        int max = compact && bmp != null ? 3 : LINE_IDS.length;
        for (int i = 0; i < LINE_IDS.length; i++) {
            JSONObject line = lines != null && i < max ? lines.optJSONObject(i) : null;
            if (line == null) { v.setViewVisibility(LINE_IDS[i], View.GONE); continue; }
            v.setViewVisibility(LINE_IDS[i], View.VISIBLE);
            v.setTextViewText(LABEL_IDS[i], line.optString("label", ""));
            v.setTextViewText(VALUE_IDS[i], line.isNull("value") ? "" : line.optString("value", ""));
            v.setTextColor(VALUE_IDS[i], ctx.getColor(toneColor(line.isNull("tone") ? null : line.optString("tone"))));
        }
    }

    private static int toneColor(String tone) {
        if ("danger".equals(tone)) return R.color.widget_danger;
        if ("warning".equals(tone)) return R.color.widget_warning;
        if ("success".equals(tone)) return R.color.widget_success;
        return R.color.widget_ink;
    }

    /** Opens the app on `link` (a path of the RIVER instance), or where it was. */
    static PendingIntent openApp(Context ctx, int requestCode, String link) {
        Intent open = new Intent(ctx, MainActivity.class)
            .setAction(Intent.ACTION_VIEW)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .setData(Uri.parse("river-widget://open/" + requestCode + "/" + (link != null ? Uri.encode(link) : "")));
        if (link != null && !link.isEmpty()) open.putExtra(RiverShellPlugin.EXTRA_OPEN_URL, link);
        return PendingIntent.getActivity(ctx, requestCode, open,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    /** Every placed RIVER widget, of every kind, redrawn (after the page pushed new context). */
    static void requestUpdateAll(Context ctx) {
        AppWidgetManager mgr = AppWidgetManager.getInstance(ctx);
        List<Class<?>> all = new ArrayList<>(java.util.Arrays.asList(DATA_PROVIDERS));
        all.add(QuickActionsWidgetProvider.class);
        for (Class<?> cls : all) {
            int[] ids = mgr.getAppWidgetIds(new ComponentName(ctx, cls));
            if (ids.length == 0) continue;
            Intent i = new Intent(ctx, cls)
                .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids);
            ctx.sendBroadcast(i);
        }
    }
}
