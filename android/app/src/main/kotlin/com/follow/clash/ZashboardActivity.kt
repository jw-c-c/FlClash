package com.follow.clash

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.ViewGroup
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import java.io.IOException
import java.security.SecureRandom
import com.follow.clash.core.mobile.Mobile

class ZashboardActivity : Activity() {
    private val random = SecureRandom()
    private val high = random.nextLong()
    private val low = random.nextLong()
    private var port = 0
    private var panel: WebView? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        port = Mobile.panel(high, low, 1)
        if (port == 0) {
            android.widget.Toast.makeText(this, "Zashboard: Concord unavailable", android.widget.Toast.LENGTH_LONG).show()
            finish()
            return
        }
        val secret = "%016x%016x".format(java.util.Locale.ROOT, high, low)
        val webView = WebView(this)
        panel = webView
        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
        }
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                !isController(request.url) || !request.url.path.orEmpty().startsWith(PANEL_PATH)

            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                val url = request.url
                if (!isController(url)) return rejected()
                val path = url.path.orEmpty()
                if (!path.startsWith(PANEL_PATH)) return null
                val relative = path.removePrefix(PANEL_PATH).ifEmpty { "index.html" }
                if (relative.split('/').any { it.isEmpty() || it == "." || it == ".." }) return rejected()
                return try {
                    WebResourceResponse(
                        contentType(relative),
                        null,
                        200,
                        "OK",
                        mapOf("Content-Security-Policy" to PANEL_POLICY.replace("{port}", port.toString()), "Cache-Control" to "no-store"),
                        assets.open("zashboard/$relative"),
                    )
                } catch (_: IOException) {
                    rejected()
                }
            }
        }
        setContentView(webView)
        ViewCompat.setOnApplyWindowInsetsListener(webView) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        val connection = Uri.Builder()
            .appendQueryParameter("hostname", HOST)
            .appendQueryParameter("port", port.toString())
            .appendQueryParameter("secret", secret)
            .appendQueryParameter("disableUpgradeCore", "1")
            .appendQueryParameter("disableTunMode", "1")
            .build()
            .encodedQuery
        webView.loadUrl("http://$HOST:$port${PANEL_PATH}index.html#/?$connection")
    }

    override fun onDestroy() {
        panel?.let {
            (it.parent as? ViewGroup)?.removeView(it)
            it.destroy()
        }
        panel = null
        if (port != 0) Mobile.panel(high, low, 0)
        super.onDestroy()
    }

    private fun isController(url: Uri) =
        url.scheme == "http" && url.host == HOST && url.port == this.port

    private fun rejected() = WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", emptyMap(), null)

    private fun contentType(path: String) = when (path.substringAfterLast('.')) {
        "html" -> "text/html"
        "js" -> "text/javascript"
        "css" -> "text/css"
        "json", "webmanifest" -> "application/json"
        "svg" -> "image/svg+xml"
        "woff2" -> "font/woff2"
        "png" -> "image/png"
        "jpg", "jpeg" -> "image/jpeg"
        "webp" -> "image/webp"
        "ico" -> "image/x-icon"
        else -> "application/octet-stream"
    }

    companion object {
        private const val HOST = "127.0.0.1"
        private const val PANEL_PATH = "/_flclash_zashboard/"
        private const val PANEL_POLICY =
            "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; " +
                "img-src 'self' blob: data:; worker-src 'self' blob:; connect-src 'self' ws://127.0.0.1:{port}; " +
                "frame-src 'none'; base-uri 'none'; form-action 'none'"

        fun open(context: Context) {
            context.startActivity(Intent(context, ZashboardActivity::class.java))
        }
    }
}
