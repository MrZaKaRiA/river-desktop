package ma.river.erp;

import android.app.Activity;
import android.appwidget.AppWidgetManager;
import android.content.Intent;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.style.ForegroundColorSpan;
import android.text.style.RelativeSizeSpan;
import android.text.style.StyleSpan;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executors;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * « Choisir un widget » — shown when a RIVER widget is placed (and on
 * reconfigure). Lists what the server says THIS person may see
 * (GET /api/mobile/home-widgets); nothing is listed from the app itself.
 * Several blocks may be ticked: the widget shows them in the order they
 * were ticked (the number before each title). Reconfiguring starts from the
 * blocks already shown.
 */
public class RiverWidgetConfigActivity extends Activity {

    private int widgetId = AppWidgetManager.INVALID_APPWIDGET_ID;
    private TextView status;
    private ListView list;
    private Button open;
    private Button done;
    /** The ticked keys, in the order they were ticked. */
    private final List<String> chosen = new ArrayList<>();

    @Override
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        setResult(RESULT_CANCELED);
        Bundle extras = getIntent().getExtras();
        if (extras != null) widgetId = extras.getInt(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId);
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) { finish(); return; }
        setTitle(R.string.widget_config_title);

        int pad = Math.round(16 * getResources().getDisplayMetrics().density);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(pad, pad, pad, pad);
        status = new TextView(this);
        status.setText(R.string.widget_config_loading);
        status.setPadding(0, 0, 0, pad / 2);
        root.addView(status);
        open = new Button(this);
        open.setText(R.string.widget_config_open);
        open.setVisibility(View.GONE);
        open.setOnClickListener(v -> {
            startActivity(new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            finish();
        });
        root.addView(open);
        list = new ListView(this);
        root.addView(list, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
        done = new Button(this);
        done.setText(R.string.widget_config_done);
        done.setVisibility(View.GONE);
        done.setOnClickListener(v -> {
            if (chosen.isEmpty()) { status.setText(R.string.widget_config_pick_one); return; }
            save();
        });
        root.addView(done);
        chosen.addAll(HomeWidgets.keysOf(this, widgetId));
        setContentView(root);
        boolean night = (getResources().getConfiguration().uiMode & android.content.res.Configuration.UI_MODE_NIGHT_MASK)
            == android.content.res.Configuration.UI_MODE_NIGHT_YES;
        if (!night && android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R && getWindow().getInsetsController() != null) {
            getWindow().getInsetsController().setSystemBarsAppearance(
                android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS,
                android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS);
        }
        // Edge-to-edge (targetSdk 36): keep the content clear of the bars.
        root.setOnApplyWindowInsetsListener((v, insets) -> {
            android.graphics.Insets bars = insets.getInsets(android.view.WindowInsets.Type.systemBars());
            v.setPadding(pad + bars.left, pad + bars.top, pad + bars.right, pad + bars.bottom);
            return insets;
        });

        if (ServerStore.get(this) == null) { needApp(getString(R.string.widget_no_server)); return; }
        Executors.newSingleThreadExecutor().execute(this::load);
    }

    private void needApp(String text) {
        status.setText(text);
        open.setVisibility(View.VISIBLE);
    }

    private void load() {
        HomeWidgets.Result r = HomeWidgets.fetch(this, "/mobile/home-widgets");
        runOnUiThread(() -> {
            if (isFinishing()) return;
            if (r.status == 401 || r.status == 419) { needApp(getString(R.string.widget_signed_out)); return; }
            if (r.status == -1) { needApp(getString(R.string.widget_server_outdated)); return; }
            if (!r.ok()) { needApp(getString(R.string.widget_offline)); return; }
            JSONArray all = r.body.optJSONArray("widgets");
            List<JSONObject> items = new ArrayList<>();
            for (int i = 0; all != null && i < all.length(); i++) {
                JSONObject w = all.optJSONObject(i);
                if (w != null && w.optBoolean("available", false)) items.add(w);
            }
            if (items.isEmpty()) { status.setText(R.string.widget_config_none); return; }
            status.setText(R.string.widget_config_hint);
            // A block no longer offered (role changed, module off) leaves the choice.
            List<String> offered = new ArrayList<>();
            for (JSONObject w : items) offered.add(w.optString("key"));
            chosen.retainAll(offered);
            int muted = getColor(R.color.widget_muted);
            int pad = Math.round(16 * getResources().getDisplayMetrics().density);
            int vpad = Math.round(10 * getResources().getDisplayMetrics().density);
            ArrayAdapter<JSONObject> adapter = new ArrayAdapter<JSONObject>(this, 0, items) {
                @Override
                public View getView(int pos, View convert, ViewGroup parent) {
                    // Our own row: text on the full width, the box always at the end
                    // (the framework's checked row re-measured on every tick).
                    LinearLayout row = (LinearLayout) convert;
                    if (row == null) {
                        row = new LinearLayout(getContext());
                        row.setOrientation(LinearLayout.HORIZONTAL);
                        row.setGravity(android.view.Gravity.CENTER_VERTICAL);
                        row.setPadding(pad, vpad, pad, vpad);
                        TextView text = new TextView(getContext());
                        text.setTextSize(16);
                        text.setTextColor(getColor(R.color.widget_ink));
                        row.addView(text, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
                        android.widget.CheckBox box = new android.widget.CheckBox(getContext());
                        box.setClickable(false);
                        box.setFocusable(false);
                        row.addView(box, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
                    }
                    JSONObject w = getItem(pos);
                    int rank = chosen.indexOf(w.optString("key"));
                    SpannableStringBuilder t = new SpannableStringBuilder();
                    t.append(rank >= 0 ? (rank + 1) + " · " : "").append(w.optString("title"));
                    t.setSpan(new StyleSpan(android.graphics.Typeface.BOLD), 0, t.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    int from = t.length();
                    t.append("\n").append(w.optString("description"));
                    t.setSpan(new RelativeSizeSpan(0.85f), from, t.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    t.setSpan(new ForegroundColorSpan(muted), from, t.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    ((TextView) row.getChildAt(0)).setText(t);
                    ((android.widget.CheckBox) row.getChildAt(1)).setChecked(rank >= 0);
                    return row;
                }
            };
            list.setAdapter(adapter);
            list.setOnItemClickListener((p, v, pos, id) -> {
                String key = items.get(pos).optString("key");
                if (!chosen.remove(key)) chosen.add(key);
                adapter.notifyDataSetChanged();
            });
            done.setVisibility(View.VISIBLE);
        });
    }

    private void save() {
        HomeWidgets.setKeys(this, widgetId, new ArrayList<>(chosen));        AppWidgetManager mgr = AppWidgetManager.getInstance(this);
        mgr.updateAppWidget(widgetId, HomeWidgets.message(this, widgetId, getString(R.string.widget_loading)));
        HomeWidgets.requestUpdateAll(this);
        setResult(RESULT_OK, new Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId));
        finish();
    }
}
