import SwiftUI
import WebKit

struct CardWebView: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(false, forKey: "developerExtrasEnabled")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastHTML == html {
            return
        }
        context.coordinator.lastHTML = html
        let wrapped = Self.wrapHTML(html)
        webView.loadHTMLString(wrapped, baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastHTML: String = ""

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }

    private static func wrapHTML(_ rawHTML: String) -> String {
        var body = rawHTML

        // Remove Anki [sound:...] and [anki:play:...] placeholders
        body = body.replacingOccurrences(
            of: #"\[(sound|anki):[^\]]+\]"#,
            with: "",
            options: .regularExpression
        )

        // Remove embedded iframes (e.g. YouTube)
        body = body.replacingOccurrences(
            of: #"(?is)<iframe\b[^>]*>.*?</iframe>"#,
            with: "",
            options: .regularExpression
        )
        body = body.replacingOccurrences(
            of: #"(?i)<iframe\b[^>]*>"#,
            with: "",
            options: .regularExpression
        )

        let overrideCSS = """
        <style id="ankiwidget-override">
        *, *::before, *::after {
            background: transparent !important;
            background-color: transparent !important;
            box-shadow: none !important;
        }
        html, body, .card, .nightMode.card, .mainContainer, .paperContainer {
            background: transparent !important;
            background-color: transparent !important;
            margin: 0 !important;
            padding: 0 !important;
            min-height: 0 !important;
            box-shadow: none !important;
            border: none !important;
        }
        body {
            color: #f3f4f6 !important;
            font-family: -apple-system, BlinkMacSystemFont, 'Apple SD Gothic Neo', sans-serif;
            zoom: 0.78;
            -webkit-font-smoothing: antialiased;
            overflow-x: hidden;
            word-break: keep-all;
        }
        #qa {
            width: 100%;
        }
        .tag, .rubric1, .action-buttons, .btn-group, .sentence-audio, .replay-button, iframe, .link2 {
            display: none !important;
        }
        hr, .divider {
            border: 0 !important;
            border-top: 1px solid rgba(255, 255, 255, 0.16) !important;
            height: 0 !important;
            margin: 6px 0 !important;
        }
        .sentence-cloze, .target-word-section, .context-box, .meaning-box, .background-box {
            margin: 0 !important;
            padding: 0 !important;
        }
        .context-box, .meaning-box, .background-box, .pos-badge {
            border: none !important;
            border-left: none !important;
            border-radius: 0 !important;
            padding: 0 !important;
        }
        .background-box {
            color: #e5e7eb !important;
        }
        .background-box ul {
            margin: 0 !important;
            padding-left: 16px !important;
        }
        .kor {
            color: #f3f4f6 !important;
        }
        .eng {
            color: #818cf8 !important;
        }
        .pro {
            color: #9ca3af !important;
            font-weight: 500 !important;
        }
        .cloze {
            font-weight: 800;
            color: #818cf8;
        }
        img {
            max-width: 100% !important;
            height: auto !important;
        }
        ::-webkit-scrollbar {
            width: 5px;
        }
        ::-webkit-scrollbar-thumb {
            background: rgba(255, 255, 255, 0.22) !important;
            border-radius: 3px;
        }
        ::-webkit-scrollbar-track {
            background: transparent;
        }
        </style>
        """

        return """
        <!doctype html>
        <html class="nightMode">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        </head>
        <body class="card nightMode">
        <div id="qa">\(body)</div>
        \(overrideCSS)
        </body>
        </html>
        """
    }
}
