import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves the compiled Vue application from the app bundle through a real WKWebView origin.
/// Unlike file://, this keeps localStorage, IndexedDB, relative modules and bundled images working.
final class WebAppSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "xingceapp"
    private let root: URL

    override init() {
        self.root = Bundle.main.url(forResource: "WebApp", withExtension: nil) ?? Bundle.main.resourceURL!
        super.init()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            fail(urlSchemeTask, NSURLErrorBadURL)
            return
        }
        var path = url.path.removingPercentEncoding ?? url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        let relative = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let target = root.appendingPathComponent(relative).standardizedFileURL
        guard target.path.hasPrefix(root.standardizedFileURL.path + "/"), FileManager.default.fileExists(atPath: target.path) else {
            fail(urlSchemeTask, NSURLErrorFileDoesNotExist)
            return
        }
        do {
            let data = try Data(contentsOf: target, options: .mappedIfSafe)
            let mime = UTType(filenameExtension: target.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            let response = URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: mime.hasPrefix("text/") || mime.contains("javascript") || mime.contains("json") ? "utf-8" : nil)
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            fail(urlSchemeTask, NSURLErrorCannotOpenFile)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func fail(_ task: WKURLSchemeTask, _ code: Int) {
        task.didFailWithError(NSError(domain: NSURLErrorDomain, code: code))
    }
}
