package ma.river.erp;

import android.os.SystemClock;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import com.getcapacitor.Bridge;

/**
 * The S Pen side button, read from the MotionEvents Android already gives
 * every app (no Samsung SDK: the old S Pen Remote SDK is discontinued).
 *
 * A short press of the side button while the pen floats above the screen
 * (hover) and does not touch it is a « click »: the page receives a
 * `river:spen-button` window event with the pen position in CSS pixels, and
 * the web app decides what it does (it opens the command palette — search
 * and actions — see resources/js/lib/nativeShell.js).
 *
 * Pressing the button WHILE drawing or touching is left alone: the WebView
 * turns it into a secondary-button pointer (text selection, context menu),
 * which is what a pen user expects there.
 *
 * Samsung firmwares have reported a button-down touch with their own action
 * codes (211 down, 212 up, 213 move) instead of the standard button state;
 * both are read.
 */
final class SPenButton {

    private static final int SAMSUNG_PEN_DOWN = 211;
    private static final int SAMSUNG_PEN_UP = 212;
    private static final int SAMSUNG_PEN_MOVE = 213;
    /** Longer than this is a hold, not a click. */
    private static final long CLICK_MAX_MS = 700;

    private final Bridge bridge;
    private boolean pressed = false;
    private boolean touchedWhilePressed = false;
    private long pressedAt = 0;

    SPenButton(Bridge bridge) {
        this.bridge = bridge;
    }

    private static boolean isPen(MotionEvent ev) {
        int tool = ev.getToolType(0);
        return tool == MotionEvent.TOOL_TYPE_STYLUS || tool == MotionEvent.TOOL_TYPE_ERASER;
    }

    private static boolean buttonDown(MotionEvent ev) {
        return (ev.getButtonState() & (MotionEvent.BUTTON_STYLUS_PRIMARY | MotionEvent.BUTTON_SECONDARY)) != 0;
    }

    /** @return true when the event was the side button's own and is consumed. */
    boolean onGenericMotion(MotionEvent ev) {
        if (!isPen(ev)) {
            return false;
        }
        int action = ev.getActionMasked();
        boolean down = buttonDown(ev);

        if (!pressed && down) {
            pressed = true;
            touchedWhilePressed = false;
            pressedAt = SystemClock.uptimeMillis();
        } else if (pressed && !down) {
            pressed = false;
            long held = SystemClock.uptimeMillis() - pressedAt;
            if (!touchedWhilePressed && held <= CLICK_MAX_MS) {
                fire(ev);
            }
        }
        // The press/release pair itself would reach the page as a right-button
        // mouse event (a context menu at the pen tip): it is the button's own.
        return action == MotionEvent.ACTION_BUTTON_PRESS || action == MotionEvent.ACTION_BUTTON_RELEASE;
    }

    void onTouch(MotionEvent ev) {
        if (!isPen(ev)) {
            return;
        }
        int action = ev.getActionMasked();
        if (action == SAMSUNG_PEN_DOWN || action == SAMSUNG_PEN_MOVE || action == SAMSUNG_PEN_UP) {
            touchedWhilePressed = true;
            return;
        }
        if (action == MotionEvent.ACTION_DOWN && (pressed || buttonDown(ev))) {
            touchedWhilePressed = true;
        }
    }

    private void fire(MotionEvent ev) {
        float density = bridge.getWebView().getResources().getDisplayMetrics().density;
        int[] loc = new int[2];
        bridge.getWebView().getLocationOnScreen(loc);
        // Event coordinates are window-relative; the WebView may be inset.
        int x = Math.round((ev.getRawX() - loc[0]) / density);
        int y = Math.round((ev.getRawY() - loc[1]) / density);
        bridge.getWebView().performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK);
        bridge.triggerWindowJSEvent("river:spen-button", "{\"penX\":" + x + ",\"penY\":" + y + "}");
    }
}
