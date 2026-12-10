package ma.river.erp;

import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.util.Base64;
import android.view.View;
import android.widget.RemoteViews;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * « Actions rapides » on the home screen: the dashboard's Quick actions
 * tiles for the signed-in person (the page computes them from its own
 * rights — utils/quickActionTiles.js — and pushes them with their icons
 * drawn from the app's icon registry). A tap opens the app on that page.
 */
public class QuickActionsWidgetProvider extends AppWidgetProvider {

    private static final int[] SLOT = { R.id.slot1, R.id.slot2, R.id.slot3, R.id.slot4, R.id.slot5, R.id.slot6, R.id.slot7, R.id.slot8 };
    private static final int[] ICON = { R.id.slot1_icon, R.id.slot2_icon, R.id.slot3_icon, R.id.slot4_icon, R.id.slot5_icon, R.id.slot6_icon, R.id.slot7_icon, R.id.slot8_icon };
    private static final int[] LABEL = { R.id.slot1_label, R.id.slot2_label, R.id.slot3_label, R.id.slot4_label, R.id.slot5_label, R.id.slot6_label, R.id.slot7_label, R.id.slot8_label };

    @Override
    public void onUpdate(Context ctx, AppWidgetManager mgr, int[] ids) {
        for (int id : ids) mgr.updateAppWidget(id, build(ctx, id));
    }

    static RemoteViews build(Context ctx, int widgetId) {
        RemoteViews v = new RemoteViews(ctx.getPackageName(), R.layout.widget_actions);
        v.setOnClickPendingIntent(android.R.id.background, HomeWidgets.openApp(ctx, 10_000 + widgetId, null));
        JSONArray tiles = null;
        try {
            String s = HomeWidgets.prefs(ctx).getString("quick_actions", null);
            if (s != null) tiles = new JSONArray(s);
        } catch (Exception ignored) { }
        int n = tiles != null ? Math.min(tiles.length(), SLOT.length) : 0;
        int ink = ctx.getColor(R.color.widget_ink);
        for (int i = 0; i < SLOT.length; i++) {
            JSONObject t = i < n ? tiles.optJSONObject(i) : null;
            if (t == null) { v.setViewVisibility(SLOT[i], n == 0 ? View.GONE : View.INVISIBLE); continue; }
            v.setViewVisibility(SLOT[i], View.VISIBLE);
            v.setTextViewText(LABEL[i], t.optString("label"));
            Bitmap icon = decode(t.optString("icon", null));
            if (icon != null) {
                v.setImageViewBitmap(ICON[i], icon);
                v.setInt(ICON[i], "setColorFilter", ink);
                v.setViewVisibility(ICON[i], View.VISIBLE);
            } else {
                v.setViewVisibility(ICON[i], View.GONE);
            }
            v.setOnClickPendingIntent(SLOT[i], HomeWidgets.openApp(ctx, 20_000 + widgetId * 16 + i, t.optString("url", null)));
        }
        v.setViewVisibility(R.id.message, n == 0 ? View.VISIBLE : View.GONE);
        return v;
    }

    private static Bitmap decode(String dataUrl) {
        if (dataUrl == null || dataUrl.isEmpty()) return null;
        try {
            int comma = dataUrl.indexOf(',');
            byte[] b = Base64.decode(comma >= 0 ? dataUrl.substring(comma + 1) : dataUrl, Base64.DEFAULT);
            return BitmapFactory.decodeByteArray(b, 0, b.length);
        } catch (Exception e) {
            return null;
        }
    }
}
