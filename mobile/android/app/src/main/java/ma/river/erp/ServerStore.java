package ma.river.erp;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import com.getcapacitor.CapConfig;
import com.getcapacitor.Logger;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import org.json.JSONObject;

/**
 * Which RIVER instance this phone opens. Nothing is built into the APK: on
 * first launch the connect page (public/mobile/index.html) asks for the
 * address, the person signs in on that server's own login page (user,
 * password, 2FA when the account has it), and the address is kept here.
 * « Changer de serveur » (long-press the launcher icon, or the link on the
 * « server unreachable » page) forgets it.
 */
final class ServerStore {

    private static final String PREFS = "river_shell";
    private static final String KEY = "server_url";
    private static final String RUNTIME_DIR = "capacitor-runtime";

    private ServerStore() {}

    static String get(Context ctx) {
        return prefs(ctx).getString(KEY, null);
    }

    static void set(Context ctx, String url) {
        prefs(ctx).edit().putString(KEY, url).apply();
    }

    static void clear(Context ctx) {
        prefs(ctx).edit().remove(KEY).apply();
    }

    private static SharedPreferences prefs(Context ctx) {
        return ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    /**
     * « erp.shi.co.ma », « https://erp.shi.co.ma/login » → « https://erp.shi.co.ma ».
     * HTTPS only: a session cookie and a password never cross the network in clear.
     * @return the origin, or null when the text is not a usable address
     */
    static String normalise(String input) {
        if (input == null) return null;
        String s = input.trim();
        if (s.isEmpty()) return null;
        if (!s.contains("://")) s = "https://" + s;
        Uri u = Uri.parse(s);
        if (!"https".equalsIgnoreCase(u.getScheme()) || u.getHost() == null || !u.getHost().contains(".")) return null;
        String host = u.getHost().toLowerCase(java.util.Locale.ROOT);
        return "https://" + host + (u.getPort() > 0 && u.getPort() != 443 ? ":" + u.getPort() : "");
    }

    /**
     * Is a RIVER server answering there? Its /ready endpoint answers JSON with
     * a `status` (200 ready, 503 degraded — still RIVER). Runs off the UI thread.
     */
    static boolean looksLikeRiver(String origin) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(origin + "/ready").openConnection();
            c.setConnectTimeout(10_000);
            c.setReadTimeout(10_000);
            c.setRequestProperty("Accept", "application/json");
            int code = c.getResponseCode();
            if (code != 200 && code != 503) return false;
            InputStream in = code == 200 ? c.getInputStream() : c.getErrorStream();
            if (in == null) return false;
            String body = readAll(in, 64 * 1024);
            return new JSONObject(body).has("status");
        } catch (Exception e) {
            Logger.warn("RiverShell", "No RIVER server at " + origin + ": " + e.getMessage());
            return false;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    /**
     * Capacitor's config with server.url set to the chosen instance. When the
     * server cannot be reached, the bundled page explains it and offers to
     * retry or to change the address.
     */
    static CapConfig runtimeConfig(Context ctx, String origin) {
        try {
            String json;
            try (InputStream in = ctx.getAssets().open("capacitor.config.json")) {
                json = readAll(in, 1024 * 1024);
            }
            JSONObject cfg = new JSONObject(json);
            JSONObject server = cfg.optJSONObject("server");
            if (server == null) {
                server = new JSONObject();
                cfg.put("server", server);
            }
            server.put("url", origin);
            server.put("errorPath", "index.html?state=unreachable&url=" + Uri.encode(origin));
            File dir = new File(ctx.getFilesDir(), RUNTIME_DIR);
            if (!dir.isDirectory()) dir.mkdirs();
            try (FileOutputStream out = new FileOutputStream(new File(dir, "capacitor.config.json"))) {
                out.write(cfg.toString().getBytes(StandardCharsets.UTF_8));
            }
            return CapConfig.loadFromFile(ctx, dir.getAbsolutePath());
        } catch (Exception e) {
            Logger.error("RiverShell", "Could not prepare the server config", e);
            return null;
        }
    }

    private static String readAll(InputStream in, int max) throws java.io.IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0 && out.size() < max) out.write(buf, 0, n);
        return out.toString("UTF-8");
    }
}
