//
//  WebDAVService.swift
//  MusicPlayer
//
//  WebDAV 分类库：PROPFIND 列目录、Basic 认证、音频下载
//

import Foundation

struct WebDAVItem: Identifiable, Hashable {
    let id = UUID()
    let name: String          // 文件名（URL 解码后）
    let href: String          // 原始 href（相对或绝对）
    let size: Int64
    let isDirectory: Bool
}

class WebDAVService {

    // MARK: - 认证头
    private static func authHeader(_ config: WebDAVConfig) -> String? {
        guard !config.username.isEmpty else { return nil }
        let cred = "\(config.username):\(config.password)"
        guard let data = cred.data(using: .utf8) else { return nil }
        return "Basic \(data.base64EncodedString())"
    }

    private static func request(for url: URL, method: String, config: WebDAVConfig) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 20
        if let auth = authHeader(config) {
            req.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        req.setValue("MusicPlayer/1.0", forHTTPHeaderField: "User-Agent")
        return req
    }

    // MARK: - 测试连接（PROPFIND Depth:0）
    static func testConnection(config: WebDAVConfig, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let url = URL(string: config.baseURL) else {
            completion(.failure(NSError(domain: "WebDAV", code: -1, userInfo: [NSLocalizedDescriptionKey: "地址无效"])))
            return
        }
        var req = request(for: url, method: "PROPFIND", config: config)
        req.setValue("0", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = propfindBody()

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(NSError(domain: "WebDAV", code: -2, userInfo: [NSLocalizedDescriptionKey: "无响应"])))
                return
            }
            if (200...299).contains(http.statusCode) {
                completion(.success(()))
            } else {
                let msg = "连接失败（HTTP \(http.statusCode)）\n请检查地址、端口、账号密码"
                completion(.failure(NSError(domain: "WebDAV", code: http.statusCode,
                                            userInfo: [NSLocalizedDescriptionKey: msg])))
            }
        }.resume()
    }

    // MARK: - 列出目录音频（PROPFIND Depth:1）
    static func listAudioFiles(config: WebDAVConfig, completion: @escaping (Result<[WebDAVItem], Error>) -> Void) {
        guard let url = URL(string: config.baseURL) else {
            completion(.failure(NSError(domain: "WebDAV", code: -1, userInfo: [NSLocalizedDescriptionKey: "地址无效"])))
            return
        }
        var req = request(for: url, method: "PROPFIND", config: config)
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = propfindBody()

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(NSError(domain: "WebDAV", code: -2, userInfo: [NSLocalizedDescriptionKey: "无响应"])))
                return
            }
            guard (200...299).contains(http.statusCode) else {
                let msg = "加载失败（HTTP \(http.statusCode)）"
                completion(.failure(NSError(domain: "WebDAV", code: http.statusCode,
                                            userInfo: [NSLocalizedDescriptionKey: msg])))
                return
            }
            let items = parseMultistatus(data: data)
            let audio = items.filter { !$0.isDirectory && isAudioFile($0.name) }
            completion(.success(audio))
        }.resume()
    }

    // MARK: - 下载音频到本地
    static func download(item: WebDAVItem, config: WebDAVConfig,
                         progress: @escaping (Double) -> Void,
                         completion: @escaping (Result<URL, Error>) -> Void) {
        guard let fileURL = resolveURL(for: item, config: config) else {
            completion(.failure(NSError(domain: "WebDAV", code: -1, userInfo: [NSLocalizedDescriptionKey: "文件地址无效"])))
            return
        }
        let req = request(for: fileURL, method: "GET", config: config)
        let task = URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(NSError(domain: "WebDAV", code: -2, userInfo: [NSLocalizedDescriptionKey: "无响应"])))
                return
            }
            guard (200...299).contains(http.statusCode) else {
                completion(.failure(NSError(domain: "WebDAV", code: http.statusCode,
                                            userInfo: [NSLocalizedDescriptionKey: "下载失败（HTTP \(http.statusCode)）"])))
                return
            }
            let ext = (item.name as NSString).pathExtension.lowercased()
            let fileName = "\(UUID().uuidString).\(ext.isEmpty ? "mp3" : ext)"
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("webdavcache", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent(fileName)
            do {
                try data.write(to: dest)
                progress(1.0)
                completion(.success(dest))
            } catch {
                completion(.failure(error))
            }
        }
        // 进度通过 downloadProgress 观察（简化：分块统计）
        progress(0.0)
        task.resume()
    }

    // 解析出可播放的完整 URL（供 Song.remoteURL 使用）
    static func resolveURL(for item: WebDAVItem, config: WebDAVConfig) -> URL? {
        guard let base = URL(string: config.baseURL) else { return nil }
        if item.href.hasPrefix("http://") || item.href.hasPrefix("https://") {
            return URL(string: item.href)
        }
        var encoded = item.href
        encoded = encoded.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? encoded
        return URL(string: encoded, relativeTo: base)?.absoluteURL
    }

    static func remoteURLString(for item: WebDAVItem, config: WebDAVConfig) -> String {
        resolveURL(for: item, config: config)?.absoluteString ?? item.href
    }

    // MARK: - 工具
    private static func propfindBody() -> Data {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:">
          <d:prop>
            <d:resourcetype/>
            <d:getcontentlength/>
            <d:displayname/>
          </d:prop>
        </d:propfind>
        """.data(using: .utf8) ?? Data()
    }

    private static func isAudioFile(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return ["mp3", "m4a", "aac", "wav", "flac", "mp4", "ogg", "aiff", "aif"].contains(ext)
    }

    // MARK: - XML 解析（DAV:multistatus）
    private static func parseMultistatus(data: Data) -> [WebDAVItem] {
        let parser = MultistatusParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()
        return parser.items
    }
}

// MARK: - XMLParserDelegate
private class MultistatusParser: NSObject, XMLParserDelegate {
    var items: [WebDAVItem] = []

    private var currentHref: String = ""
    private var currentSize: String = ""
    private var isCollection = false
    private var inHref = false
    private var inSize = false
    private var currentElement = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String : String] = [:]) {
        currentElement = elementName
        switch elementName {
        case "response":
            currentHref = ""
            currentSize = ""
            isCollection = false
        case "href":
            inHref = true
            currentHref = ""
        case "getcontentlength":
            inSize = true
            currentSize = ""
        case "collection":
            isCollection = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inHref { currentHref += string }
        if inSize { currentSize += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "href":
            inHref = false
        case "getcontentlength":
            inSize = false
        case "response":
            let href = currentHref.trimmingCharacters(in: .whitespacesAndNewlines)
            if !href.isEmpty {
                var decoded = href.removingPercentEncoding ?? href
                if decoded.hasSuffix("/") { decoded = String(decoded.dropLast()) }
                let name = (decoded as NSString).lastPathComponent
                let size = Int64(currentSize.trimmingCharacters(in: .whitespaces)) ?? 0
                items.append(WebDAVItem(name: name, href: href, size: size, isDirectory: isCollection))
            }
        default:
            break
        }
        currentElement = ""
    }
}
