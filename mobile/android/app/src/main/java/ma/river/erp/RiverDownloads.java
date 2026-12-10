package ma.river.erp;

import android.app.Activity;
import android.app.DownloadManager;
import android.content.Context;
import android.net.Uri;
import android.os.Environment;
import android.webkit.CookieManager;
import android.webkit.URLUtil;
import android.webkit.WebView;
import android.widget.Toast;

/**
 * A link the server answers with a file (Content-Disposition: attachment, a
 * PDF opened by URL): a WebView drops those silently. They go to the system
 * download manager with the page's session cookie, land in Downloads, and
 * show in the notification shade.
 *
 * Files the page builds itself (blob: and data: URLs — most exports) never
 * reach this listener usefully: the page hands their bytes to
 * RiverShell.saveFile instead (resources/js/lib/nativeShell.js).
 */
final class RiverDownloads {

    private RiverDownloads() {}

    static void attach(Activity activity, WebView webView) {
        webView.setDownloadListener((url, userAgent, contentDisposition, mimeType, contentLength) -> {
            Uri uri = Uri.parse(url);
            String scheme = uri.getScheme();
            if (!"https".equals(scheme) && !"http".equals(scheme)) {
                return; // blob:/data: — the page saves those through RiverShell
            }
            String name = RiverShellPlugin.safeName(URLUtil.guessFileName(url, contentDisposition, mimeType));
            DownloadManager.Request req = new DownloadManager.Request(uri)
                .setMimeType(mimeType)
                .addRequestHeader("User-Agent", userAgent)
                .setTitle(name)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name);
            String cookie = CookieManager.getInstance().getCookie(url);
            if (cookie != null) {
                req.addRequestHeader("Cookie", cookie);
            }
            DownloadManager dm = (DownloadManager) activity.getSystemService(Context.DOWNLOAD_SERVICE);
            dm.enqueue(req);
            Toast.makeText(activity, activity.getString(R.string.download_started, name), Toast.LENGTH_SHORT).show();
        });
    }
}
