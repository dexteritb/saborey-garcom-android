// App do motoboy Saborey (iPhone): abre o app do motoboy do sistema (/motoboy) e, enquanto
// ele tem entrega em rota, manda o GPS em segundo plano (tela apagada, Google Maps aberto etc.).
// A página chama window.SaboreyMotoboy.rastrear(...) — igual ao app Android.
import SwiftUI
import WebKit
import CoreLocation

let SERVIDOR = URL(string: "https://garcom.ecodados.app.br")!
let FUNDO = UIColor(red: 0.086, green: 0.071, blue: 0.059, alpha: 1)
let VERSAO = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"

/// Se o motoboy fechar o app (arrastar pra cima) com entrega em rota, o iPhone reabre o app
/// escondido quando ele se desloca (~500 m) e o GPS volta a mandar sozinho.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions op: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Rastreio.shared.restaurar()
        return true
    }
}

@main
struct SaboreyMotoboyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup {
            WebTela().background(Color(FUNDO).ignoresSafeArea())
        }
    }
}

struct WebTela: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> WebController { WebController() }
    func updateUIViewController(_ vc: WebController, context: Context) {}
}

/// Recebe as mensagens da página sem prender o WebController (evita ciclo de memória).
final class Mensageiro: NSObject, WKScriptMessageHandler {
    weak var alvo: WKScriptMessageHandler?
    init(_ alvo: WKScriptMessageHandler) { self.alvo = alvo }
    func userContentController(_ uc: WKUserContentController, didReceive m: WKScriptMessage) { alvo?.userContentController(uc, didReceive: m) }
}

final class WebController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var web: WKWebView!
    private let gps = Rastreio.shared

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = FUNDO
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = [] // som do aviso de entrega nova
        cfg.applicationNameForUserAgent = "SaboreyMotoboyApp/\(VERSAO) Mobile/15E148 Safari/604.1"
        // ponte com a página: mesmo formato do app Android (estado() precisa responder na hora)
        let ponte = """
        (function () {
          var st = "parado";
          window.__saboreyEstado = function (s) { st = s; try { window.dispatchEvent(new Event("saborey-app")); } catch (e) {} };
          var env = function (o) { try { window.webkit.messageHandlers.saborey.postMessage(o); } catch (e) {} };
          window.SaboreyMotoboy = {
            rastrear: function (l, t, o) { env({ acao: "rastrear", ligar: !!l, sessao: t || "", base: o || "" }); },
            estado: function () { return st; },
            pedirPermissao: function () { env({ acao: "permissao" }); },
            versao: function () { return "\(VERSAO)"; }
          };
        })();
        """
        cfg.userContentController.addUserScript(WKUserScript(source: ponte, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        cfg.userContentController.add(Mensageiro(self), name: "saborey")

        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = FUNDO
        web.scrollView.backgroundColor = FUNDO
        web.allowsBackForwardNavigationGestures = true
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        gps.aoMudar = { [weak self] e in
            self?.web.evaluateJavaScript("window.__saboreyEstado && window.__saboreyEstado('\(e)')", completionHandler: nil)
        }
        abrir()
    }

    private func abrir() { web.load(URLRequest(url: SERVIDOR.appendingPathComponent("motoboy"))) }

    // mensagens da página
    func userContentController(_ uc: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any], let acao = d["acao"] as? String else { return }
        switch acao {
        case "rastrear":
            if (d["ligar"] as? Bool) == true { gps.ligar(sessao: d["sessao"] as? String ?? "", base: d["base"] as? String ?? "") }
            else { gps.desligar() }
        case "permissao": gps.pedirPermissao(abrirAjustes: true)
        default: break
        }
    }

    private func ehNosso(_ u: URL) -> Bool { u.scheme == "https" && u.host == SERVIDOR.host }

    // Google Maps, WhatsApp, telefone: abre fora do app
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let u = a.request.url else { return decisionHandler(.cancel) }
        if u.scheme == "about" || u.scheme == "data" || u.scheme == "blob" { return decisionHandler(.allow) }
        if ehNosso(u) && a.targetFrame != nil { return decisionHandler(.allow) }
        UIApplication.shared.open(u)
        decisionHandler(.cancel)
    }

    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url { if ehNosso(u) { w.load(a.request) } else { UIApplication.shared.open(u) } }
        return nil
    }

    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { semInternet() }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { abrir() }

    private func semInternet() {
        let url = SERVIDOR.appendingPathComponent("motoboy").absoluteString
        web.loadHTMLString("""
        <html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>
        <body style="background:#16120F;color:#f6ecdf;font:18px -apple-system,sans-serif;display:flex;flex-direction:column;align-items:center;justify-content:center;height:90vh;text-align:center;gap:16px">
        <div style="font-size:48px">📶</div><div>Sem conexão com a Saborey.</div>
        <a href="\(url)" style="font-size:18px;padding:14px 24px;border-radius:12px;background:#f0a830;color:#1e1408;font-weight:bold;text-decoration:none">Tentar de novo</a></body></html>
        """, baseURL: nil)
    }

    // alert/confirm da página (ex.: "Devolver entrega?")
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage msg: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage msg: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }
}

/// GPS em segundo plano: só liga quando a página pede (entrega em rota) e desliga sozinho
/// quando o sistema responde que não há mais entrega em rota ou a sessão cai.
final class Rastreio: NSObject, CLLocationManagerDelegate {
    static let shared = Rastreio()
    private let lm = CLLocationManager()
    private var sessao = ""
    private var base = SERVIDOR.absoluteString
    private var quer = false { didSet { guardar() } }
    private let mem = UserDefaults.standard
    private var ativo = false
    private var ultimoEnvio = Date.distantPast
    private var sessaoFundo: AnyObject? // iOS 17+: mantém o GPS valendo com o app em segundo plano
    var aoMudar: ((String) -> Void)?
    private var estado = "parado" {
        didSet { if estado != oldValue { let e = estado; DispatchQueue.main.async { self.aoMudar?(e) } } }
    }

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyBest
        lm.distanceFilter = 5
        lm.activityType = .automotiveNavigation
        lm.pausesLocationUpdatesAutomatically = false
        // saiu do app (foi pro WhatsApp, Maps, tela apagada): garante que o GPS continua ligado
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let s = self, s.quer, s.autorizado else { return }
            s.lm.allowsBackgroundLocationUpdates = true
            s.lm.startUpdatingLocation()
        }
    }

    private var status: CLAuthorizationStatus { lm.authorizationStatus }
    private var autorizado: Bool { status == .authorizedAlways || status == .authorizedWhenInUse }

    private func guardar() {
        mem.set(quer, forKey: "rastreio.quer"); mem.set(sessao, forKey: "rastreio.sessao"); mem.set(base, forKey: "rastreio.base")
    }

    /// App aberto de novo (pelo motoboy ou pelo iPhone, em segundo plano): volta a rastrear se tinha entrega em rota.
    func restaurar() {
        guard mem.bool(forKey: "rastreio.quer"), let s = mem.string(forKey: "rastreio.sessao"), !s.isEmpty else { return }
        sessao = s
        if let b = mem.string(forKey: "rastreio.base"), let u = URL(string: b), u.host == SERVIDOR.host { base = b }
        quer = true
        if autorizado { iniciar() }
    }

    func ligar(sessao s: String, base b: String) {
        if !s.isEmpty { sessao = s }
        if let u = URL(string: b), u.scheme == "https", u.host == SERVIDOR.host { base = b }
        guard !sessao.isEmpty else { return }
        quer = true
        guard autorizado else {
            if status == .notDetermined { pedirPermissao(abrirAjustes: false) } else { estado = "sem_permissao" }
            return
        }
        iniciar()
    }

    private func iniciar() {
        guard !ativo else { estado = "ativo"; return }
        lm.allowsBackgroundLocationUpdates = true // segue mandando com a tela apagada (barra azul do iPhone)
        lm.showsBackgroundLocationIndicator = true
        lm.startUpdatingLocation()
        // com "Sempre": se o app for fechado, o iPhone o reabre escondido quando o motoboy anda
        lm.startMonitoringSignificantLocationChanges()
        if #available(iOS 17.0, *), sessaoFundo == nil { sessaoFundo = CLBackgroundActivitySession() }
        ativo = true
        estado = "ativo"
        if status == .authorizedWhenInUse { lm.requestAlwaysAuthorization() } // iPhone pergunta "Mudar para Sempre?"
    }

    func desligar() {
        quer = false
        if ativo {
            lm.stopUpdatingLocation()
            lm.stopMonitoringSignificantLocationChanges()
            lm.allowsBackgroundLocationUpdates = false
            ativo = false
        }
        if #available(iOS 17.0, *) { (sessaoFundo as? CLBackgroundActivitySession)?.invalidate() }
        sessaoFundo = nil
        estado = (autorizado || status == .notDetermined) ? "parado" : "sem_permissao"
    }

    func pedirPermissao(abrirAjustes: Bool) {
        if status == .notDetermined { lm.requestWhenInUseAuthorization() }
        else if !autorizado, abrirAjustes, let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if autorizado { if quer { iniciar() } else if estado == "sem_permissao" { estado = "parado" } }
        else if status != .notDetermined { if ativo { lm.stopUpdatingLocation(); lm.stopMonitoringSignificantLocationChanges(); ativo = false }; estado = "sem_permissao" }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let l = locs.last, l.horizontalAccuracy >= 0, Date().timeIntervalSince(ultimoEnvio) >= 4 else { return }
        ultimoEnvio = Date()
        mandar(l)
    }

    private func mandar(_ l: CLLocation) {
        guard let url = URL(string: base.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/sis/motoboy/pos") else { return }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(sessao, forHTTPHeaderField: "x-sessao")
        let fundo = UIApplication.shared.applicationState != .active
        var corpo: [String: Any] = ["lat": l.coordinate.latitude, "lng": l.coordinate.longitude, "precisao": Int(l.horizontalAccuracy), "app": "ios", "fundo": fundo]
        if l.speed >= 0 { corpo["velocidade"] = l.speed }
        req.httpBody = try? JSONSerialization.data(withJSONObject: corpo)
        // em segundo plano o iPhone pode congelar o app no meio do envio: pede um tempinho pra terminar
        var tarefa = UIBackgroundTaskIdentifier.invalid
        tarefa = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(tarefa); tarefa = .invalid }
        URLSession.shared.dataTask(with: req) { [weak self] dados, resp, _ in
            defer { DispatchQueue.main.async { if tarefa != .invalid { UIApplication.shared.endBackgroundTask(tarefa); tarefa = .invalid } } }
            guard let cod = (resp as? HTTPURLResponse)?.statusCode else { return } // sem internet: tenta no próximo ponto
            let txt = dados.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if cod == 401 || cod == 403 || (cod < 400 && txt.contains("\"ativo\":false")) {
                DispatchQueue.main.async { self?.desligar() }
            }
        }.resume()
    }
}
