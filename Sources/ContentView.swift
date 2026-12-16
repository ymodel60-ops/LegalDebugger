import SwiftUI
import WebKit
import Darwin

// MARK: - システム & 地域情報取得エンジン
class DeviceMetrics: ObservableObject {
    @Published var batteryLevel: Int = 0
    @Published var batteryState: String = "Unknown"
    @Published var thermalState: String = "Normal"
    @Published var isLowPower: Bool = false
    
    @Published var totalDisk: String = "-"
    @Published var freeDisk: String = "-"
    @Published var usedDiskRatio: Double = 0.0
    
    @Published var totalRAM: String = "-"
    @Published var usedRAM: String = "-"
    @Published var ramRatio: Double = 0.0
    
    // 地域・ロケール設定
    @Published var regionCode: String = "-"
    @Published var preferredLanguage: String = "-"
    @Published var timeZoneInfo: String = "-"
    @Published var currencyCode: String = "-"
    @Published var calendarIdentifier: String = "-"
    
    @Published var osVersion: String = ""
    @Published var uptime: String = ""
    
    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        refresh()
    }
    
    func refresh() {
        // バッテリー関連
        let level = UIDevice.current.batteryLevel
        batteryLevel = level < 0 ? 100 : Int(level * 100)
        
        switch UIDevice.current.batteryState {
        case .charging: batteryState = "充電中 (Charging)"
        case .full: batteryState = "フル充電 (Full)"
        case .unplugged: batteryState = "バッテリー駆動 (Unplugged)"
        default: batteryState = "取得不可 (Unknown)"
        }
        
        isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermalState = "正常 (Nominal)"
        case .fair: thermalState = "やや発熱 (Fair)"
        case .serious: thermalState = "高温注意 (Serious)"
        case .critical: thermalState = "危険温度 (Critical)"
        @unknown default: thermalState = "正常"
        }
        
        // ストレージ関連
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let total = attrs[.systemSize] as? Int64,
           let free = attrs[.systemFreeSize] as? Int64 {
            let used = total - free
            totalDisk = formatBytes(total)
            freeDisk = formatBytes(free)
            usedDiskRatio = Double(used) / Double(total)
        }
        
        // メモリ (RAM) 関連
        let totalMem = ProcessInfo.processInfo.physicalMemory
        totalRAM = formatBytes(Int64(totalMem))
        let usedMem = getUsedMemory()
        usedRAM = formatBytes(Int64(usedMem))
        ramRatio = Double(usedMem) / Double(totalMem)
        
        // 地域・ロケール設定の取得
        let locale = Locale.current
        let rCode = locale.region?.identifier ?? "Unknown"
        let rName = locale.localizedString(forRegionCode: rCode) ?? ""
        regionCode = rName.isEmpty ? rCode : "\(rName) (\(rCode))"
        
        let langCode = Locale.preferredLanguages.first ?? locale.identifier
        let langName = locale.localizedString(forIdentifier: langCode) ?? ""
        preferredLanguage = langName.isEmpty ? langCode : "\(langName) [\(langCode)]"
        
        let tz = TimeZone.current
        let offsetHours = tz.secondsFromGMT() / 3600
        let sign = offsetHours >= 0 ? "+" : ""
        timeZoneInfo = "\(tz.identifier) (GMT\(sign)\(offsetHours))"
        
        currencyCode = locale.currency?.identifier ?? "Unknown"
        calendarIdentifier = "\(locale.calendar.identifier)"
        
        // OS & 稼働時間
        osVersion = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        let up = ProcessInfo.processInfo.systemUptime
        let hours = Int(up) / 3600
        let mins = (Int(up) % 3600) / 60
        uptime = "\(hours)時間 \(mins)分"
    }
    
    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
    
    private func getUsedMemory() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return kerr == KERN_SUCCESS ? info.resident_size : 0
    }
}

// MARK: - Webブラウザ状態管理コントローラー
class BrowserController: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false
    @Published var currentURLString: String = ""
    
    weak var webView: WKWebView?
    
    func load(_ url: URL) {
        currentURLString = url.absoluteString
        webView?.load(URLRequest(url: url))
    }
    
    func goBack() {
        webView?.goBack()
    }
    
    func goForward() {
        webView?.goForward()
    }
    
    func reloadOrStop() {
        if isLoading {
            webView?.stopLoading()
        } else {
            webView?.reload()
        }
    }
    
    private func syncState(_ webView: WKWebView) {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        isLoading = webView.isLoading
        if let urlStr = webView.url?.absoluteString, !urlStr.isEmpty {
            currentURLString = urlStr
        }
    }
    
    // WKNavigationDelegate
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        syncState(webView)
    }
    
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        syncState(webView)
    }
    
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        syncState(webView)
    }
    
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        syncState(webView)
    }
    
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        syncState(webView)
    }
}

// MARK: - メイン画面
struct ContentView: View {
    @StateObject private var metrics = DeviceMetrics()
    @State private var showSecretTerminal = false
    
    var body: some View {
        ZStack {
            // 表の画面：クリーンなシステムモニター
            NavigationView {
                List {
                    Section(header: Text("バッテリー & サーマル状態")) {
                        HStack {
                            Label("バッテリー残量", systemImage: "battery.75")
                            Spacer()
                            Text("\(metrics.batteryLevel)%")
                                .bold()
                        }
                        HStack {
                            Label("ステータス", systemImage: "bolt.fill")
                            Spacer()
                            Text(metrics.batteryState)
                                .foregroundColor(.secondary)
                        }
                        HStack {
                            Label("本体温度レベル", systemImage: "thermometer.medium")
                            Spacer()
                            Text(metrics.thermalState)
                                .foregroundColor(metrics.thermalState.contains("正常") ? .green : .orange)
                        }
                        HStack {
                            Label("低電力モード", systemImage: "leaf.fill")
                            Spacer()
                            Text(metrics.isLowPower ? "ON" : "OFF")
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    Section(header: Text("ストレージ容量")) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("利用可能スペース", systemImage: "internaldrive")
                                Spacer()
                                Text(metrics.freeDisk)
                                    .bold()
                                    .foregroundColor(.blue)
                            }
                            ProgressView(value: metrics.usedDiskRatio)
                            Text("総容量: \(metrics.totalDisk)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    
                    Section(header: Text("メモリ (RAM)")) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("アプリ使用メモリ / 物理総量", systemImage: "memorychip")
                                Spacer()
                                Text("\(metrics.usedRAM) / \(metrics.totalRAM)")
                                    .font(.subheadline)
                            }
                            ProgressView(value: metrics.ramRatio)
                                .tint(.purple)
                        }
                        .padding(.vertical, 4)
                    }
                    
                    Section(header: Text("地域・ロケール設定")) {
                        HStack {
                            Label("国 / 地域", systemImage: "globe")
                            Spacer()
                            Text(metrics.regionCode)
                                .foregroundColor(.secondary)
                        }
                        HStack {
                            Label("優先言語", systemImage: "character.bubble")
                            Spacer()
                            Text(metrics.preferredLanguage)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        HStack {
                            Label("タイムゾーン", systemImage: "clock")
                            Spacer()
                            Text(metrics.timeZoneInfo)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        HStack {
                            Label("通貨 / 暦法", systemImage: "yensign.circle")
                            Spacer()
                            Text("\(metrics.currencyCode) / \(metrics.calendarIdentifier)")
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    Section(header: Text("デバイス情報")) {
                        HStack {
                            Text("システム")
                            Spacer()
                            Text(metrics.osVersion).foregroundColor(.secondary)
                        }
                        HStack {
                            Text("連続稼働時間")
                            Spacer()
                            Text(metrics.uptime).foregroundColor(.secondary)
                        }
                    }
                }
                .navigationTitle("LegalDebugger")
                .toolbar {
                    Button(action: { metrics.refresh() }) {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            
            // 左端からのスワイプ検知用透明エリア（幅25pt）
            HStack {
                Color.clear
                    .frame(width: 25)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 30)
                            .onEnded { value in
                                if value.translation.width > 50 {
                                    let generator = UIImpactFeedbackGenerator(style: .medium)
                                    generator.impactOccurred()
                                    withAnimation(.spring()) {
                                        showSecretTerminal = true
                                    }
                                }
                            }
                    )
                Spacer()
            }
            
            // 裏コマンド：ターミナル風シークレットブラウザ
            if showSecretTerminal {
                SecretTerminalView(isPresented: $showSecretTerminal)
                    .transition(.move(edge: .leading))
                    .zIndex(10)
            }
        }
    }
}

// MARK: - 裏画面：ターミナル風ブラウザ & ネットワーク診断
struct SecretTerminalView: View {
    @Binding var isPresented: Bool
    @StateObject private var browser = BrowserController()
    @State private var commandInput: String = ""
    @State private var activeURL: URL? = nil
    @State private var copiedFeedback: Bool = false
    @State private var logs: [String] = [
        "root@legaldebugger:~# init stealth_shell --no-history",
        "[OK] Sandbox proxy initialized.",
        "[INFO] Commands: 'ip', 'locale', 'clear', 'exit'",
        "[INFO] Or enter URL (e.g. https://google.com) / search query."
    ]
    
    var body: some View {
        VStack(spacing: 0) {
            // ターミナルヘッダー
            HStack {
                Text("root@legaldebugger:~#")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.green)
                Spacer()
                if activeURL != nil {
                    Button("CLOSE WEB") {
                        activeURL = nil
                        browser.currentURLString = ""
                        logs.append("root@legaldebugger:~# web session closed.")
                    }
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.yellow)
                    .padding(.trailing, 8)
                }
                Button("[EXIT]") {
                    withAnimation(.spring()) {
                        isPresented = false
                    }
                }
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.red)
            }
            .padding(10)
            .background(Color.black)
            
            // コマンド入力（URLバー）
            HStack {
                Text(">")
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.green)
                TextField("ip / locale / https://google.com", text: $commandInput, onCommit: executeCommand)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.green)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)
                if !commandInput.isEmpty {
                    Button(action: { commandInput = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.gray)
                    }
                }
            }
            .padding(10)
            .background(Color(white: 0.1))
            
            // 読み込み中インジケータバー
            if activeURL != nil && browser.isLoading {
                ProgressView()
                    .progressViewStyle(LinearProgressViewStyle(tint: .green))
                    .frame(height: 2)
                    .background(Color.black)
            } else {
                Divider().background(Color.green)
            }
            
            // メイン表示エリア（Webビューまたはログ）
            if let url = activeURL {
                WebViewContainer(initialURL: url, controller: browser)
                
                // ブラウザ操作ナビゲーションバー（戻る・進む・再読み込み・URLコピー）
                Divider().background(Color.green)
                HStack(spacing: 16) {
                    // 戻る
                    Button(action: { browser.goBack() }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(browser.canGoBack ? .green : Color.gray.opacity(0.4))
                            .frame(width: 32, height: 32)
                    }
                    .disabled(!browser.canGoBack)
                    
                    // 進む
                    Button(action: { browser.goForward() }) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(browser.canGoForward ? .green : Color.gray.opacity(0.4))
                            .frame(width: 32, height: 32)
                    }
                    .disabled(!browser.canGoForward)
                    
                    // 再読み込み / 停止
                    Button(action: { browser.reloadOrStop() }) {
                        Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.green)
                            .frame(width: 32, height: 32)
                    }
                    
                    // 現在のURLプレビュー（タップでコマンド欄に引用可能）
                    Text(browser.currentURLString)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(.green.opacity(0.85))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onTapGesture {
                            commandInput = browser.currentURLString
                        }
                    
                    // URLコピーボタン
                    Button(action: copyCurrentURL) {
                        HStack(spacing: 4) {
                            Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                            Text(copiedFeedback ? "COPIED" : "COPY")
                        }
                        .font(.system(.caption2, design: .monospaced))
                        .bold()
                        .foregroundColor(copiedFeedback ? .black : .green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(copiedFeedback ? Color.green : Color(white: 0.15))
                        .cornerRadius(4)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.green, lineWidth: 1)
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black)
                
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(logs.enumerated()), id: \.offset) { index, log in
                                Text(log)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.green)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                                    .id(index)
                            }
                        }
                        .padding()
                    }
                    .background(Color.black)
                    .onChange(of: logs.count) { _ in
                        if let last = logs.indices.last {
                            withAnimation {
                                proxy.scrollTo(last, anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
    }
    
    private func copyCurrentURL() {
        let target = browser.currentURLString
        guard !target.isEmpty else { return }
        UIPasteboard.general.string = target
        
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
        
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copiedFeedback = false
        }
    }
    
    private func executeCommand() {
        let trimmed = commandInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        let cmd = trimmed.lowercased()
        logs.append("root@legaldebugger:~# \(trimmed)")
        commandInput = ""
        
        switch cmd {
        case "exit", "quit":
            withAnimation { isPresented = false }
            return
            
        case "clear":
            activeURL = nil
            logs = ["root@legaldebugger:~# console cleared."]
            return
            
        case "help":
            activeURL = nil
            logs.append("[HELP] Available commands:")
            logs.append("  ip / ifconfig : Show Global IP, Region, ISP & Local IP")
            logs.append("  locale        : Dump raw device region & timezone")
            logs.append("  clear         : Clear terminal logs")
            logs.append("  exit          : Return to LegalDebugger UI")
            logs.append("  <url / text>  : Open website or Google search")
            return
            
        case "locale":
            activeURL = nil
            let loc = Locale.current
            logs.append("[LOCALE] Identifier : \(loc.identifier)")
            logs.append("[LOCALE] Region     : \(loc.region?.identifier ?? "N/A")")
            logs.append("[LOCALE] Languages  : \(Locale.preferredLanguages.joined(separator: ", "))")
            logs.append("[LOCALE] TimeZone   : \(TimeZone.current.identifier)")
            return
            
        case "ip", "ifconfig":
            activeURL = nil
            fetchIPDetails()
            return
            
        default:
            if let url = formatToURL(trimmed) {
                if activeURL != nil {
                    browser.load(url)
                } else {
                    activeURL = url
                    browser.currentURLString = url.absoluteString
                }
            }
        }
    }
    
    // MARK: - グローバルIP・接続地域・プロバイダ情報 & ローカルIP取得
    private func fetchIPDetails() {
        let localIP = getLocalIPAddress() ?? "Unavailable"
        logs.append("[NET] Local IPv4 (en0) : \(localIP)")
        logs.append("[NET] Querying external Geo-IP node...")
        
        guard let url = URL(string: "https://ipwho.is/") else { return }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 8.0
        
        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                if let error = error {
                    logs.append("[ERR] Geo-IP lookup failed: \(error.localizedDescription)")
                    return
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    logs.append("[ERR] Invalid JSON response.")
                    return
                }
                
                let ip = json["ip"] as? String ?? "Unknown"
                let country = json["country"] as? String ?? "Unknown"
                let countryCode = json["country_code"] as? String ?? ""
                let region = json["region"] as? String ?? ""
                let city = json["city"] as? String ?? ""
                let conn = json["connection"] as? [String: Any]
                let isp = conn?["isp"] as? String ?? "Unknown"
                
                logs.append("[OK]  Global IPv4      : \(ip)")
                logs.append("[OK]  Geo Location     : \(country) (\(countryCode)) / \(region) \(city)")
                logs.append("[OK]  ISP / Carrier    : \(isp)")
            }
        }.resume()
    }
    
    private func getLocalIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0 {
            var ptr = ifaddr
            while ptr != nil {
                defer { ptr = ptr?.pointee.ifa_next }
                guard let interface = ptr?.pointee else { continue }
                let addrFamily = interface.ifa_addr.pointee.sa_family
                if addrFamily == UInt8(AF_INET) {
                    let name = String(cString: interface.ifa_name)
                    if name == "en0" || name == "pdp_ip0" {
                        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                                    &hostname, socklen_t(hostname.count),
                                    nil, socklen_t(0), NI_NUMERICHOST)
                        address = String(cString: hostname)
                    }
                }
            }
            freeifaddrs(ifaddr)
        }
        return address
    }
    
    private func formatToURL(_ input: String) -> URL? {
        if input.lowercased().hasPrefix("http://") || input.lowercased().hasPrefix("https://") {
            return URL(string: input)
        } else if input.contains(".") && !input.contains(" ") {
            return URL(string: "https://\(input)")
        } else {
            let query = input.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            return URL(string: "https://www.google.com/search?q=\(query)")
        }
    }
}

// MARK: - WKWebView ラッパー
struct WebViewContainer: UIViewRepresentable {
    let initialURL: URL
    @ObservedObject var controller: BrowserController
    
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent() // 履歴・Cookieを残さないシークレット仕様
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = controller
        webView.allowsBackForwardNavigationGestures = true // スワイプでの戻る・進むも有効化
        controller.webView = webView
        webView.load(URLRequest(url: initialURL))
        return webView
    }
    
    func updateUIView(_ uiView: WKWebView, context: Context) {
        // 遷移操作はBrowserController経由で行うため、再描画時の強制リロードを防止
    }
}
