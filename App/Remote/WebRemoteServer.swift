import Foundation
import Network

/// iPhone / iPad のブラウザから操作するための小さな HTTP サーバー。専用アプリ無しで、同じ Wi-Fi から開くだけ。
///
/// - `GET /` リモコンのページ
/// - `GET /api/state` いまの状態 (JSON)
/// - `GET /api/cmd?address=/scene/1&value=1` OSC と同じ住所で操作 (引数が複数なら `args=-1,1,0`)
@MainActor
final class WebRemoteServer {
    let port: UInt16
    private var listener: NWListener?

    init(port: UInt16) {
        self.port = port
    }

    func start() throws {
        guard listener == nil, let endpointPort = NWEndpoint.Port(rawValue: port) else { return }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: endpointPort)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global(qos: .userInitiated))
            self?.receive(on: connection, buffer: Data())
        }
        listener.start(queue: .global(qos: .userInitiated))
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private nonisolated func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let range = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<range.lowerBound], as: UTF8.self)
                Task { @MainActor in
                    let response = self.respond(toRequestHead: head)
                    connection.send(content: response, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
            } else if isComplete || error != nil || buffer.count > 64 * 1024 {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    private func respond(toRequestHead head: String) -> Data {
        let requestLine = head.split(separator: "\r\n").first.map(String.init) ?? ""
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return Self.response(status: "400 Bad Request", body: Data(), type: "text/plain") }
        let target = String(parts[1])
        let components = URLComponents(string: "http://localhost" + target)
        let path = components?.path ?? "/"

        switch path {
        case "/", "/index.html":
            return Self.response(status: "200 OK", body: Data(Self.page.utf8), type: "text/html; charset=utf-8")
        case "/api/state":
            let json = (try? JSONSerialization.data(withJSONObject: RemoteCommands.snapshot())) ?? Data("{}".utf8)
            return Self.response(status: "200 OK", body: json, type: "application/json")
        case "/api/cmd":
            let items = components?.queryItems ?? []
            guard let address = items.first(where: { $0.name == "address" })?.value, address.hasPrefix("/") else {
                return Self.response(status: "400 Bad Request", body: Data(), type: "text/plain")
            }
            var arguments: [OSCArgument] = []
            if let value = items.first(where: { $0.name == "value" })?.value, let number = Double(value) {
                arguments = [.float(Float(number))]
            } else if let list = items.first(where: { $0.name == "args" })?.value {
                // 複数の引数 (面のナッジ: 角, 横, 縦)
                arguments = list.split(separator: ",").compactMap { Double($0) }.map { .float(Float($0)) }
            }
            RemoteCommands.handle(address: address, arguments: arguments)
            let json = (try? JSONSerialization.data(withJSONObject: RemoteCommands.snapshot())) ?? Data("{}".utf8)
            return Self.response(status: "200 OK", body: json, type: "application/json")
        default:
            return Self.response(status: "404 Not Found", body: Data(), type: "text/plain")
        }
    }

    private static func response(status: String, body: Data, type: String) -> Data {
        var head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        head.reserveCapacity(head.count + body.count)
        var data = Data(head.utf8)
        data.append(body)
        return data
    }

    /// このアプリの Mac に、同じネットワークから届く URL の候補。
    static func urls(port: UInt16) -> [String] {
        LocalNetwork.ipv4Addresses().map { "http://\($0):\(port)/" }
    }

    /// リモコンのページ。大きなボタンだけの 1 画面。下半分は壁の前で四隅を合わせるための十字キー。
    private static let page = """
    <!doctype html><html lang="ja"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
    <title>Kasane Mapper</title>
    <style>
    :root { color-scheme: dark; }
    body { margin: 0; padding: 20px; background: #14141a; color: #eee; font: 17px -apple-system, "Hiragino Sans", sans-serif; -webkit-user-select: none; }
    h1 { font-size: 15px; font-weight: 600; color: #9a9aa6; margin: 0 0 14px; }
    h2 { font-size: 13px; font-weight: 600; color: #9a9aa6; margin: 22px 0 10px; }
    .grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 10px; margin-bottom: 10px; }
    .seg { display: grid; grid-template-columns: repeat(5, 1fr); gap: 6px; margin-bottom: 12px; }
    button { border: 0; border-radius: 12px; padding: 18px 8px; font-size: 17px; font-weight: 600; background: #2a2a34; color: #eee; touch-action: manipulation; }
    button.on { background: #f29c1f; color: #101014; }
    button.small { padding: 12px 4px; font-size: 14px; border-radius: 10px; }
    button:disabled { opacity: 0.35; }
    .pad { display: grid; grid-template-columns: repeat(3, 1fr); gap: 10px; max-width: 320px; margin: 0 auto 12px; }
    .pad button { font-size: 24px; padding: 20px 0; }
    .pad .blank { visibility: hidden; }
    select { width: 100%; font-size: 17px; padding: 12px; border-radius: 10px; background: #2a2a34; color: #eee; border: 0; margin-bottom: 10px; }
    .row { display: flex; align-items: center; gap: 12px; margin: 10px 0 8px; }
    input[type=range] { flex: 1; }
    .status { color: #9a9aa6; font-size: 13px; }
    </style></head><body>
    <h1 id="doc">Kasane Mapper</h1>
    <div class="grid" id="scenes"></div>
    <div class="grid">
      <button id="blackout" onclick="cmd('/blackout')">ブラックアウト</button>
      <button id="pattern" onclick="cmd('/pattern')">位置合わせ</button>
      <button id="play" onclick="cmd('/playpause')">再生 / 停止</button>
    </div>
    <div class="row"><span>明るさ</span><input id="brightness" type="range" min="0" max="1" step="0.01" value="1"
      oninput="throttle(()=>cmd('/brightness', this.value))"></div>

    <h2>四隅を合わせる (壁の前で)</h2>
    <select id="surface" onchange="selectSurface()"></select>
    <div class="seg" id="corners"></div>
    <div class="pad">
      <span class="blank"></span><button onclick="nudge(0,-1)">↑</button><span class="blank"></span>
      <button onclick="nudge(-1,0)">←</button><button id="step" class="small" onclick="toggleStep()">1 px</button><button onclick="nudge(1,0)">→</button>
      <span class="blank"></span><button onclick="nudge(0,1)">↓</button><span class="blank"></span>
    </div>
    <div class="grid">
      <button class="small" onclick="transform('rotate', 1)">↺ 1°</button>
      <button class="small" onclick="transform('rotate', -1)">↻ 1°</button>
      <button id="controls" class="small" onclick="cmd('/controls')">壁に枠を表示</button>
      <button class="small" onclick="transform('scale', 1/1.01)">− 1%</button>
      <button class="small" onclick="transform('scale', 1.01)">+ 1%</button>
      <span></span>
    </div>
    <div class="status">「壁に枠を表示」をオンにすると、選んだ面の輪郭と角 (選んだ角は白) がプロジェクターに映ります。</div>
    <p class="status" id="status">接続中…</p>
    <script>
    let timer = null, step = 1, corner = -1;
    const cornerNames = [['全体', -1], ['左上', 0], ['右上', 1], ['右下', 2], ['左下', 3]];
    function throttle(f) { clearTimeout(timer); timer = setTimeout(f, 60); }
    async function cmd(address, value, args) {
      const q = new URLSearchParams({ address }); if (value !== undefined && value !== null) q.set('value', value);
      if (args) q.set('args', args.join(','));
      render(await (await fetch('/api/cmd?' + q)).json());
    }
    function surfaceAddress(op) { return '/surface/' + encodeURIComponent(document.getElementById('surface').value) + '/' + op; }
    function selectSurface() { if (document.getElementById('surface').value) cmd(surfaceAddress('select'), corner); }
    function nudge(dx, dy) { if (document.getElementById('surface').value) cmd(surfaceAddress('nudge'), null, [corner, dx * step, dy * step]); }
    function transform(op, v) { if (document.getElementById('surface').value) cmd(surfaceAddress(op), v); }
    function toggleStep() { step = step === 1 ? 10 : 1; document.getElementById('step').textContent = step + ' px'; }
    function renderCorners() {
      const c = document.getElementById('corners'); c.innerHTML = '';
      cornerNames.forEach(([label, value]) => { const b = document.createElement('button'); b.className = 'small' + (corner === value ? ' on' : ''); b.textContent = label;
        b.onclick = () => { corner = value; renderCorners(); selectSurface(); }; c.appendChild(b); });
    }
    function render(s) {
      document.getElementById('doc').textContent = s.document || 'Kasane Mapper';
      const g = document.getElementById('scenes'); g.innerHTML = '';
      (s.scenes || []).forEach(sc => { const b = document.createElement('button'); b.textContent = sc.number + '. ' + sc.name; if (sc.number === s.activeScene) b.className = 'on'; b.onclick = () => cmd('/scene/' + sc.number); g.appendChild(b); });
      if (!(s.scenes || []).length) { const p = document.createElement('div'); p.className = 'status'; p.style.gridColumn = 'span 3'; p.textContent = 'シーンはまだありません (Mac 側のサイドバーで + を押すと保存できます)'; g.appendChild(p); }
      document.getElementById('blackout').className = s.blackout ? 'on' : '';
      document.getElementById('pattern').className = s.pattern ? 'on' : '';
      document.getElementById('controls').className = 'small' + (s.controls ? ' on' : '');
      document.getElementById('play').textContent = s.paused ? '再生' : '一時停止';
      if (document.activeElement.id !== 'brightness') document.getElementById('brightness').value = s.brightness ?? 1;
      const sel = document.getElementById('surface'), names = (s.surfaces || []).map(x => x.name);
      if (sel.dataset.names !== names.join('\\n')) {
        sel.innerHTML = ''; (s.surfaces || []).forEach(x => { const o = document.createElement('option'); o.value = x.name; o.textContent = x.name + (x.locked ? ' (ロック中)' : ''); sel.appendChild(o); });
        sel.dataset.names = names.join('\\n');
      }
      if (document.activeElement !== sel && s.selected && names.includes(s.selected)) sel.value = s.selected;
      document.getElementById('status').textContent = '接続中';
    }
    async function poll() { try { render(await (await fetch('/api/state')).json()); } catch (e) { document.getElementById('status').textContent = 'Mac に届きません。同じ Wi-Fi か確認してください'; } }
    renderCorners(); poll(); setInterval(poll, 2000);
    </script></body></html>
    """
}

/// この Mac の IPv4 アドレス (Wi-Fi / 有線)。リモコンの URL を案内するために使う。
enum LocalNetwork {
    static func ipv4Addresses() -> [String] {
        var addresses: [String] = []
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return [] }
        defer { freeifaddrs(interfaces) }
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }
            guard let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: current.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                addresses.append(String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
            }
        }
        return addresses
    }
}
