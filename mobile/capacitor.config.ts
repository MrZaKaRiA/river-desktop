import type { CapacitorConfig } from '@capacitor/cli';

/**
 * The RIVER ERP Android app (android/). The iOS app (ios/) is a native
 * SwiftUI project and does not use Capacitor.
 *
 * The shell bundles ONE page, www/index.html: on first launch it
 * asks for the RIVER address; the app then opens that server and its own
 * login page (user, password, 2FA). No server is built into the binary —
 * the Android side keeps the chosen address (ServerStore.java) and builds
 * server.url from it at launch. CAPACITOR_SERVER_URL still pins one for a
 * dev build that should skip the question.
 *
 * Build: ./build-android.sh (README.md).
 */
const config: CapacitorConfig = {
    appId: 'ma.river.erp',
    appName: 'RIVER ERP',
    webDir: 'www',
    server: {
        url: process.env.CAPACITOR_SERVER_URL || undefined,
        cleartext: false,
        androidScheme: 'https',
    },
    plugins: {
        // Android 12+ draws the system splash (the wordmark on the theme
        // background, res/values/styles.xml); the page hides it when it is up.
        SplashScreen: {
            launchShowDuration: 4000,
            launchAutoHide: true,
            showSpinner: false,
        },
        // Edge-to-edge: Capacitor 8's SystemBars passes the bar and cutout
        // insets to the page (env(safe-area-inset-*), the app's viewport is
        // viewport-fit=cover); the bar icons follow the page's light/dark
        // (RIVER's resources/js/lib/nativeShell.js).
        SystemBars: {
            insetsHandling: 'css',
            style: 'DEFAULT',
            initialViewportFitValueHint: 'cover',
        },
    },
    android: {
        path: 'android',
        allowMixedContent: false,
        // The real IME connection: Samsung Keyboard's handwriting, autocorrect
        // and Android's stylus handwriting need it (captureInput replaces it
        // with a bare one).
        captureInput: false,
        // Tells the server (and the page) it runs inside the shell.
        appendUserAgent: 'RIVERShell/Android',
    },
};

export default config;
