//
//  SafeHtmlBodyView.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Restricted WKWebView wrapper for rendering XSS-sanitized Stud.IP
//  HTML bodies (news, events).
//
//  Defense in depth (two lines):
//    1. HtmlBodySanitizer (StudIpCore) has removed scripts / on*
//       attributes / dangerous URL schemes before persistence –
//       the input is already "safe".
//    2. This view also sets:
//       - `WKWebpagePreferences.allowsContentJavaScript = false` (no JS)
//       - `WKPreferences.javaScriptCanOpenWindowsAutomatically = false`
//       - `WKPreferences.isFraudulentWebsiteWarningEnabled = true`
//       - CSP meta `default-src 'none'; img-src data:;
//         style-src 'unsafe-inline'; font-src data:` – only inline
//         `data:` images render; remote images (tracking pixels) are
//         blocked
//       - `scrollView.isScrollEnabled = false` – the outer SwiftUI
//         `ScrollView` scrolls; the WebView reports its height via KVO
//       - Link taps are intercepted: a caller's link handler may claim
//         one (Courseware opens files of the instance in the app); any
//         other web link goes through the SwiftUI `openURL` environment
//         to the system browser (system ATS applies)
//
//  Belongs to the very short list of UIKit islands (alongside
//  QLPreviewController and FileProviderUIExtension). SwiftUI has no
//  native WebView wrapper, and a custom render engine would be
//  significantly more code and risk.
//

import Foundation

/// Which tapped links leave the app.
enum SafeHtmlLinks {
    /// Web pages and mail addresses, which open a draft the person sends.
    /// Dropping every other scheme (custom app schemes, `tel:`, `sms:` …)
    /// closes a deep-link-hijack vector should one ever survive the body
    /// sanitizer (defense in depth).
    static func isOpened(_ url: URL) -> Bool {
        ["http", "https", "mailto"].contains(url.scheme?.lowercased())
    }
}

#if canImport(UIKit)

    import SwiftUI
    import UIKit
    import WebKit

    /// Text size of the rendered HTML: the body style at the person's type size.
    enum SafeHtmlTextSize {
        /// The size the style sheet is written for, body text at "Large".
        static let base: CGFloat = 17

        static func points(for size: DynamicTypeSize) -> CGFloat {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            return UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
        }
    }

    /// Restricted WKWebView that renders XSS-sanitized HTML and adapts to
    /// the SwiftUI `ScrollView` height.
    ///
    /// **Expectation for `html`:** it should already have gone through
    /// HtmlBodySanitizer/sanitize(_:). This view layers a second line of
    /// defense on top (no JS, CSP, link hijack), but unsanitized input is
    /// still not permitted.
    public struct SafeHtmlBodyView: View {
        private let html: String
        private let styleSheet: String
        private let linkHandler: (@MainActor (URL) -> Bool)?
        private let onLoaded: (@MainActor () -> Void)?

        /// Initializes the view with an already-sanitized HTML body.
        ///
        /// - Parameters:
        ///   - html: HTML string that has gone through
        ///     HtmlBodySanitizer/sanitize(_:) in `StudIpCore`. Typically
        ///     `Announcement.bodyHtml` or `Event.descriptionHtml`.
        ///   - styleSheet: The app's own CSS for markup it added to the body;
        ///     never anything from the server. Fonts must be `data:`.
        ///   - linkHandler: Asked first for every tapped link; returns
        ///     `true` when it handled the link itself. Links it leaves
        ///     alone follow the default: web links open in the browser, mail
        ///     addresses in the mail app, everything else is dropped.
        ///   - onLoaded: Called each time the web view has laid out a
        ///     document and reported its height, or failed to load it.
        public init(
            html: String,
            styleSheet: String = "",
            linkHandler: (@MainActor (URL) -> Bool)? = nil,
            onLoaded: (@MainActor () -> Void)? = nil
        ) {
            self.html = html
            self.styleSheet = styleSheet
            self.linkHandler = linkHandler
            self.onLoaded = onLoaded
        }

        /// The restricted web view rendering the HTML.
        public var body: some View {
            SafeHtmlBodyRepresentable(
                html: self.html,
                styleSheet: self.styleSheet,
                linkHandler: self.linkHandler,
                onLoaded: self.onLoaded
            )
        }
    }

    // MARK: - UIViewRepresentable

    private struct SafeHtmlBodyRepresentable: UIViewRepresentable {
        let html: String
        let styleSheet: String
        let linkHandler: (@MainActor (URL) -> Bool)?
        let onLoaded: (@MainActor () -> Void)?
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        @Environment(\.openURL) private var openURL

        func makeCoordinator() -> Coordinator {
            Coordinator(openURL: self.openURL)
        }

        func makeUIView(context: Context) -> ContentSizingWebView {
            let configuration = WKWebViewConfiguration()
            configuration.defaultWebpagePreferences.allowsContentJavaScript = false
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
            configuration.preferences.isFraudulentWebsiteWarningEnabled = true

            let webView = ContentSizingWebView(frame: .zero, configuration: configuration)
            webView.scrollView.isScrollEnabled = false
            webView.scrollView.bounces = false
            webView.isOpaque = false
            webView.backgroundColor = .clear
            webView.scrollView.backgroundColor = .clear
            webView.navigationDelegate = context.coordinator
            webView.setContentHuggingPriority(.required, for: .vertical)
            webView.setContentCompressionResistancePriority(.required, for: .vertical)

            // KVO on contentSize.height – reports height to SwiftUI via
            // intrinsicContentSize invalidation; the outer ScrollView adapts
            // automatically.
            context.coordinator.observeHeight(of: webView)

            return webView
        }

        func updateUIView(_ webView: ContentSizingWebView, context: Context) {
            context.coordinator.linkHandler = self.linkHandler
            context.coordinator.onLoaded = self.onLoaded
            let wrapped = Self.wrappedHtml(
                self.html,
                styleSheet: self.styleSheet,
                scheme: self.colorScheme,
                textSize: SafeHtmlTextSize.points(for: self.dynamicTypeSize)
            )
            // SwiftUI calls this on every parent update; reloading unchanged
            // content would reset the measured height and flicker.
            guard wrapped != context.coordinator.loadedHtml else { return }
            context.coordinator.loadedHtml = wrapped
            webView.loadHTMLString(wrapped, baseURL: nil)
        }

        static func dismantleUIView(_ webView: ContentSizingWebView, coordinator: Coordinator) {
            coordinator.stopObserving()
        }

        // MARK: - HTML wrapper

        /// Wraps the body in the `<html>...<body>{...}</body></html>` skeleton.
        /// Sets CSP, viewport, light/dark CSS, and Stud.IP-typical typography.
        private static func wrappedHtml(
            _ html: String,
            styleSheet: String,
            scheme: ColorScheme,
            textSize: CGFloat
        ) -> String {
            let textColor = scheme == .dark ? "#FFFFFF" : "#000000"
            let linkColor = scheme == .dark ? "#5AC8FA" : "#007AFF"
            let mutedColor = scheme == .dark ? "#A0A0A0" : "#6B6B6B"
            let lineColor = scheme == .dark ? "#48484A" : "#C6C6C8"
            let fillColor = scheme == .dark ? "#2C2C2E" : "#F2F2F7"
            let body = scheme == .dark ? HtmlDarkColors.adapted(html) : html

            return """
            <!DOCTYPE html>
            <html>
            <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <!-- Privacy by design: `img-src data:` only. Remote (http/https)
                 images are intentionally blocked so embedded tracking pixels
                 cannot phone home (read-receipt + IP leak) when an
                 announcement or message is rendered. A future tap-to-load
                 affordance could re-enable remote images per item on explicit
                 user intent. -->
            <meta http-equiv="Content-Security-Policy"
                  content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:">
            <style>
            html { font-size: \(textSize)px; }
            \(Self.baseStyle(text: textColor, link: linkColor, muted: mutedColor, fill: fillColor))
            \(Self.editorStyle(muted: mutedColor, line: lineColor, fill: fillColor))
            \(styleSheet)
            </style>
            </head>
            <body>
            \(body)
            </body>
            </html>
            """
        }

        /// `size` of the design at the default type size, relative to the
        /// person's.
        private static func scaled(_ size: Int) -> String {
            "calc(\(size)rem / \(Int(SafeHtmlTextSize.base)))"
        }

        /// Type, links, lists, quotes and code.
        private static func baseStyle(text: String, link: String, muted: String, fill: String) -> String {
            """
              body {
                font-family: -apple-system, system-ui, sans-serif;
                font-size: 1rem;
                line-height: 1.5;
                margin: 0;
                padding: 0;
                color: \(text);
                background: transparent;
                -webkit-text-size-adjust: 100%;
                word-wrap: break-word;
                overflow-wrap: anywhere;
              }
              p { margin: 0 0 1em 0; }
              p:last-child { margin-bottom: 0; }
              a { color: \(link); }
              strong, b { font-weight: 600; }
              em, i { font-style: italic; }
              ul, ol { margin: 0 0 1em 1.25em; padding: 0; }
              li { margin: 0 0 0.25em 0; }
              h1, h2, h3, h4, h5, h6 { font-weight: 600; margin: 0 0 0.5em 0; line-height: 1.3; }
              h1 { font-size: \(self.scaled(22)); }
              h2 { font-size: \(self.scaled(20)); }
              h3 { font-size: \(self.scaled(18)); }
              h4, h5, h6 { font-size: \(self.scaled(17)); }
              blockquote {
                margin: 0 0 1em 0;
                padding: 0.25em 0 0.25em 0.75em;
                border-left: 3px solid \(muted);
                color: \(muted);
              }
              code, pre {
                font-family: ui-monospace, SFMono-Regular, monospace;
                font-size: \(self.scaled(15));
              }
              pre { white-space: pre-wrap; }
              pre {
                padding: 0.5em 0.75em;
                border-radius: 8px;
                background: \(fill);
              }
              img { max-width: 100%; height: auto; vertical-align: middle; }
              hr { border: none; border-top: 1px solid \(muted); margin: 1em 0; }
              sub, sup { font-size: 0.75em; line-height: 0; }
              mark { background: #FFE066; color: #000000; padding: 0 0.1em; }
            """
        }

        /// Output of Stud.IP's editor: figures, picture widths and tables, plus
        /// the placeholders and links of Courseware pictures.
        private static func editorStyle(muted: String, line: String, fill: String) -> String {
            """
              /* Output of Stud.IP's editor: figures carry tables and pictures,
                 `image_resized` sets the width on the figure. */
              figure { margin: 0 0 1em 0; }
              figure.image img, figure.image_resized img { display: block; width: 100%; }
              figure.image:not(.image_resized) img { width: auto; max-width: 100%; }
              figcaption {
                font-size: \(self.scaled(15));
                color: \(muted);
                text-align: center;
                margin-top: 0.4em;
              }
              /* Wide tables scroll sideways instead of squeezing the page. */
              figure.table { overflow-x: auto; -webkit-overflow-scrolling: touch; }
              table { border-collapse: collapse; margin: 0 0 1em 0; max-width: 100%; }
              figure.table table { margin-bottom: 0; }
              figure.table > table { width: 100%; }
              th, td {
                border: 1px solid \(line);
                padding: 0.35em 0.5em;
                vertical-align: top;
                text-align: start;
              }
              th { font-weight: 600; background: \(fill); }
              td > :last-child, th > :last-child { margin-bottom: 0; }
              td figure, th figure { margin: 0; }
              .math-tex { font-family: ui-monospace, SFMono-Regular, monospace; font-size: \(self.scaled(15)); }
              /* A typeset formula; a wide one on its own line scrolls sideways. */
              .studapp-formula-display { display: block; overflow-x: auto; }
              /* Pictures of a Courseware text: a placeholder until loaded,
                 a link in place of an external one. */
              img[src^="studapp-file:"] {
                display: inline-block;
                min-width: 48px;
                min-height: 48px;
                border-radius: 8px;
                background: \(fill);
              }
              a.studapp-external-image::before, span.studapp-external-image::before {
                content: "\\1F5BC\\FE0E\\00A0";
              }
              span.studapp-external-image { color: \(muted); }
              /* Icon in front of a link to a file of the instance. */
              img.studapp-file-icon { width: 1.4em; height: 1.4em; vertical-align: -0.4em; margin-right: 0.3em; }
            """
        }

        // MARK: - Coordinator (Navigation + KVO)

        @MainActor
        final class Coordinator: NSObject, WKNavigationDelegate {
            private let openURL: OpenURLAction
            /// Claims links before the default handling.
            var linkHandler: (@MainActor (URL) -> Bool)?
            /// Told when a document is laid out or failed to load.
            var onLoaded: (@MainActor () -> Void)?
            private var heightObservation: NSKeyValueObservation?
            /// The document last handed to the web view.
            var loadedHtml: String?

            init(openURL: OpenURLAction) {
                self.openURL = openURL
            }

            func observeHeight(of webView: ContentSizingWebView) {
                self.heightObservation = webView.scrollView.observe(
                    \.contentSize,
                    options: [.new]
                ) { [weak webView] _, _ in
                    Task { @MainActor in
                        guard let webView else { return }
                        let newHeight = webView.scrollView.contentSize.height
                        if abs(webView.intrinsicSize.height - newHeight) > 0.5 {
                            webView.intrinsicSize = CGSize(
                                width: UIView.noIntrinsicMetric,
                                height: newHeight
                            )
                            webView.invalidateIntrinsicContentSize()
                        }
                    }
                }
            }

            func stopObserving() {
                self.heightObservation?.invalidate()
                self.heightObservation = nil
            }

            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
                self.reportLoaded()
            }

            func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
                self.reportLoaded()
            }

            func webView(
                _ webView: WKWebView,
                didFailProvisionalNavigation navigation: WKNavigation?,
                withError error: Error
            ) {
                self.reportLoaded()
            }

            /// The height arrives through KVO right after the load finishes;
            /// a short wait lets SwiftUI take it before the caller is told.
            private func reportLoaded() {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(50))
                    self.onLoaded?()
                }
            }

            /// Initial load is allowed; all further clicks are intercepted
            /// and routed to the link handler or the system browser.
            func webView(
                _ webView: WKWebView,
                decidePolicyFor navigationAction: WKNavigationAction,
                decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
            ) {
                switch navigationAction.navigationType {
                case .linkActivated:
                    if let url = navigationAction.request.url, self.linkHandler?(url) == true {
                        decisionHandler(.cancel)
                        return
                    }
                    if let url = navigationAction.request.url, SafeHtmlLinks.isOpened(url) {
                        self.openURL(url)
                    }
                    decisionHandler(.cancel)
                case .other:
                    // `loadHTMLString(_:baseURL: nil)` arrives as `.other` on
                    // `about:blank` – the only navigation this view needs.
                    // A `<meta http-equiv="refresh">` that slipped through
                    // the sanitizer is `.other` too, but targets a real URL:
                    // it would load a foreign page, without our CSP, inside
                    // the app. Anything but `about:` is refused.
                    let scheme = navigationAction.request.url?.scheme?.lowercased()
                    decisionHandler(scheme == "about" ? .allow : .cancel)
                default:
                    // Block form submit, reload, back-forward, form resubmit, etc.
                    decisionHandler(.cancel)
                }
            }
        }
    }

    // MARK: - ContentSizingWebView

    /// `WKWebView` that derives its `intrinsicContentSize` from the
    /// coordinator's KVO on `scrollView.contentSize` – this way SwiftUI
    /// knows the height and the outer `ScrollView` adapts.
    final class ContentSizingWebView: WKWebView {
        var intrinsicSize: CGSize = .zero

        override var intrinsicContentSize: CGSize {
            self.intrinsicSize == .zero
                ? CGSize(width: UIView.noIntrinsicMetric, height: 0)
                : self.intrinsicSize
        }
    }

#else

    // Non-iOS platform (e.g. macOS host for `swift test`): stub so the
    // package still builds. Never rendered on macOS – the app targets
    // run only on iOS.

    import SwiftUI

    /// Non-UIKit stub that shows the HTML source as plain text.
    public struct SafeHtmlBodyView: View {
        private let html: String
        /// Creates the stub view with the HTML string; links are not shown,
        /// and nothing is ever reported as loaded.
        public init(
            html: String,
            styleSheet: String = "",
            linkHandler: (@MainActor (URL) -> Bool)? = nil,
            onLoaded: (@MainActor () -> Void)? = nil
        ) {
            self.html = html
        }

        /// The HTML rendered as verbatim text.
        public var body: some View {
            Text(verbatim: self.html)
                .font(StudAppFont.body)
                .foregroundStyle(.primary)
        }
    }

#endif

// MARK: - Previews (iOS-only)

#if DEBUG && canImport(UIKit)

    #Preview("Standard Body") {
        ScrollView {
            SafeHtmlBodyView(html: """
            <p>Liebe Studierende,</p>
            <p>der <strong>Klausurtermin</strong> wurde verschoben.</p>
            <ul>
              <li>Neuer Termin: <em>15.05.</em></li>
              <li>Raum bleibt unverändert</li>
            </ul>
            <p>Bei Fragen: <a href=\"https://studip.example.org/\">Stud.IP-Hilfe</a></p>
            """)
            .padding()
        }
    }

    #Preview("Dark") {
        ScrollView {
            SafeHtmlBodyView(html: """
            <p>Anmeldung läuft bis zum <strong>30.06.</strong></p>
            <blockquote>Wer später kommt, zahlt mehr.</blockquote>
            """)
            .padding()
        }
        .preferredColorScheme(.dark)
    }

#endif
