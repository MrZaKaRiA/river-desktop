package ma.river.erp;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Draws a snapshot's `chart` for the home-screen widget, which can only show
 * a picture: bars (signed ones green above zero and red below) or a filled line,
 * in the widget's own palette (res/values*\/colors.xml, light and dark).
 *
 * The points are the server's (MobileHomeWidgetsController::chart), the source
 * dashboard widget's own series: nothing is computed here but the geometry.
 */
final class WidgetChart {

    private WidgetChart() {}

    /** Null when the chart has nothing to draw. */
    static Bitmap render(Context ctx, JSONObject chart, int width, int height) {
        JSONArray pts = chart != null ? chart.optJSONArray("points") : null;
        if (pts == null || pts.length() == 0 || width <= 0 || height <= 0) return null;
        int n = pts.length();
        double[] v = new double[n];
        double min = Double.MAX_VALUE, max = -Double.MAX_VALUE;
        for (int i = 0; i < n; i++) {
            JSONObject p = pts.optJSONObject(i);
            v[i] = p != null ? p.optDouble("value", 0) : 0;
            min = Math.min(min, v[i]);
            max = Math.max(max, v[i]);
        }
        float d = ctx.getResources().getDisplayMetrics().density;
        float sp = ctx.getResources().getDisplayMetrics().scaledDensity;
        boolean axis = chart.optBoolean("axis", true);
        boolean signed = chart.optBoolean("signed", false);
        boolean line = "line".equals(chart.optString("kind"));

        int ink = ctx.getColor(R.color.widget_ink);
        int muted = ctx.getColor(R.color.widget_muted);
        int up = ctx.getColor(R.color.widget_success);
        int down = ctx.getColor(R.color.widget_danger);

        Bitmap bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(bmp);
        Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
        text.setColor(muted);
        text.setTextSize(10 * sp);
        float labelH = axis ? text.getTextSize() + 4 * d : 0;
        float top = 2 * d;
        float plotH = height - labelH - top;

        // Bars stand on zero; a line spans its own range (zero included when all ≥ 0).
        double lo = line ? Math.min(min, min >= 0 ? 0 : min) : Math.min(0, min);
        double hi = line ? max : Math.max(0, max);
        double range = hi - lo;
        if (range <= 0) range = Math.abs(hi) > 0 ? Math.abs(hi) : 1;
        final double fLo = lo, fRange = range;
        java.util.function.DoubleUnaryOperator y = val -> top + plotH - (val - fLo) / fRange * plotH;

        Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
        if (line) {
            float step = n > 1 ? (width - 6 * d) / (n - 1) : 0;
            float x0 = 3 * d;
            Path stroke = new Path();
            Path area = new Path();
            for (int i = 0; i < n; i++) {
                float x = x0 + step * i;
                float yy = (float) y.applyAsDouble(v[i]);
                if (i == 0) { stroke.moveTo(x, yy); area.moveTo(x, top + plotH); area.lineTo(x, yy); }
                else { stroke.lineTo(x, yy); area.lineTo(x, yy); }
            }
            area.lineTo(x0 + step * (n - 1), top + plotH);
            area.close();
            fill.setColor(ink);
            fill.setAlpha(28);
            c.drawPath(area, fill);
            Paint pen = new Paint(Paint.ANTI_ALIAS_FLAG);
            pen.setStyle(Paint.Style.STROKE);
            pen.setStrokeWidth(2 * d);
            pen.setStrokeJoin(Paint.Join.ROUND);
            pen.setStrokeCap(Paint.Cap.ROUND);
            pen.setColor(ink);
            c.drawPath(stroke, pen);
            fill.setAlpha(255);
            c.drawCircle(x0 + step * (n - 1), (float) y.applyAsDouble(v[n - 1]), 3 * d, fill);
        } else {
            float slot = (float) width / n;
            float barW = Math.max(2 * d, slot * 0.68f);
            float zero = (float) y.applyAsDouble(0);
            for (int i = 0; i < n; i++) {
                if (v[i] == 0) continue;
                float x = slot * i + (slot - barW) / 2;
                float yy = (float) y.applyAsDouble(v[i]);
                float a = Math.min(zero, yy), b = Math.max(zero, yy);
                if (b - a < d) { if (v[i] > 0) a = b - d; else b = a + d; }
                // A radius above half the bar's height draws a dot, not a bar.
                float r = Math.min(Math.min(3 * d, barW * 0.2f), (b - a) / 2);
                if (signed) fill.setColor(v[i] >= 0 ? up : down);
                else { fill.setColor(ink); fill.setAlpha(200); }
                c.drawRoundRect(new RectF(x, a, x + barW, b), r, r, fill);
            }
            if (signed && min < 0) {
                Paint z = new Paint();
                z.setColor(muted);
                z.setStrokeWidth(Math.max(1, d / 2));
                c.drawLine(0, zero, width, zero, z);
            }
        }

        if (axis) {
            String first = label(pts, 0), last = label(pts, n - 1);
            float base = height - 2 * d;
            text.setTextAlign(Paint.Align.LEFT);
            c.drawText(first, 0, base, text);
            if (n > 1 && !last.equals(first)) {
                text.setTextAlign(Paint.Align.RIGHT);
                c.drawText(last, width, base, text);
            }
        }
        return bmp;
    }

    private static String label(JSONArray pts, int i) {
        JSONObject p = pts.optJSONObject(i);
        return p != null ? p.optString("label", "") : "";
    }
}
