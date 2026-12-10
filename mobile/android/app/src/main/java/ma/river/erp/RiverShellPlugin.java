package ma.river.erp;

import android.Manifest;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ActivityNotFoundException;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.print.PrintAttributes;
import android.print.PrintManager;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.InputDevice;
import android.webkit.WebView;
import android.widget.Toast;
import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import androidx.core.content.ContextCompat;
import androidx.core.content.FileProvider;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.URISyntaxException;
import java.util.ArrayList;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * What the RIVER page asks of the phone and a WebView cannot do alone. The
 * page reaches it through `Capacitor.nativePromise('RiverShell', …)`
 * (resources/js/lib/nativeShell.js); nothing here runs unless the page asks.
 *
 *   saveFile    a file the page built (a PDF, a CSV) → the phone's Downloads
 *   shareFiles  the same files → the Android share sheet (WhatsApp, Gmail, Drive, print services)
 *   printPdf    a PDF → the system print dialog (any printer the phone knows)
 *   printPage   the page itself → the system print dialog (window.print())
 *   notify      a system notification; tapping it opens its link in the app
 *   info        what this device is: Samsung, DeX, a pen
 *
 * It also opens `intent:` links (the form some sites use for WhatsApp and
 * maps) with their fallback, which Capacitor's own link handling does not.
 */
@CapacitorPlugin(
    name = "RiverShell",
    permissions = { @Permission(alias = "notifications", strings = { Manifest.permission.POST_NOTIFICATIONS }) }
)
public class RiverShellPlugin extends Plugin {

    static final String CHANNEL_ID = "river_alerts";
    static final String EXTRA_OPEN_URL = "ma.river.erp.OPEN_URL";
    private static final java.util.concurrent.ExecutorService EXECUTOR = java.util.concurrent.Executors.newSingleThreadExecutor();

    /** A link a notification or a home-screen widget opened the app with, cold: the page takes it once booted. */
    private String pendingLaunch;

    @Override
    public void load() {
        createChannel();
        Intent start = getActivity() != null ? getActivity().getIntent() : null;
        if (start != null) {
            pendingLaunch = start.getStringExtra(EXTRA_OPEN_URL);
            start.removeExtra(EXTRA_OPEN_URL);
        }
    }

    /** The page, once booted: where a cold start was asked to go ({ url } or {}). */
    @PluginMethod
    public void takeLaunchAction(PluginCall call) {
        JSObject ret = new JSObject();
        if (pendingLaunch != null) ret.put("url", pendingLaunch);
        pendingLaunch = null;
        call.resolve(ret);
    }

    // ------------------------------------------------------------- widgets

    /**
     * The page's context for the home-screen widgets: the company it shows,
     * its language, and the person's quick-action tiles (JSON, icons as PNG
     * data URLs). Placed widgets are redrawn with it.
     */
    @PluginMethod
    public void setWidgetContext(PluginCall call) {
        Object tiles = call.getData().opt("quickActions");
        HomeWidgets.saveContext(getContext(),
            call.getString("companyId", ""),
            call.getString("locale", ""),
            tiles != null ? tiles.toString() : null);
        android.webkit.CookieManager.getInstance().flush();
        HomeWidgets.requestUpdateAll(getContext());
        call.resolve();
    }

    /** « Changer de serveur » on the sign-in page: forget this server, show the address page. */
    @PluginMethod
    public void changeServer(PluginCall call) {
        call.resolve();
        ServerStore.clear(getContext());
        getActivity().runOnUiThread(() -> MainActivity.restart(getActivity()));
    }

    @PluginMethod
    public void refreshWidgets(PluginCall call) {
        android.webkit.CookieManager.getInstance().flush();
        HomeWidgets.requestUpdateAll(getContext());
        call.resolve();
    }

    // ---------------------------------------------------------------- files

    @PluginMethod
    public void saveFile(PluginCall call) {
        String name = safeName(call.getString("filename", "document"));
        String mime = call.getString("mimeType", "application/octet-stream");
        String data = call.getString("data");
        if (data == null) {
            call.reject("data is required");
            return;
        }
        try {
            byte[] bytes = Base64.decode(data, Base64.DEFAULT);
            Uri uri = writeToDownloads(name, mime, bytes);
            Context ctx = getContext();
            getActivity().runOnUiThread(() ->
                Toast.makeText(ctx, ctx.getString(R.string.download_done, name), Toast.LENGTH_SHORT).show()
            );
            if (call.getBoolean("open", false)) {
                openUri(uri, mime);
            }
            JSObject ret = new JSObject();
            ret.put("uri", uri.toString());
            ret.put("filename", name);
            call.resolve(ret);
        } catch (Exception e) {
            call.reject("Could not save " + name, e);
        }
    }

    @PluginMethod
    public void shareFiles(PluginCall call) {
        JSArray files = call.getArray("files", new JSArray());
        ArrayList<Uri> uris = new ArrayList<>();
        String mime = null;
        try {
            for (int i = 0; i < files.length(); i++) {
                JSONObject f = files.getJSONObject(i);
                String name = safeName(f.optString("filename", "document"));
                String type = f.optString("mimeType", "application/octet-stream");
                File out = writeToCache(name, Base64.decode(f.getString("data"), Base64.DEFAULT));
                uris.add(FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".fileprovider", out));
                mime = mime == null ? type : (mime.equals(type) ? mime : "*/*");
            }
        } catch (JSONException | IOException e) {
            call.reject("Could not prepare the files", e);
            return;
        }

        Intent send;
        if (uris.size() > 1) {
            send = new Intent(Intent.ACTION_SEND_MULTIPLE);
            send.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris);
        } else {
            send = new Intent(Intent.ACTION_SEND);
            if (uris.size() == 1) {
                send.putExtra(Intent.EXTRA_STREAM, uris.get(0));
            }
        }
        send.setType(mime != null ? mime : "text/plain");
        String title = call.getString("title");
        String text = call.getString("text");
        String url = call.getString("url");
        if (title != null) send.putExtra(Intent.EXTRA_SUBJECT, title);
        String body = text != null ? (url != null ? text + "\n" + url : text) : url;
        if (body != null) send.putExtra(Intent.EXTRA_TEXT, body);
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);

        Intent chooser = Intent.createChooser(send, getContext().getString(R.string.share_chooser));
        chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        getActivity().startActivity(chooser);
        call.resolve();
    }

    @PluginMethod
    public void printPdf(PluginCall call) {
        String name = safeName(call.getString("filename", "document.pdf"));
        String data = call.getString("data");
        if (data == null) {
            call.reject("data is required");
            return;
        }
        try {
            File pdf = writeToCache(name, Base64.decode(data, Base64.DEFAULT));
            getActivity().runOnUiThread(() -> {
                PrintManager pm = (PrintManager) getActivity().getSystemService(Context.PRINT_SERVICE);
                pm.print(name, new PdfPrintAdapter(pdf, name), new PrintAttributes.Builder().build());
                call.resolve();
            });
        } catch (IOException e) {
            call.reject("Could not prepare " + name, e);
        }
    }

    @PluginMethod
    public void printPage(PluginCall call) {
        String job = call.getString("title", getContext().getString(R.string.app_name));
        getActivity().runOnUiThread(() -> {
            WebView wv = getBridge().getWebView();
            PrintManager pm = (PrintManager) getActivity().getSystemService(Context.PRINT_SERVICE);
            pm.print(job, wv.createPrintDocumentAdapter(job), new PrintAttributes.Builder().build());
            call.resolve();
        });
    }

    // -------------------------------------------------------- notifications

    @PluginMethod
    public void notify(PluginCall call) {
        if (Build.VERSION.SDK_INT >= 33 && getPermissionState("notifications") != com.getcapacitor.PermissionState.GRANTED) {
            requestPermissionForAlias("notifications", call, "afterNotificationPermission");
            return;
        }
        post(call);
    }

    @PermissionCallback
    private void afterNotificationPermission(PluginCall call) {
        if (getPermissionState("notifications") == com.getcapacitor.PermissionState.GRANTED) {
            post(call);
        } else {
            call.reject("Notifications are turned off for RIVER ERP");
        }
    }

    private void post(PluginCall call) {
        String key = call.getString("id", String.valueOf(System.currentTimeMillis()));
        String title = call.getString("title", getContext().getString(R.string.app_name));
        String body = call.getString("body", "");
        String url = call.getString("url");

        Intent open = new Intent(getContext(), MainActivity.class);
        open.setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        if (url != null) open.putExtra(EXTRA_OPEN_URL, url);
        PendingIntent pi = PendingIntent.getActivity(
            getContext(),
            key.hashCode(),
            open,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
        );

        NotificationCompat.Builder b = new NotificationCompat.Builder(getContext(), CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_river)
            .setColor(ContextCompat.getColor(getContext(), R.color.notification_accent))
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(new NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(pi)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT);
        try {
            NotificationManagerCompat.from(getContext()).notify(key, 0, b.build());
            call.resolve();
        } catch (SecurityException e) {
            call.reject("Notifications are turned off for RIVER ERP", e);
        }
    }

    private void createChannel() {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationChannel ch = new NotificationChannel(
            CHANNEL_ID,
            getContext().getString(R.string.notification_channel_name),
            NotificationManager.IMPORTANCE_DEFAULT
        );
        ch.setDescription(getContext().getString(R.string.notification_channel_desc));
        getContext().getSystemService(NotificationManager.class).createNotificationChannel(ch);
    }

    /** A notification tapped while the app runs: open its link in the page. */
    @Override
    protected void handleOnNewIntent(Intent intent) {
        super.handleOnNewIntent(intent);
        openFromIntent(intent);
    }

    void openFromIntent(Intent intent) {
        String url = intent != null ? intent.getStringExtra(EXTRA_OPEN_URL) : null;
        if (url == null) return;
        intent.removeExtra(EXTRA_OPEN_URL);
        // « Rechercher » on the quick-actions widget: the page's ⌘K palette.
        if (url.startsWith("river:")) {
            getBridge().triggerWindowJSEvent("river:launch", "{\"url\":\"" + url.replaceAll("[^a-z:_-]", "") + "\"}");
            return;
        }
        // Same origin only — a notification never sends the shell elsewhere.
        Uri app = Uri.parse(getBridge().getAppUrl());
        Uri target = url.startsWith("/") && !url.startsWith("//")
            ? Uri.parse(app.getScheme() + "://" + app.getEncodedAuthority() + url)
            : Uri.parse(url);
        if (app.getHost() != null && app.getHost().equals(target.getHost()) && "https".equals(target.getScheme())) {
            getBridge().getWebView().post(() -> getBridge().getWebView().loadUrl(target.toString()));
        }
    }

    // ----------------------------------------------------------------- info

    @PluginMethod
    public void info(PluginCall call) {
        JSObject ret = new JSObject();
        ret.put("sdk", Build.VERSION.SDK_INT);
        ret.put("manufacturer", Build.MANUFACTURER);
        ret.put("model", Build.MODEL);
        ret.put("samsung", "samsung".equalsIgnoreCase(Build.MANUFACTURER));
        ret.put("dex", isDex(getContext().getResources().getConfiguration()));
        ret.put("stylus", hasStylus());
        ret.put("spenFeature", getContext().getPackageManager().hasSystemFeature("com.sec.feature.spen_usp"));
        call.resolve(ret);
    }

    private static boolean isDex(Configuration config) {
        try {
            Class<?> c = config.getClass();
            int enabled = c.getField("SEM_DESKTOP_MODE_ENABLED").getInt(c);
            int current = c.getField("semDesktopModeEnabled").getInt(config);
            return enabled == current;
        } catch (Exception e) {
            return false;
        }
    }

    private static boolean hasStylus() {
        for (int id : InputDevice.getDeviceIds()) {
            InputDevice d = InputDevice.getDevice(id);
            if (d != null && d.supportsSource(InputDevice.SOURCE_STYLUS)) return true;
        }
        return false;
    }

    // ---------------------------------------------------------------- links

    /**
     * The connect page and the « unreachable » page talk to the shell with
     * rivershell:// links — they work even where the Capacitor bridge is not
     * injected (the error page is not on the server's origin).
     */
    private Boolean shellLink(Uri url) {
        String action = url.getHost();
        if ("connect".equals(action)) {
            String origin = ServerStore.normalise(url.getQueryParameter("url"));
            if (origin == null) {
                connectFailed("invalid");
                return true;
            }
            EXECUTOR.execute(() -> {
                if (ServerStore.looksLikeRiver(origin)) {
                    ServerStore.set(getContext(), origin);
                    getActivity().runOnUiThread(() -> MainActivity.restart(getActivity()));
                } else {
                    connectFailed("not_river");
                }
            });
        } else if ("change-server".equals(action)) {
            ServerStore.clear(getContext());
            getActivity().runOnUiThread(() -> MainActivity.restart(getActivity()));
        } else if ("retry".equals(action)) {
            getActivity().runOnUiThread(() -> MainActivity.restart(getActivity()));
        }
        return true;
    }

    private void connectFailed(String reason) {
        getActivity().runOnUiThread(() ->
            getBridge().getWebView().evaluateJavascript(
                "window.riverConnectFailed && window.riverConnectFailed('" + reason + "')", null)
        );
    }

    @Override
    public Boolean shouldOverrideLoad(Uri url) {
        String scheme = url.getScheme();
        if ("rivershell".equals(scheme)) {
            return shellLink(url);
        }
        if ("intent".equals(scheme)) {
            try {
                Intent intent = Intent.parseUri(url.toString(), Intent.URI_INTENT_SCHEME);
                intent.addCategory(Intent.CATEGORY_BROWSABLE);
                intent.setComponent(null);
                intent.setSelector(null);
                try {
                    getActivity().startActivity(intent);
                } catch (ActivityNotFoundException e) {
                    String fallback = intent.getStringExtra("browser_fallback_url");
                    if (fallback != null) openExternal(Uri.parse(fallback));
                    else toastNoApp();
                }
            } catch (URISyntaxException e) {
                toastNoApp();
            }
            return true;
        }
        if ("whatsapp".equals(scheme)) {
            try {
                getActivity().startActivity(new Intent(Intent.ACTION_VIEW, url));
            } catch (ActivityNotFoundException e) {
                // No WhatsApp on this phone: the same message on wa.me (web, or the Business app).
                String phone = url.getQueryParameter("phone");
                String text = url.getQueryParameter("text");
                Uri.Builder wa = Uri.parse("https://wa.me/" + (phone != null ? phone.replaceAll("[^0-9]", "") : "")).buildUpon();
                if (text != null) wa.appendQueryParameter("text", text);
                openExternal(wa.build());
            }
            return true;
        }
        return null; // tel:, mailto:, sms:, geo:, other sites: Capacitor's own ACTION_VIEW
    }

    private void openExternal(Uri uri) {
        try {
            getActivity().startActivity(new Intent(Intent.ACTION_VIEW, uri));
        } catch (ActivityNotFoundException e) {
            toastNoApp();
        }
    }

    private void toastNoApp() {
        getActivity().runOnUiThread(() -> Toast.makeText(getContext(), R.string.no_app_for_link, Toast.LENGTH_SHORT).show());
    }

    // -------------------------------------------------------------- helpers

    static String safeName(String name) {
        String n = name == null ? "" : name.replaceAll("[\\\\/:*?\"<>|\\p{Cntrl}]", "_").trim();
        return n.isEmpty() ? "document" : n;
    }

    private File writeToCache(String name, byte[] bytes) throws IOException {
        File dir = new File(getContext().getCacheDir(), "shared");
        if (!dir.isDirectory() && !dir.mkdirs()) throw new IOException("cache unavailable");
        File out = new File(dir, name);
        try (FileOutputStream os = new FileOutputStream(out)) {
            os.write(bytes);
        }
        return out;
    }

    private Uri writeToDownloads(String name, String mime, byte[] bytes) throws IOException {
        if (Build.VERSION.SDK_INT >= 29) {
            ContentResolver cr = getContext().getContentResolver();
            ContentValues v = new ContentValues();
            v.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
            v.put(MediaStore.MediaColumns.MIME_TYPE, mime);
            v.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
            v.put(MediaStore.MediaColumns.IS_PENDING, 1);
            Uri uri = cr.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
            if (uri == null) throw new IOException("Downloads unavailable");
            try (OutputStream os = cr.openOutputStream(uri)) {
                if (os == null) throw new IOException("Downloads unavailable");
                os.write(bytes);
            }
            v.clear();
            v.put(MediaStore.MediaColumns.IS_PENDING, 0);
            cr.update(uri, v, null, null);
            return uri;
        }
        // Android 7–9: the app's own Downloads folder (no storage permission needed).
        File dir = getContext().getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS);
        if (dir == null) throw new IOException("storage unavailable");
        File out = new File(dir, name);
        try (FileOutputStream os = new FileOutputStream(out)) {
            os.write(bytes);
        }
        return FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".fileprovider", out);
    }

    private void openUri(Uri uri, String mime) {
        Intent view = new Intent(Intent.ACTION_VIEW);
        view.setDataAndType(uri, mime);
        view.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            getActivity().startActivity(view);
        } catch (ActivityNotFoundException e) {
            toastNoApp();
        }
    }
}
