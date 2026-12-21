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
    @Published var localIP: String = ""
    @Published var port: UInt16 = 8080
    @Published var uploadProgress: Double = 0      // 0...1
    @Published var uploadingName: String = ""
    @Published var lastMessage: String = ""

    var onFileUploaded: ((URL) -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.muyin.lanserver", qos: .utility)

    var serverURL: String {
        "http://\(localIP.isEmpty ? "192.168.1.1" : localIP):\(port)"
    }

    // MARK: - 获取 Wi-Fi 局域网 IP
    static func wifiIPAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var result: String?
        var ptr = firstAddr
        while true {
            let ifa = ptr.pointee
            let family = ifa.ifa_addr.pointee.sa_family
            if family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                // en0 = Wi-Fi（iPhone），en1 也尝试
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let res = getnameinfo(
                        ifa.ifa_addr,
                        socklen_t(ifa.ifa_addr.pointee.sa_len),
                        &hostname, socklen_t(hostname.count),
                        nil, 0, NI_NUMERICHOST
                    )
                    if res == 0 {
                        let ip = String(cString: hostname)
                        if !ip.hasPrefix("127.") { result = ip; break }
                    }
                }
            }
            if let next = ifa.ifa_next { ptr = next } else { break }
        }
        return result
    }

    // MARK: - 启动 / 停止
    func start() {
        localIP = LANServer.wifiIPAddress() ?? "192.168.1.1"
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            lastMessage = "端口无效"
            return
        }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        do {
            listener = try NWListener(using: params, on: nwPort)
        } catch {
            lastMessage = "启动失败：\(error.localizedDescription)"
            return
        }
        listener?.newConnectionHandler = { [weak self] connection in
            guard let self = self else { return }
            self.handle(connection: connection)
        }
        listener?.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                switch state {
                case .ready:
                    self?.isRunning = true
                    self?.lastMessage = "服务已开启"
                case .failed(let err):
                    self?.isRunning = false
                    self?.lastMessage = "服务出错：\(err.localizedDescription)"
                case .cancelled:
                    self?.isRunning = false
                default:
                    break
                }
            }
        }
        listener?.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        uploadProgress = 0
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
        if header.hasPrefix("POST"), let data = buffer, let headerEnd = Self.findHeaderEnd(in: data) {
            let body = data.subdata(in: (headerEnd + 4)..<data.count)
            self.processUpload(body: body, header: header)
        }

        let isUpload = header.hasPrefix("POST")
        let bodyString = isUpload
            ? "{\"ok\":true,\"message\":\"上传成功\"}"
            : Self.uploadPageHTML()
        let contentType = isUpload ? "application/json; charset=utf-8" : "text/html; charset=utf-8"
        let response = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(bodyString.utf8.count)\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n\(bodyString)"
        let respData = Data(response.utf8)
        connection.send(content: respData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - 解析 multipart 并保存文件
    private func processUpload(body: Data, header: String) {
        guard let boundary = Self.boundary(from: header) else { return }
        let marker = Data("--\(boundary)".utf8)
        var parts = Self.split(data: body, separator: marker)
        // 去掉开头空段和结尾 "--"
        parts = parts.filter { $0.count > 0 && !$0.starts(with: Data("--".utf8)) }

        for part in parts {
            if let (filename, fileData) = Self.parsePart(part), !fileData.isEmpty {
                let safeName = filename.isEmpty ? "\(UUID().uuidString).mp3" : filename
                let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let saveURL = docDir.appendingPathComponent(safeName)
                do {
                    try fileData.write(to: saveURL)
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
        DispatchQueue.main.async { self.uploadProgress = 1.0 }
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

    // MARK: - 上传网页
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
                 display:flex; align-items:center; justify-content:center; padding:24px; }
          .card { width:100%; max-width:520px; background:#161A26; border:1px solid #2A3042;
                  border-radius:20px; padding:32px; box-shadow:0 20px 60px rgba(0,0,0,.4); }
          .logo { width:52px; height:52px; border-radius:14px;
                  background:linear-gradient(135deg,#7C8CFF,#B06CFF); display:flex;
                  align-items:center; justify-content:center; font-size:26px; margin-bottom:16px; }
          h1 { margin:0 0 6px; font-size:24px; }
          p  { margin:0 0 24px; color:#8A90A6; font-size:14px; }
          label { display:block; border:2px dashed #3A4260; border-radius:14px; padding:36px 20px;
                  text-align:center; cursor:pointer; transition:.2s; background:#1D2231; }
          label:hover { border-color:#7C8CFF; background:#232940; }
          input[type=file] { display:none; }
          .btn { display:block; width:100%; margin-top:18px; padding:14px; border:none; border-radius:12px;
                 background:linear-gradient(135deg,#7C8CFF,#B06CFF); color:#fff; font-size:16px;
                 font-weight:600; cursor:pointer; }
          .btn:disabled { opacity:.45; cursor:not-allowed; }
          .progress-wrap { margin-top:20px; display:none; }
          .bar { height:10px; background:#0B0D14; border-radius:6px; overflow:hidden; }
          .bar > i { display:block; height:100%; width:0; background:linear-gradient(90deg,#7C8CFF,#4AD9A4); transition:width .2s; }
          .pct { text-align:right; font-size:13px; color:#8A90A6; margin-top:8px; }
          .list { margin-top:18px; font-size:13px; color:#4AD9A4; max-height:160px; overflow:auto; }
          .item { padding:6px 0; border-bottom:1px solid #2A3042; }
        </style>
        </head>
        <body>
          <div class="card">
            <div class="logo">&#9835;</div>
            <h1>慕音 · 音乐导入</h1>
            <p>选择音乐文件，上传到手机的当前分类</p>
            <label>
              <div style="font-size:40px;margin-bottom:8px">&#9099;</div>
              <div style="font-size:16px">点击选择音乐文件</div>
              <div style="font-size:13px;color:#8A90A6;margin-top:6px">支持 MP3 / M4A / WAV / FLAC，可多选</div>
              <input type="file" id="file" multiple accept="audio/*,.mp3,.m4a,.wav,.flac">
            </label>
            <button class="btn" id="upload" disabled>开始上传</button>
            <div class="progress-wrap" id="pw">
              <div class="bar"><i id="bar"></i></div>
              <div class="pct" id="pct">0%</div>
            </div>
            <div class="list" id="list"></div>
          </div>
          <script>
            const fileInput = document.getElementById('file');
            const uploadBtn = document.getElementById('upload');
            const pw = document.getElementById('pw');
            const bar = document.getElementById('bar');
            const pct = document.getElementById('pct');
            const list = document.getElementById('list');
            fileInput.addEventListener('change', () => {
              uploadBtn.disabled = fileInput.files.length === 0;
            });
            uploadBtn.addEventListener('click', () => {
              const files = fileInput.files;
              if (!files.length) return;
              pw.style.display = 'block';
              let done = 0;
              for (const f of files) {
                const fd = new FormData();
                fd.append('file', f, f.name);
                const xhr = new XMLHttpRequest();
                xhr.open('POST', '/upload', true);
                xhr.upload.onprogress = (e) => {
                  if (e.lengthComputable) {
                    const per = (done + e.loaded / e.total) / files.length;
                    const val = Math.round(per * 100);
                    bar.style.width = val + '%';
                    pct.textContent = val + '%';
                  }
                };
                xhr.onload = () => {
                  done++;
                  const item = document.createElement('div');
                  item.className = 'item';
                  item.textContent = '✓ ' + f.name;
                  list.appendChild(item);
                  if (done === files.length) {
                    bar.style.width = '100%'; pct.textContent = '100% 上传完成';
                  }
                };
                xhr.send(fd);
              }
            });
          </script>
        </body>
        </html>
        """
    }
}
