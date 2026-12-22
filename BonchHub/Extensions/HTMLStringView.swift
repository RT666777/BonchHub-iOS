import SwiftUI
import WebKit

struct HTMLStringView: UIViewRepresentable {
    let htmlContent: String

    func makeUIView(context: Context) -> WKWebView {
        let webConfiguration = WKWebViewConfiguration()
        let script = "var meta = document.createElement('meta'); meta.setAttribute('name', 'viewport'); meta.setAttribute('content', 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no'); document.getElementsByTagName('head')[0].appendChild(meta);"
        let userScript = WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        webConfiguration.userContentController.addUserScript(userScript)
        
        return WKWebView(frame: .zero, configuration: webConfiguration)
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let cssStyle = """
            <style>
                body { font-family: -apple-system, system-ui; font-size: 17px; line-height: 1.5; padding: 10px; color: #000; }
                @media (prefers-color-scheme: dark) {
                    body { color: #fff; background-color: #000; }
                    a { color: #5AC8FA; }
                }
                img { max-width: 100%; height: auto; border-radius: 8px; }
            </style>
        """
        uiView.loadHTMLString(cssStyle + htmlContent, baseURL: nil)
        uiView.isOpaque = false
        uiView.backgroundColor = UIColor.systemBackground
    }
}