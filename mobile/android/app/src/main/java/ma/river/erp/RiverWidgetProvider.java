package ma.river.erp;

import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * A RIVER dashboard widget on the home screen — one per placement, each
 * showing the blocks chosen for it, in order (RiverWidgetConfigActivity):
 * trésorerie, CA du mois, revenus sur 30 jours, dépenses par catégorie,
 * impayés, tâches, approbations…, with their charts. Refreshed every
 * 30 minutes by the system, when the app goes to the background, and by
 * its own refresh button.
 */
public class RiverWidgetProvider extends AppWidgetProvider {

    private static final ExecutorService IO = Executors.newSingleThreadExecutor();

    @Override
    public void onReceive(Context ctx, Intent intent) {
        if (HomeWidgets.ACTION_REFRESH.equals(intent.getAction())) {
            int id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID);
            if (id != AppWidgetManager.INVALID_APPWIDGET_ID) refreshAsync(ctx, new int[] { id });
            return;
        }
        super.onReceive(ctx, intent);
    }

    @Override
    public void onUpdate(Context ctx, AppWidgetManager mgr, int[] ids) {
        refreshAsync(ctx, ids);
    }

    private void refreshAsync(Context ctx, int[] ids) {
        final PendingResult done = goAsync();
        final Context app = ctx.getApplicationContext();
        final AppWidgetManager mgr = AppWidgetManager.getInstance(app);
        for (int id : ids) {
            if (!HomeWidgets.keysOf(app, id).isEmpty()) HomeWidgets.drawCached(app, mgr, id);
        }
        IO.execute(() -> {
            try {
                for (int id : ids) HomeWidgets.refresh(app, mgr, id);
            } finally {
                done.finish();
            }
        });
    }

    /** Resized: the charts are redrawn at the new width. */
    @Override
    public void onAppWidgetOptionsChanged(Context ctx, AppWidgetManager mgr, int id, android.os.Bundle options) {
        refreshAsync(ctx, new int[] { id });
    }

    @Override
    public void onDeleted(Context ctx, int[] ids) {
        for (int id : ids) HomeWidgets.forget(ctx, id);
    }
}
