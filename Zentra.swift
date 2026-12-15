import UIKit
import WebKit

@main
class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = Dashboard()
        w.overrideUserInterfaceStyle = .dark
        window = w
        w.makeKeyAndVisible()
        return true
    }
}

final class Dashboard: UIViewController, WKScriptMessageHandler, WKNavigationDelegate {
    let web = WKWebView()
    let file = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("zentra.json")
    var saved = [String:String]()
    var nodes = [String]()
    var loading = false
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 16/255, green: 25/255, blue: 24/255, alpha: 1)
        web.isOpaque = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = self
        web.configuration.userContentController.add(self, name: "zentra")
        view.addSubview(web)
        let url = Bundle.main.url(forResource: "index", withExtension: "html")!
        web.loadFileURL(url, allowingReadAccessTo: url)
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        web.frame = view.safeAreaLayoutGuide.layoutFrame
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url == Bundle.main.url(forResource:"index", withExtension:"html") ? .allow : .cancel)
    }
    func emit(_ event: String, _ data: Any) {
        web.callAsyncJavaScript("window.receive(event,data)", arguments:["event":event,"data":data], in:nil, in:.page, completionHandler:nil)
    }
    func display(_ event: String) {
        let names = nodes.map { line -> String in
            guard let hash = line.firstIndex(of:"#") else { return "VLESS" }
            let name = String(line[line.index(after:hash)...])
            return name.removingPercentEncoding ?? "VLESS"
        }
        var info = [String:Int]()
        for pair in (saved["info"] ?? "").split(separator:";") {
            let item = pair.split(separator:"=")
            if item.count == 2 { info[item[0].trimmingCharacters(in:.whitespaces)] = Int(item[1]) }
        }
        emit(event, ["nodes":names,"info":info] as [String:Any])
    }
    func parse(_ body: String) -> [String] {
        let text = Data(base64Encoded: body.filter { !$0.isWhitespace }).flatMap { String(data:$0,encoding:.utf8) } ?? body
        return text.components(separatedBy:.newlines).filter { $0.hasPrefix("vless://") }
    }
    func load(_ link: String) async {
        guard !loading else { return }
        guard link.range(of:"^https://zentravpn[.]online/sub/[A-Za-z0-9_-]{1,256}$",options:.regularExpression) != nil, let url = URL(string:link) else {
            emit("notice","Проверьте ссылку подписки Zentra."); return
        }
        loading = true
        defer { loading = false }
        emit("notice","Обновляем подписку…")
        do {
            let (bytes,response) = try await URLSession(configuration:.ephemeral).data(for:URLRequest(url:url,timeoutInterval:15))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url else { throw URLError(.badServerResponse) }
            let body = String(decoding:bytes,as:UTF8.self)
            let profiles = parse(body)
            guard !profiles.isEmpty else { throw URLError(.cannotParseResponse) }
            let record = ["link":link,"body":body,"info":http.value(forHTTPHeaderField:"Subscription-Userinfo") ?? ""]
            try JSONEncoder().encode(record).write(to:file,options:[.atomic,.completeFileProtection])
            saved = record
            nodes = profiles
            display("loaded")
        } catch { emit("notice","Не удалось загрузить профили VLESS. Проверьте ссылку и сеть.") }
    }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String:String], let value = body["value"] else { return }
        let defaults = UserDefaults.standard
        switch body["action"] {
        case "ready":
            let auto = !defaults.bool(forKey:"manual")
            emit("auto",auto)
            saved = (try? JSONDecoder().decode([String:String].self,from:Data(contentsOf:file))) ?? [:]
            nodes = parse(saved["body"] ?? "")
            display("ready")
            if auto, let link = saved["link"] { Task { await load(link) } }
        case "auto": defaults.set(value != "true",forKey:"manual")
        case "load": Task { await load(value.isEmpty ? saved["link"] ?? "" : value) }
        case "paste": emit("paste", UIPasteboard.general.string ?? "")
        case "bot","buy":
            UIApplication.shared.open(URL(string:body["action"] == "bot" ? "https://t.me/zentravpn_bot" : "https://zentravpn.online/")!)
        case "diagnostics","copy":
            var text = "Zentra iOS \(UIDevice.current.systemVersion), VLESS: \(nodes.count)"
            if let i = Int(value) {
                guard let link = saved["link"] else { return }
                text = nodes.indices.contains(i) ? nodes[i] : link
            }
            UIPasteboard.general.setItems([["public.utf8-plain-text":text]], options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(120)])
            emit("notice","Скопировано на 2 минуты")
        case "clear":
            guard !loading else { return }
            let alert = UIAlertController(title:"Удалить подписку с iPhone?",message:"На сервере подписка сохранится.",preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:"Отмена",style:.cancel))
            alert.addAction(UIAlertAction(title:"Удалить",style:.destructive) { _ in
                do { try FileManager.default.removeItem(at:self.file) }
                catch { self.emit("notice","Ошибка удаления"); return }
                self.saved = [:]
                self.nodes = []
                self.display("ready")
            })
            present(alert,animated:true)
        default: break
        }
    }
}
