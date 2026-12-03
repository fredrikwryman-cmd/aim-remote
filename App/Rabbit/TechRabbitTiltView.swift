import CoreMotion
import SwiftUI
import UIKit
import WebKit

/// Kaninen i 3D. Ligger i det stabila appmålet tillsammans med
/// RabbitTiltDynamics.swift och resursen TechRabbit-Original.html. Inte i
/// widgeten.
@available(iOS 16.0, *)
public struct TechRabbitTiltView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let bundle: Bundle
    private let isActive: Bool
    private let recenterID: Int
    private let light: Bool

    /// `light` väljer den ljusa sidan, som har samma modell och samma lutning
    /// som den mörka men ljus bakgrund och vit kanin.
    public init(bundle: Bundle = .main, isActive: Bool = true, recenterID: Int = 0,
                light: Bool = false) {
        self.bundle = bundle
        self.isActive = isActive
        self.recenterID = recenterID
        self.light = light
    }

    /// Den ritade kaninens andel av webbytan, mätt i scenens vertexdata
    /// (direktiv 32). Ytan är alltid större än kaninen i den.
    public static let drawnWidthShare: CGFloat = 0.50941
    public static let drawnHeightShare: CGFloat = 0.75753
    public static let aspect: CGFloat = 190.0 / 180.0

    /// Den webbyta som behövs för att den ritade kaninen ska bli så här hög.
    public static func surface(forDrawnHeight height: CGFloat) -> CGSize {
        let h = height / drawnHeightShare
        return CGSize(width: h / aspect, height: h)
    }

    public var body: some View {
        RabbitWebSurface(bundle: bundle, running: isActive && scenePhase == .active && !reduceMotion,
                         recenterID: recenterID,
                         resource: light ? "TechRabbit-Ljus" : "TechRabbit-Original")
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

@available(iOS 16.0, *)
@MainActor
private struct RabbitWebSurface: UIViewRepresentable {
    let bundle: Bundle
    let running: Bool
    let recenterID: Int
    let resource: String

    func makeCoordinator() -> RabbitDriver { RabbitDriver() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(WKUserScript(
            source: "window.TECHRABBIT_EMBEDDED = true;",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // Sidan märks som dekoration för hjälpmedel. WebKit bygger sitt
        // tillgänglighetsträd ur webbinnehållet och lägger det i appens träd
        // som en egen behållare; `accessibilityElementsHidden` på WKWebView
        // räcker inte för att hålla den utanför. Säger sidan själv att den
        // inte är innehåll skapas ingen behållare. Inget i HTML-filerna är
        // ändrat: attributen sätts här, och de ritar ingenting.
        config.userContentController.addUserScript(WKUserScript(
            source: "document.documentElement.setAttribute('aria-hidden','true');"
                + "document.documentElement.setAttribute('role','presentation');",
            injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.underPageBackgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.isUserInteractionEnabled = false
        // Kaninen är en dekoration och ska inte finnas i
        // tillgänglighetsträdet. `.accessibilityHidden(true)` på SwiftUI-sidan
        // räckte inte: webbvyn bär med sig WebKits egen
        // tillgänglighetsbehållare, och den behållaren vann över panelernas
        // `.isModal`. Följden var att en öppen panel inte syntes för
        // XCUITest alls — trädet innehöll bara knappen som kaninen satt i.
        // Här stängs hela webbvyns träd av, vilket varken ändrar utseende,
        // placering eller vad knappen gör.
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        context.coordinator.attach(view: view, bundle: bundle, resource: resource)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.update(running: running, recenterID: recenterID,
                                   resource: resource, bundle: bundle)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: RabbitDriver) {
        coordinator.detach()
    }
}

@available(iOS 16.0, *)
@MainActor
private final class RabbitDriver: NSObject, WKNavigationDelegate {
    private weak var view: WKWebView?
    private var allowedURL: URL?
    private var dynamics = RabbitTiltDynamics()
    private var display: CADisplayLink?
    private var loaded = false
    private var running = false
    private var pending = false
    private var lastPose = SIMD4<Double>.zero
    private var lastRecenter = 0

    private var resource = ""

    func attach(view: WKWebView, bundle: Bundle, resource: String) {
        self.view = view
        view.navigationDelegate = self
        load(resource: resource, bundle: bundle)
    }

    /// Laddar sidan. Byter temat blir det en ny fil, och då laddas den om.
    private func load(resource: String, bundle: Bundle) {
        guard let view else { return }
        guard let url = bundle.url(forResource: resource, withExtension: "html") else {
            #if DEBUG
            print("TechRabbit: missing \(resource).html resource")
            #endif
            return
        }
        self.resource = resource
        loaded = false
        stop()
        allowedURL = url
        view.loadFileURL(url, allowingReadAccessTo: url)
    }

    func update(running: Bool, recenterID: Int, resource: String, bundle: Bundle) {
        if resource != self.resource { load(resource: resource, bundle: bundle) }
        self.running = running
        if lastRecenter != recenterID {
            dynamics.recenter()
            lastRecenter = recenterID
        }
        reconcile()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allowed = navigationAction.request.url?.standardizedFileURL == allowedURL?.standardizedFileURL
        decisionHandler(allowed && allowedURL != nil ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        reconcile()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        pending = false
        stop()
        if let url = allowedURL { webView.loadFileURL(url, allowingReadAccessTo: url) }
    }

    private func reconcile() {
        guard loaded, running, TRDeviceMotion.shared.isAvailable else {
            if display != nil { stop() }
            return
        }
        guard display == nil else { return }
        // Nollpunkten behålls mellan starterna. Förut kastades hela
        // lutningstillståndet varje gång sensorn startade om, och sedan
        // direktiv 39 startar den om betydligt oftare: tre kaniner som
        // kommer och går, och en sida som laddas om vid temabyte.
        // Varje omstart tog då en ny nollpunkt ur den vinkel telefonen
        // råkade ha, vilket äter upp sidledsutslaget — det ligger inom
        // 20 grader, medan upp och ned har hela 32 att röra sig i.
        TRDeviceMotion.shared.start()
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        display = link
    }

    @objc private func frame(_ clock: CADisplayLink) {
        guard let g = TRDeviceMotion.shared.gravity, let view else { return }
        let orientation = view.window?.windowScene?.interfaceOrientation ?? .portrait
        let sample: SIMD3<Double>
        switch orientation {
        case .landscapeLeft: sample = SIMD3(-g.y, g.x, g.z)
        case .landscapeRight: sample = SIMD3(g.y, -g.x, g.z)
        case .portraitUpsideDown: sample = SIMD3(-g.x, -g.y, g.z)
        default: sample = SIMD3(g.x, g.y, g.z)
        }
        let pose = dynamics.ingest(gravity: sample, screenOrientation: orientation.rawValue,
                                   delta: clock.targetTimestamp - clock.timestamp)
        // Sidledsaxeln vänds här, på ett ställe: lutas telefonen åt höger ska
        // kaninen titta åt vänster. Öronens eftersläpning i sidled följer med,
        // annars drar de åt andra hållet än huvudet. Upp och ned är orört, och
        // rörelsematematiken i RabbitTiltDynamics är orörd.
        let value = SIMD4(-pose.head.x, pose.head.y, -pose.ears.x, pose.ears.y)
        let difference = value - lastPose
        guard !pending, max(abs(difference.x), abs(difference.y),
                            abs(difference.z), abs(difference.w)) > 0.0007 else { return }
        lastPose = value
        pending = true
        view.evaluateJavaScript("window.techRabbitPose?.(\(value.x),\(value.y),\(value.z),\(value.w));") {
            [weak self] _, _ in self?.pending = false
        }
    }

    private func stop() {
        let wasRunning = display != nil
        display?.invalidate()
        display = nil
        // Bara den som startat sensorn lämnar tillbaka den.
        if wasRunning { TRDeviceMotion.shared.stop() }
        lastPose = .zero
        view?.evaluateJavaScript("window.techRabbitPose?.(0,0,0,0);", completionHandler: nil)
    }

    func detach() {
        stop()
        view?.stopLoading()
        view?.navigationDelegate = nil
        view = nil
        allowedURL = nil
    }
}
