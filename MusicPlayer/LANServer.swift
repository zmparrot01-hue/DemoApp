//
//  LANServer.swift
//  MusicPlayer
//
//  局域网 HTTP 上传服务（Network.framework / NWListener）
//

import Foundation
import Network
import UIKit
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

class LANServer: ObservableObject {
    @Published var isRunning = false
    @Published var isStarting = false
    @Published var localIP: String = ""
    @Published var port: UInt16 = 80
    @Published var uploadProgress: Double = 0      // 0...1
    @Published var uploadingName: String = ""
    @Published var lastMessage: String = ""
    @Published var uploadEnabled: Bool = false     // 必须已新建并进入分类才允许上传

    var onFileUploaded: ((URL) -> Void)?

    private var listener: NWListener?
    private var sessionID: UInt64 = 0              // 防止旧 listener 回调覆盖新状态
    private var startWatchdog: DispatchWorkItem?
    private let queue = DispatchQueue(label: "com.muyin.lanserver", qos: .utility)
    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.muyin.netmonitor", qos: .utility)

    init() {
        // 网络变化时立即刷新 IP，避免首次显示错误地址
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            self?.refreshIP()
        }
        pathMonitor.start(queue: monitorQueue)
        refreshIP()
    }

    deinit {
        pathMonitor.cancel()
    }

    /// 80 端口时地址不带端口号，其他端口才显式带端口
    var serverURL: String {
        guard !localIP.isEmpty else { return "正在获取本机 IP…" }
        return port == 80 ? "http://\(localIP)" : "http://\(localIP):\(port)"
    }

    /// 主动刷新局域网 IP（进入页面 / 开启服务时调用）
    func refreshIP() {
        let ip = Self.wifiIPAddress()
        DispatchQueue.main.async {
            self.localIP = ip ?? ""
        }
    }

    // MARK: - 获取 Wi-Fi 局域网 IP（遍历所有网卡，优先 en0/en1）
    static func wifiIPAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var ptr = firstAddr
        while true {
            let ifa = ptr.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let res = getnameinfo(
                    addr,
                    socklen_t(addr.pointee.sa_len),
                    &hostname, socklen_t(hostname.count),
                    nil, 0, NI_NUMERICHOST
                )
                if res == 0 {
                    let ip = String(cString: hostname)
                    if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") {
                        // 跳过回环与链路本地地址
                    } else if name == "en0" || name == "en1" {
                        return ip
                    } else if fallback == nil {
                        fallback = ip
                    }
                }
            }
            if let next = ifa.ifa_next { ptr = next } else { break }
        }
        return fallback
    }

    // MARK: - 启动 / 停止（即时反馈 + 会话令牌防竞态）
    func start() {
        guard !isStarting, !isRunning else { return }
        guard uploadEnabled else {
            lastMessage = "请先新建并进入一个分类，再开启上传服务"
            return
        }
        // 立刻给按钮反馈，不等待网络层
        isStarting = true
        lastMessage = "正在开启服务…"
        refreshIP()
        sessionID &+= 1
        let mySession = sessionID
        queue.async { [weak self] in
            guard let self = self else { return }
            let ip = Self.wifiIPAddress()
            DispatchQueue.main.async {
                if self.sessionID == mySession { self.localIP = ip ?? "" }
            }
            self.startOnPort(80, allowFallback: true, session: mySession)
        }
    }

    private func startOnPort(_ targetPort: UInt16, allowFallback: Bool, session: UInt64) {
        queue.async { [weak self] in
            guard let self = self, self.sessionID == session else { return }
            guard let nwPort = NWEndpoint.Port(rawValue: targetPort) else {
                DispatchQueue.main.async {
                    guard self.sessionID == session else { return }
                    self.isStarting = false
                    self.lastMessage = "端口无效"
                }
                return
            }
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let newListener: NWListener
            do {
                newListener = try NWListener(using: params, on: nwPort)
            } catch {
                self.handleStartFailure(error, targetPort: targetPort, allowFallback: allowFallback, session: session)
                return
            }
            self.listener = newListener
            newListener.newConnectionHandler = { [weak self] connection in
                guard let self = self, self.sessionID == session else { connection.cancel(); return }
                self.handle(connection: connection)
            }
            newListener.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    DispatchQueue.main.async {
                        guard self.sessionID == session else {
                            newListener.stateUpdateHandler = nil
                            newListener.cancel()
                            return
                        }
                        self.startWatchdog?.cancel()
                        self.startWatchdog = nil
                        self.port = targetPort
                        self.isStarting = false
                        self.isRunning = true
                        self.refreshIP()
                        self.lastMessage = targetPort == 80
                            ? "服务已开启：\(self.serverURL)（无需输入端口号）"
                            : "服务已开启：\(self.serverURL)（80 端口不可用，已自动切换）"
                    }
                case .failed(let err):
                    self.handleStartFailure(err, targetPort: targetPort, allowFallback: allowFallback, session: session)
                case .cancelled:
                    break
                default:
                    break
                }
            }
            newListener.start(queue: self.queue)

            // 看门狗：若 5 秒仍未就绪则给出明确失败提示，避免按钮一直卡在「开启中」
            let wd = DispatchWorkItem { [weak self] in
                DispatchQueue.main.async {
                    guard let self = self, self.sessionID == session, self.isStarting else { return }
                    self.isStarting = false
                    self.isRunning = false
                    self.listener?.stateUpdateHandler = nil
                    let old = self.listener
                    self.listener = nil
                    self.queue.async { old?.cancel() }
                    self.lastMessage = "服务启动超时，请检查 Wi-Fi 后重试"
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.sessionID == session else { return }
                self.startWatchdog = wd
                DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: wd)
            }
        }
    }

    private func handleStartFailure(_ error: Error, targetPort: UInt16, allowFallback: Bool, session: UInt64) {
        if allowFallback && targetPort == 80 {
            // iOS 禁止绑定 80 端口时自动回退到 8080
            queue.async { [weak self] in
                guard let self = self, self.sessionID == session else { return }
                self.listener?.stateUpdateHandler = nil
                self.listener?.cancel()
                self.listener = nil
                self.startOnPort(8080, allowFallback: false, session: session)
            }
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.sessionID == session else { return }
            self.startWatchdog?.cancel()
            self.startWatchdog = nil
            self.isStarting = false
            self.isRunning = false
            self.listener?.stateUpdateHandler = nil
            let old = self.listener
            self.listener = nil
            self.queue.async { old?.cancel() }
            self.lastMessage = "服务启动失败：\(error.localizedDescription)"
        }
    }

    func stop() {
        // 立刻切换状态并作废旧会话，保证「关闭」按钮即时生效
        sessionID &+= 1
        startWatchdog?.cancel()
        startWatchdog = nil
        let old = listener
        listener = nil
        old?.stateUpdateHandler = nil
        queue.async { old?.cancel() }
        isStarting = false
        isRunning = false
        port = 80
        uploadProgress = 0
        uploadingName = ""
        lastMessage = "服务已停止"
    }

    // MARK: - 处理连接
    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, accumulated: Data())
    }

    private func receiveHTTPRequest(on connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1_048_576) { [weak self] data, context, isComplete, error in
            guard let self = self else { return }
            var buffer = accumulated
            if let d = data { buffer.append(d) }

            if let headerEnd = Self.findHeaderEnd(in: buffer) {
                let headerData = buffer.subdata(in: 0..<headerEnd)
                let headerString = String(data: headerData, encoding: .utf8) ?? ""
                let contentLength = Self.contentLength(from: headerString)
                let bodyStart = headerEnd + 4
                let bodySoFar = buffer.count - bodyStart

                if let expected = contentLength, bodySoFar < expected {
                    // 上传中，更新进度
                    let p = Double(bodySoFar) / Double(expected)
                    DispatchQueue.main.async {
                        self.uploadProgress = min(0.99, p)
                    }
                    if !(error != nil || isComplete) {
                        self.receiveHTTPRequest(on: connection, accumulated: buffer)
                    } else {
                        self.finishAndRespond(connection: connection, buffer: nil, header: headerString)
                    }
                    return
                }

                // 请求完整
                self.finishAndRespond(connection: connection, buffer: buffer, header: headerString)
                return
            }

            if error != nil || isComplete {
                self.finishAndRespond(connection: connection, buffer: buffer, header: "")
                return
            }
            self.receiveHTTPRequest(on: connection, accumulated: buffer)
        }
    }

    private func finishAndRespond(connection: NWConnection, buffer: Data?, header: String) {
        let isUpload = header.hasPrefix("POST")
        // 未创建 / 未进入分类时，服务端直接拒绝上传，避免「上传成功但无内容」
        if isUpload && !uploadEnabled {
            let bodyString = "{\"ok\":false,\"message\":\"请先在 App 中新建并进入分类\"}"
            let response = "HTTP/1.1 403 Forbidden\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(bodyString.utf8.count)\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n\(bodyString)"
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }
        var succeeded = true
        if isUpload, let data = buffer, let headerEnd = Self.findHeaderEnd(in: data), headerEnd + 4 <= data.count {
            let body = data.subdata(in: (headerEnd + 4)..<data.count)
            succeeded = self.processUpload(body: body, header: header)
        }

        let bodyString = isUpload
            ? "{\"ok\":\(succeeded ? "true" : "false"),\"message\":\"\(succeeded ? "上传成功" : "上传失败")\"}"
            : (uploadEnabled ? Self.uploadPageHTML() : Self.lockedPageHTML())
        let contentType = isUpload ? "application/json; charset=utf-8" : "text/html; charset=utf-8"
        let response = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(bodyString.utf8.count)\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n\(bodyString)"
        let respData = Data(response.utf8)
        connection.send(content: respData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - 解析 multipart 并保存文件
    private func processUpload(body: Data, header: String) -> Bool {
        guard let boundary = Self.boundary(from: header) else { return false }
        let marker = Data("--\(boundary)".utf8)
        var parts = Self.split(data: body, separator: marker)
        // 去掉开头空段和结尾 "--"
        parts = parts.filter { $0.count > 0 && !$0.starts(with: Data("--".utf8)) }

        var saved = 0
        for part in parts {
            if let (filename, fileData) = Self.parsePart(part), !fileData.isEmpty {
                let safeName = filename.isEmpty ? "\(UUID().uuidString).mp3" : filename
                let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let saveURL = docDir.appendingPathComponent(safeName)
                do {
                    try fileData.write(to: saveURL)
                    saved += 1
                    DispatchQueue.main.async {
                        self.uploadingName = safeName
                        self.lastMessage = "已接收：\(safeName)"
                    }
                    onFileUploaded?(saveURL)
                } catch {
                    DispatchQueue.main.async { self.lastMessage = "保存失败：\(error.localizedDescription)" }
                }
            }
        }
        DispatchQueue.main.async { self.uploadProgress = saved > 0 ? 1.0 : 0 }
        return saved > 0
    }

    // MARK: - 工具
    private static func findHeaderEnd(in data: Data) -> Int? {
        let needle = Data("\r\n\r\n".utf8)
        let max = data.count - needle.count
        guard max >= 0 else { return nil }
        for i in 0...max {
            if data.subdata(in: i..<(i + needle.count)) == needle { return i }
        }
        return nil
    }

    private static func contentLength(from header: String) -> Int? {
        for line in header.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("content-length:") {
                let v = line.components(separatedBy: ":").dropFirst().joined(separator: ":")
                return Int(v.trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    private static func boundary(from header: String) -> String? {
        for line in header.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("content-type:") && line.lowercased().contains("boundary=") {
                let comps = line.components(separatedBy: "boundary=")
                if comps.count > 1 {
                    var b = comps[1].trimmingCharacters(in: .whitespaces)
                    if b.hasPrefix("\"") && b.hasSuffix("\"") {
                        b = String(b.dropFirst().dropLast())
                    }
                    return b
                }
            }
        }
        return nil
    }

    private static func split(data: Data, separator: Data) -> [Data] {
        var result: [Data] = []
        var start = data.startIndex
        let max = data.count - separator.count
        guard max >= 0 else { return [data] }
        var i = 0
        while i <= max {
            if data.subdata(in: i..<(i + separator.count)) == separator {
                result.append(data.subdata(in: start..<i))
                i += separator.count
                start = i
            } else {
                i += 1
            }
        }
        result.append(data.subdata(in: start..<data.count))
        return result
    }

    private static func parsePart(_ part: Data) -> (String, Data)? {
        guard let headEnd = findHeaderEnd(in: part) else { return nil }
        let head = String(data: part.subdata(in: 0..<headEnd), encoding: .utf8) ?? ""
        var filename = ""
        for line in head.components(separatedBy: "\r\n") {
            if line.lowercased().contains("filename=") {
                let comps = line.components(separatedBy: "filename=")
                if comps.count > 1 {
                    var fn = comps[1].trimmingCharacters(in: .whitespaces)
                    if fn.hasPrefix("\"") {
                        fn = fn.dropFirst().components(separatedBy: "\"").first ?? ""
                    }
                    filename = fn
                }
            }
        }
        var bodyStart = headEnd + 4
        var bodyEnd = part.count
        // 去掉结尾 \r\n
        if bodyEnd >= 2 {
            let tail = part.subdata(in: (bodyEnd - 2)..<bodyEnd)
            if tail == Data("\r\n".utf8) { bodyEnd -= 2 }
        }
        guard bodyEnd > bodyStart else { return nil }
        let fileData = part.subdata(in: bodyStart..<bodyEnd)
        return (filename, fileData)
    }

    // MARK: - 未选择分类时的锁定提示页
    private static func lockedPageHTML() -> String {
        """
        <!DOCTYPE html>
        <html lang="zh-CN"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>慕音 · 音乐导入</title>
        <style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
        background:#0B0D14;color:#fff;font-family:-apple-system,sans-serif;padding:24px}
        .card{max-width:420px;background:#161A26;border:1px solid #2A3042;border-radius:20px;padding:32px;text-align:center}
        h1{font-size:22px;margin:12px 0}p{color:#8A90A6;font-size:14px;line-height:1.6}</style>
        </head><body><div class="card">
        <div style="font-size:44px">&#128274;</div>
        <h1>尚未选择导入分类</h1>
        <p>请先在「慕音」App 的「音乐分类」中新建分类，<br>并在「音乐导入」页选中该分类后再开启上传服务。</p>
        </div></body></html>
        """
    }

    // MARK: - 上传网页（待上传列表 + 每文件独立进度条）
    private static func uploadPageHTML() -> String {
        """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>慕音 · 音乐导入</title>
        <style>
          * { box-sizing: border-box; }
          body { margin:0; font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;
                 background:linear-gradient(160deg,#0B0D14,#1D2231); color:#fff; min-height:100vh;
                 display:flex; align-items:flex-start; justify-content:center; padding:24px; }
          .card { width:100%; max-width:560px; background:#161A26; border:1px solid #2A3042;
                  border-radius:20px; padding:28px; box-shadow:0 20px 60px rgba(0,0,0,.4); }
          .logo { width:52px; height:52px; border-radius:14px;
                  background:linear-gradient(135deg,#7C8CFF,#B06CFF); display:flex;
                  align-items:center; justify-content:center; font-size:26px; margin-bottom:16px; }
          h1 { margin:0 0 6px; font-size:24px; }
          p  { margin:0 0 20px; color:#8A90A6; font-size:14px; }
          .drop { display:block; border:2px dashed #3A4260; border-radius:14px; padding:30px 20px;
                  text-align:center; cursor:pointer; transition:.2s; background:#1D2231; }
          .drop:hover, .drop.hover { border-color:#7C8CFF; background:#232940; }
          input[type=file] { display:none; }
          .btn { display:block; width:100%; margin-top:16px; padding:14px; border:none; border-radius:12px;
                 background:linear-gradient(135deg,#7C8CFF,#B06CFF); color:#fff; font-size:16px;
                 font-weight:600; cursor:pointer; }
          .btn:disabled { opacity:.45; cursor:not-allowed; }
          .section { margin-top:20px; font-size:13px; color:#8A90A6; font-weight:600; }
          .queue { margin-top:10px; max-height:340px; overflow:auto; }
          .file { background:#1D2231; border-radius:10px; padding:12px 14px; margin-bottom:8px; }
          .fhead { display:flex; justify-content:space-between; align-items:center; gap:10px; }
          .fname { font-size:14px; font-weight:500; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
          .fmeta { font-size:12px; color:#8A90A6; flex-shrink:0; }
          .bar { height:6px; background:#0B0D14; border-radius:4px; overflow:hidden; margin-top:9px; }
          .bar > i { display:block; height:100%; width:0;
                     background:linear-gradient(90deg,#7C8CFF,#4AD9A4); transition:width .15s; }
          .fstatus { font-size:11px; color:#8A90A6; margin-top:6px; text-align:right; }
          .fstatus.ok { color:#4AD9A4; }
          .fstatus.err { color:#FF5A6E; }
          .summary { margin-top:14px; padding:12px 14px; background:#121624; border-radius:10px; display:none; }
          .stitle { display:flex; justify-content:space-between; font-size:12px; color:#8A90A6; }
        </style>
        </head>
        <body>
          <div class="card">
            <div class="logo">&#9835;</div>
            <h1>慕音 · 音乐导入</h1>
            <p>选择或拖入音乐文件，上传到手机当前分类</p>
            <label class="drop" id="drop">
              <div style="font-size:40px;margin-bottom:8px">&#9099;</div>
              <div style="font-size:16px">点击选择音乐文件，或拖放到此处</div>
              <div style="font-size:13px;color:#8A90A6;margin-top:6px">支持 MP3 / M4A / WAV / FLAC，可多选</div>
              <input type="file" id="file" multiple accept="audio/*,.mp3,.m4a,.wav,.flac">
            </label>
            <button class="btn" id="upload" disabled>开始上传</button>
            <div class="summary" id="summary">
              <div class="stitle"><span>总进度</span><span id="totalPct">0%</span></div>
              <div class="bar"><i id="totalBar"></i></div>
            </div>
            <div class="section" id="qtitle" style="display:none">待上传列表</div>
            <div class="queue" id="queue"></div>
          </div>
          <script>
            const fileInput = document.getElementById('file');
            const dropZone = document.getElementById('drop');
            const uploadBtn = document.getElementById('upload');
            const queue = document.getElementById('queue');
            const qtitle = document.getElementById('qtitle');
            const summary = document.getElementById('summary');
            const totalBar = document.getElementById('totalBar');
            const totalPct = document.getElementById('totalPct');
            let files = [];
            let statuses = [];

            function esc(s){ return s.replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
            function fmtSize(n){ return n < 1048576 ? (n/1024).toFixed(1)+' KB' : (n/1048576).toFixed(2)+' MB'; }

            function setFiles(list){
              files = Array.from(list);
              statuses = files.map(() => ({ pct: 0, state: '待上传' }));
              queue.innerHTML = '';
              files.forEach((f, i) => {
                const row = document.createElement('div');
                row.className = 'file';
                row.innerHTML = '<div class="fhead"><span class="fname">'+esc(f.name)+'</span><span class="fmeta">'+fmtSize(f.size)+'</span></div>'
                  + '<div class="bar"><i id="bar'+i+'"></i></div>'
                  + '<div class="fstatus" id="st'+i+'">待上传</div>';
                queue.appendChild(row);
              });
              const has = files.length > 0;
              uploadBtn.disabled = !has;
              qtitle.style.display = has ? 'block' : 'none';
              summary.style.display = has ? 'block' : 'none';
              qtitle.textContent = has ? ('待上传列表 · ' + files.length + ' 个文件') : '';
              updateSummary();
            }

            function updateRow(i){
              const st = statuses[i];
              document.getElementById('bar'+i).style.width = st.pct + '%';
              const el = document.getElementById('st'+i);
              el.textContent = st.state === '上传中' ? ('上传中 ' + st.pct + '%') : st.state;
              el.className = 'fstatus' + (st.state === '已完成' ? ' ok' : st.state.indexOf('失败') >= 0 ? ' err' : '');
            }

            function updateSummary(){
              const total = files.reduce((a,f) => a + f.size, 0);
              const loaded = files.reduce((a,f,i) => a + f.size * statuses[i].pct / 100, 0);
              const pct = total ? Math.round(loaded / total * 100) : 0;
              totalBar.style.width = pct + '%';
              totalPct.textContent = pct + '%';
            }

            function uploadOne(i){
              return new Promise(resolve => {
                const f = files[i];
                const fd = new FormData();
                fd.append('file', f, f.name);
                const xhr = new XMLHttpRequest();
                xhr.open('POST', '/upload', true);
                statuses[i].pct = 0; statuses[i].state = '上传中';
                updateRow(i); updateSummary();
                xhr.upload.onprogress = e => {
                  if (e.lengthComputable){
                    statuses[i].pct = Math.min(99, Math.round(e.loaded / e.total * 100));
                    updateRow(i); updateSummary();
                  }
                };
                xhr.onload = () => {
                  let ok = false;
                  try { ok = JSON.parse(xhr.responseText).ok === true; }
                  catch(err) { ok = xhr.status >= 200 && xhr.status < 300; }
                  statuses[i].pct = ok ? 100 : 0;
                  statuses[i].state = ok ? '已完成' : '上传失败';
                  updateRow(i); updateSummary();
                  resolve(ok);
                };
                xhr.onerror = () => {
                  statuses[i].pct = 0; statuses[i].state = '上传失败（网络错误）';
                  updateRow(i); updateSummary();
                  resolve(false);
                };
                xhr.send(fd);
              });
            }

            fileInput.addEventListener('change', e => setFiles(e.target.files));
            dropZone.addEventListener('dragover', e => { e.preventDefault(); dropZone.classList.add('hover'); });
            dropZone.addEventListener('dragleave', () => dropZone.classList.remove('hover'));
            dropZone.addEventListener('drop', e => {
              e.preventDefault(); dropZone.classList.remove('hover');
              setFiles(e.dataTransfer.files);
            });
            uploadBtn.addEventListener('click', async () => {
              uploadBtn.disabled = true;
              for (let i = 0; i < files.length; i++) { await uploadOne(i); }
              uploadBtn.disabled = false;
            });
          </script>
        </body>
        </html>
        """
    }
}
