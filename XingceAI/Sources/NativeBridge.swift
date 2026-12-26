import AVFoundation
import Photos
import UIKit
import UserNotifications
import WebKit

/// Native half of the existing `window.xcnative` contract used by the Android host and Vue app.
final class NativeBridge: NSObject, WKScriptMessageHandler, AVSpeechSynthesizerDelegate, UNUserNotificationCenterDelegate {
    private weak var controller: WebViewController?
    private let synthesizer = AVSpeechSynthesizer()
    private var files: [String: (url: URL, mime: String, name: String)] = [:]

    init(controller: WebViewController) {
        self.controller = controller
        super.init()
        synthesizer.delegate = self
        UNUserNotificationCenter.current().delegate = self
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "xcnative", let body = message.body as? [String: Any], let method = body["method"] as? String else { return }
        let args = body["args"] as? [String: Any] ?? [:]
        switch method {
        case "toast": showToast(str(args["msg"]))
        case "scanQr": startScan()
        case "ttsSpeak": speak(args)
        case "ttsStop": synthesizer.stopSpeaking(at: .immediate)
        case "clipboardSet": UIPasteboard.general.string = str(args["text"])
        case "shareText": shareText(str(args["text"]))
        case "shareUri", "openUri": shareSaved(str(args["uri"]))
        case "shareFile": saveAndShare(args)
        case "save": save(args)
        case "notify": notify(title: str(args["title"]), text: str(args["text"]))
        case "exitApp": showToast("请使用 iPad 手势返回主屏幕")
        case "installZhentiPack", "installZhentiPackB64":
            let req = (args["reqId"] as? NSNumber)?.intValue ?? 0
            eval("window.__xcOnPack && window.__xcOnPack(\(req), 'ERR:iOS 版请直接使用已内置的 LY 题库，云端卷包暂未开放')")
        case "pickFolder":
            let id = (args["id"] as? NSNumber)?.intValue ?? 0
            eval("window.__xcOnPick && window.__xcOnPick(\(id), null, null, 'iOS 版请使用系统文件选择器导入')")
        case "writeIntoFolder":
            let id = (args["id"] as? NSNumber)?.intValue ?? 0
            eval("window.__xcOnWrite && window.__xcOnWrite(\(id), 'err:iOS 版请使用系统分享保存文件')")
        default: break
        }
    }

    private func str(_ v: Any?) -> String { v as? String ?? "" }

    private func eval(_ js: String) {
        DispatchQueue.main.async { [weak self] in try? self?.controller?.webView.evaluateJavaScript(js) }
    }

    private func showToast(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let view = self?.controller?.view else { return }
            let label = UILabel()
            label.text = text
            label.textColor = .white
            label.font = .systemFont(ofSize: 15, weight: .medium)
            label.numberOfLines = 0
            label.textAlignment = .center
            label.backgroundColor = UIColor.black.withAlphaComponent(0.82)
            label.layer.cornerRadius = 14
            label.clipsToBounds = true
            label.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: view.centerXAnchor), label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -88),
                label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 28), label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -28), label.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
            ])
            label.alpha = 0
            UIView.animate(withDuration: 0.18, animations: { label.alpha = 1 }) { _ in
                UIView.animate(withDuration: 0.25, delay: 2.0, options: [], animations: { label.alpha = 0 }, completion: { _ in label.removeFromSuperview() })
            }
        }
    }

    private func startScan() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let controller = self.controller else { return }
            controller.presentScanner { [weak self] value in
                guard let self else { return }
                self.eval("window.__xcQrScan && window.__xcQrScan(\(self.json(value)))")
            }
        }
    }

    private func json(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject([value]), let data = try? JSONSerialization.data(withJSONObject: [value], options: []), let text = String(data: data, encoding: .utf8), text.count >= 2 else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }

    private func speak(_ args: [String: Any]) {
        let text = str(args["text"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let id = str(args["id"])
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        let rate = min(max((args["rate"] as? NSNumber)?.floatValue ?? 1, 0.5), 2.0)
        let pitch = min(max((args["pitch"] as? NSNumber)?.floatValue ?? 1, 0.5), 2.0)
        utterance.rate = min(max(AVSpeechUtteranceDefaultSpeechRate * rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        utterance.pitchMultiplier = pitch
        utterance.postUtteranceDelay = 0.03
        synthesizer.stopSpeaking(at: .immediate)
        synthesizer.speak(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        eval("window.xcnative && window.xcnative.__ttsFinished && window.xcnative.__ttsFinished(\(json(utterance.speechString)), 'ok')")
    }

    private func shareText(_ text: String) {
        guard !text.isEmpty else { return }
        DispatchQueue.main.async { self.controller?.presentShare([text]) }
    }

    private func exportDirectory() throws -> URL {
        let docs = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = docs.appendingPathComponent("行测AI导出", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func safeName(_ raw: String, fallback: String) -> String {
        let cleaned = raw.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_").replacingOccurrences(of: ":", with: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty || cleaned == "." || cleaned == ".." ? fallback : cleaned
    }

    private func save(_ args: [String: Any]) {
        let id = str(args["id"])
        let kind = str(args["kind"])
        let mime = str(args["mime"])
        let fallback = kind == "image" ? "行测AI截图.png" : "行测AI导出.bin"
        let name = safeName(str(args["name"]), fallback: fallback)
        do {
            let data: Data
            if kind == "text" { data = Data(str(args["text"]).utf8) }
            else if kind == "image" {
                let raw = str(args["dataUrl"])
                guard let comma = raw.firstIndex(of: ","), let decoded = Data(base64Encoded: String(raw[raw.index(after: comma)...]), options: .ignoreUnknownCharacters) else { throw NSError(domain: "xingce.save", code: 1) }
                data = decoded
            } else {
                guard let decoded = Data(base64Encoded: str(args["base64"]), options: .ignoreUnknownCharacters) else { throw NSError(domain: "xingce.save", code: 2) }
                data = decoded
            }
            let url = try exportDirectory().appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            files[id] = (url, mime.isEmpty ? (kind == "text" ? "text/plain" : "application/octet-stream") : mime, name)
            if kind == "image" { addPhoto(data) }
        } catch {
            eval("window.showToast && window.showToast(\(json("保存失败：" + error.localizedDescription)), 'error')")
        }
    }

    private func addPhoto(_ data: Data) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited, let image = UIImage(data: data) else { return }
            PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAsset(from: image) }
        }
    }

    private func saveAndShare(_ args: [String: Any]) {
        let id = "share-" + UUID().uuidString
        var copy = args
        copy["kind"] = "binary"
        copy["id"] = id
        save(copy)
        if let record = files[id] { DispatchQueue.main.async { self.controller?.presentShare([record.url]) } }
    }

    private func shareSaved(_ uri: String) {
        let id = uri.replacingOccurrences(of: "xingce-file://", with: "")
        if let record = files[id] {
            controller?.presentShare([record.url])
        } else {
            showToast("文件尚未写入，请重新导出")
        }
    }

    private func notify(title: String, text: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title.isEmpty ? "行测AI小助手" : title
            content.body = text
            content.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    /// Injected before application code. WKWebView message passing is asynchronous, so value-returning bridge
    /// calls are implemented here with the same shapes the Vue app already expects from the Android host.
    static let javaScriptShim = #"""
    (function () {
      if (window.xcnative) return;
      var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.xcnative;
      var talking = false;
      function post(method, args) { try { handler && handler.postMessage({ method: method, args: args || {} }); } catch (e) {} }
      function newId() { return 'ios-' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 10); }
      function save(kind, name, mime, extra) {
        var id = newId();
        var args = Object.assign({ id: id, kind: kind, name: String(name || ''), mime: String(mime || '') }, extra || {});
        post('save', args);
        return JSON.stringify({ ok: true, name: args.name, uri: 'xingce-file://' + id, where: '“文件”App → 行测AI小助手 → 行测AI导出', mime: args.mime });
      }
      window.xcnative = {
        appInfo: function () { return JSON.stringify({ versionName: '3.5.31', versionCode: 405031, sdk: 17, manufacturer: 'Apple', model: /iPad/.test(navigator.userAgent) ? 'iPad' : 'iPhone' }); },
        toast: function (msg) { post('toast', { msg: String(msg || '') }); return true; },
        scanQr: function () { post('scanQr', {}); return true; },
        exitApp: function () { post('exitApp', {}); },
        requestUninstall: function () { return false; },
        notify: function (title, text) { post('notify', { title: String(title || ''), text: String(text || '') }); return true; },
        ttsSpeak: function (text, rate, pitch, id) { talking = true; post('ttsSpeak', { text: String(text || ''), rate: Number(rate) || 1, pitch: Number(pitch) || 1, id: String(id || '') }); return true; },
        ttsStop: function () { talking = false; post('ttsStop', {}); },
        ttsSpeaking: function () { return talking; },
        __ttsFinished: function (id, status) { talking = false; if (typeof window.__xcTtsDone === 'function') { try { window.__xcTtsDone(id, status); } catch (e) {} } },
        clipboardSet: function (text) { post('clipboardSet', { text: String(text || '') }); return true; },
        clipboardGet: function () { return ''; },
        shareText: function (text, title) { post('shareText', { text: String(text || ''), title: String(title || '') }); return true; },
        shareUri: function (uri, mime, name) { post('shareUri', { uri: String(uri || ''), mime: String(mime || ''), name: String(name || '') }); return true; },
        openUri: function (uri, mime) { post('openUri', { uri: String(uri || ''), mime: String(mime || '') }); return true; },
        shareFile: function (name, base64, mime) { post('shareFile', { name: String(name || ''), base64: String(base64 || ''), mime: String(mime || '') }); return true; },
        saveImage: function (dataUrl, name) { return save('image', name, 'image/png', { dataUrl: String(dataUrl || '') }); },
        saveText: function (name, text) { return save('text', name, 'text/plain', { text: String(text || '') }); },
        saveBinary: function (name, base64, mime) { return save('binary', name, mime, { base64: String(base64 || '') }); },
        installZhentiPack: function (url, reqId) { post('installZhentiPack', { url: String(url || ''), reqId: reqId }); },
        installZhentiPackB64: function (b64, reqId) { post('installZhentiPackB64', { reqId: reqId }); },
        listInternalPack: function () { return '[]'; },
        cacheHas: function () { return false; }, cacheSave: function () { return ''; }, readCache: function () { return ''; }, readInternalPack: function () { return ''; },
        readAssetB64: function () { return 'ERR:iOS 使用应用内置资源通道'; },
        listFolder: function () { return '[]'; }, readFileB64: function () { return 'ERR:iOS 请使用系统文件选择器'; },
        pickFolder: function (requestId) { post('pickFolder', { id: requestId }); },
        writeIntoFolder: function (uri, name, b64, requestId) { post('writeIntoFolder', { id: requestId }); },
        consumeBack: function () { return false; }
      };
    })();
    """#
}
