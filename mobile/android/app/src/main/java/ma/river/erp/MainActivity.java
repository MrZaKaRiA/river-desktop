package ma.river.erp;

import android.content.Intent;
import android.os.Bundle;
import android.view.MotionEvent;
import android.webkit.WebView;
import androidx.activity.EdgeToEdge;
import androidx.activity.OnBackPressedCallback;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.BridgeWebViewClient;

/**
 * The RIVER ERP shell: one WebView on the RIVER instance this phone chose
 * (ServerStore — asked on first launch, nothing built in), plus what a web
 * page cannot do alone.
 *
 * - Edge-to-edge drawing; Capacitor's SystemBars plugin hands the bar and
 *   cutout insets to the page as env(safe-area-inset-*) / CSS variables.
 * - Predictive back: the page's own history first (a route, a step back in
 *   a list), and only at its root does the system back-to-home animation run.
 * - S Pen side button → `river:spen-button` on the page (see SPenButton).
 * - Downloads, sharing, printing, notifications: RiverShellPlugin.
 */
public class MainActivity extends BridgeActivity {

    /** The launcher shortcut « Changer de serveur » (res/xml/shortcuts.xml). */
    static final String ACTION_CHANGE_SERVER = "ma.river.erp.CHANGE_SERVER";

    private OnBackPressedCallback webBack;
    private SPenButton spenButton;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        registerPlugin(RiverShellPlugin.class);
        if (ACTION_CHANGE_SERVER.equals(getIntent().getAction())) {
            ServerStore.clear(this);
            setIntent(new Intent(this, MainActivity.class));
        }
        // A chosen server: the WebView opens it (and its login page). None
        // yet: Capacitor's bundled page, the connect form, opens instead.
        String server = ServerStore.get(this);
        if (server != null) {
            config = ServerStore.runtimeConfig(this, server);
        }
        super.onCreate(savedInstanceState);
        EdgeToEdge.enable(this);

        if (getBridge() == null) {
            return; // no WebView on this device: Capacitor shows its own notice
        }
        WebView webView = getBridge().getWebView();
        spenButton = new SPenButton(getBridge());

        // Back walks the page's history while there is some. The callback is
        // switched OFF at the root, so the system plays its predictive
        // back-to-home animation instead of an app that swallows the gesture.
        webBack = new OnBackPressedCallback(false) {
            @Override
            public void handleOnBackPressed() {
                WebView wv = getBridge().getWebView();
                if (wv.canGoBack()) {
                    wv.goBack();
                } else {
                    setEnabled(false);
                    getOnBackPressedDispatcher().onBackPressed();
                }
            }
        };
        getOnBackPressedDispatcher().addCallback(this, webBack);

        // doUpdateVisitedHistory also fires for the SPA's history.pushState,
        // so the callback follows every route change, not only page loads.
        getBridge().setWebViewClient(new BridgeWebViewClient(getBridge()) {
            @Override
            public void doUpdateVisitedHistory(WebView view, String url, boolean isReload) {
                super.doUpdateVisitedHistory(view, url, isReload);
                webBack.setEnabled(view.canGoBack());
            }
        });

        RiverDownloads.attach(this, webView);
    }

    @Override
    protected void onNewIntent(Intent intent) {
        if (ACTION_CHANGE_SERVER.equals(intent.getAction())) {
            ServerStore.clear(this);
            restart(this);
            return;
        }
        super.onNewIntent(intent);
    }

    /**
     * A fresh start on the (new) server: a new task without the old page's
     * saved state, which a plain recreate() would restore onto the old URL.
     */
    static void restart(android.app.Activity activity) {
        Intent i = new Intent(activity, MainActivity.class);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
        activity.startActivity(i);
        activity.finish();
    }

    @Override
    public void onResume() {
        super.onResume();
        if (webBack != null && getBridge() != null) {
            webBack.setEnabled(getBridge().getWebView().canGoBack());
        }
    }

    /** Leaving the app: the widgets read with the session it has now. */
    @Override
    public void onPause() {
        super.onPause();
        android.webkit.CookieManager.getInstance().flush();
        HomeWidgets.requestUpdateAll(this);
    }

    /** Hover-with-button (side button pressed while the pen floats). */
    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent ev) {
        if (spenButton != null && spenButton.onGenericMotion(ev)) {
            return true;
        }
        return super.dispatchGenericMotionEvent(ev);
    }

    /** Touch with the side button held: tracked so a press-drag is not a click. */
    @Override
    public boolean dispatchTouchEvent(MotionEvent ev) {
        if (spenButton != null) {
            spenButton.onTouch(ev);
        }
        return super.dispatchTouchEvent(ev);
    }
}
