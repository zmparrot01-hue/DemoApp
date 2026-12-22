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
    var absoluteURL: String = ""  // 解析后的完整绝对 URL：进入目录/下载/播放统一使用，杜绝二次拼接导致路径错乱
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

    private static func shortSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }

    /// 容错构造 URL：支持主机栏里填协议/端口/完整地址，路径自动编码中文与空格
    static func makeURL(_ config: WebDAVConfig) -> URL? {
        var host = config.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return nil }
        var scheme = config.useHTTPS ? "https" : "http"
        var explicitPort: Int? = nil

        // 用户可能直接粘贴了 http://host:port/path
        if host.contains("://") {
            if let comps = URLComponents(string: host), let h = comps.host {
                host = h
                explicitPort = comps.port
                if let s = comps.scheme { scheme = s }
            } else {
                host = host.components(separatedBy: "://").last ?? host
            }
        }
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        // 主机里若已带端口，优先使用，避免拼出 host:8080:8080
        if let colon = host.lastIndex(of: ":"),
           let p = Int(host[host.index(after: colon)...]) {
            explicitPort = p
            host = String(host[..<colon])
        }
        guard !host.isEmpty else { return nil }

        var p = config.path.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.isEmpty { p = "/" }
        if !p.hasPrefix("/") { p = "/" + p }

        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = host
        comps.port = explicitPort ?? config.port
        comps.path = p
        return comps.url
    }

    private static func request(for url: URL, method: String, config: WebDAVConfig) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 8
        if let auth = authHeader(config) {
            req.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        req.setValue("MusicPlayer/1.0", forHTTPHeaderField: "User-Agent")
        return req
    }

    private static func davError(_ code: Int, _ message: String) -> Error {
        NSError(domain: "WebDAV", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // MARK: - 测试连接（PROPFIND Depth:0，失败时回退 GET 探测）
    static func testConnection(config: WebDAVConfig, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let url = makeURL(config) else {
            completion(.failure(davError(-1, "地址无效，请填写主机地址")))
            return
        }
        let session = shortSession()
        let finished = NSLock()
        var completed = false
        let finish: (Result<Void, Error>) -> Void = { result in
            finished.lock()
            if completed { finished.unlock(); return }
            completed = true
            finished.unlock()
            completion(result)
        }

        var req = request(for: url, method: "PROPFIND", config: config)
        req.setValue("0", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = propfindBody()

        session.dataTask(with: req) { _, response, error in
            if let http = response as? HTTPURLResponse {
                if (200...299).contains(http.statusCode) {
                    finish(.success(()))
                    return
                }
                if http.statusCode == 401 || http.statusCode == 403 {
                    finish(.failure(davError(http.statusCode, "账号或密码错误（HTTP \(http.statusCode)）")))
                    return
                }
                // PROPFIND 被拒绝时，尝试 GET 探测服务器是否可达
            }
            let getReq = request(for: url, method: "GET", config: config)
            session.dataTask(with: getReq) { _, resp, getError in
                if let http = resp as? HTTPURLResponse {
                    if http.statusCode == 401 || http.statusCode == 403 {
                        finish(.failure(davError(http.statusCode, "账号或密码错误（HTTP \(http.statusCode)）")))
                        return
                    }
                    if (200...299).contains(http.statusCode) {
                        finish(.success(()))
                        return
                    }
                    finish(.failure(davError(http.statusCode, "连接失败（HTTP \(http.statusCode)），请检查地址与端口")))
                    return
                }
                finish(.failure(getError ?? davError(-2, "无法连接服务器，请检查主机、端口与同一网络")))
            }.resume()
        }.resume()
    }

    // MARK: - 列出目录全部条目（音频 + 文件夹，PROPFIND Depth:1）
    static func listItems(config: WebDAVConfig, completion: @escaping (Result<[WebDAVItem], Error>) -> Void) {
        guard let url = makeURL(config) else {
            completion(.failure(davError(-1, "地址无效")))
            return
        }
        listItems(at: url, config: config, completion: completion)
    }

    /// 直接在指定目录 URL 上执行 PROPFIND。
    /// 子目录浏览必须用服务器返回的 href 解析出的 URL，绝不能再用字符串重建 path，
    /// 否则不同服务器 href 形态（绝对/相对/完整 URL）会导致拼接错误从而 404。
    static func listItems(at url: URL, config: WebDAVConfig,
                          completion: @escaping (Result<[WebDAVItem], Error>) -> Void) {
        // WebDAV 目录 URL 必须以 / 结尾：不少服务器（IIS / 群晖 / nginx-dav）对不带斜杠的
        // 目录 PROPFIND 会返回 404 或 301，且跟随重定向后 PROPFIND 方法丢失 —— 这是"时好时坏"的主因
        var dirURL = url
        if !dirURL.path.hasSuffix("/"), var comps = URLComponents(url: dirURL, resolvingAgainstBaseURL: false) {
            comps.path += "/"
            dirURL = comps.url ?? dirURL
        }
        var req = request(for: dirURL, method: "PROPFIND", config: config)
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = propfindBody()

        shortSession().dataTask(with: req) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(davError(-2, "无响应")))
                return
            }
            guard (200...299).contains(http.statusCode) else {
                let msg = http.statusCode == 401 || http.statusCode == 403
                    ? "账号或密码错误（HTTP \(http.statusCode)）"
                    : "加载失败（HTTP \(http.statusCode)）"
                completion(.failure(davError(http.statusCode, msg)))
                return
            }
            // 用「本次请求目录的真实 URL」作为 base 解析每一项 href 的完整绝对 URL，
            // 之后进入目录/下载/播放都直接用这个绝对 URL，全程不再二次拼接路径
            let items = parseMultistatus(data: data, baseURL: dirURL)
            // 服务器返回了 multistatus 却解析不到任何条目，说明目录解析失败，
            // 明确提示用户，避免误以为「连接成功但目录为空」
            let xml = String(data: data, encoding: .utf8) ?? ""
            if items.isEmpty && xml.localizedCaseInsensitiveContains("multistatus") {
                completion(.failure(davError(-3, "已连接，但服务器返回的目录格式无法解析，请检查 WebDAV 服务类型")))
                return
            }
            completion(.success(items))
        }.resume()
    }

    /// 仅列出音频文件（供不需要目录浏览的调用方使用）
    static func listAudioFiles(config: WebDAVConfig, completion: @escaping (Result<[WebDAVItem], Error>) -> Void) {
        listItems(config: config) { result in
            switch result {
            case .failure(let err): completion(.failure(err))
            case .success(let items):
                completion(.success(items.filter { !$0.isDirectory && isAudioFile($0.name) }))
            }
        }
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

    /// 把服务器返回的 href 解析成绝对 URL。
    /// WebDAV 服务器的 href 有三种形态：完整 URL / 从服务器根开始的绝对路径 / 相对当前目录的路径，
    /// 必须分别处理，不能简单地取文件名再拼回 base.path（那正是子目录 404 的根源）。
    static func absoluteURL(from href: String, base: URL) -> URL? {
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // 1) 完整 URL（不少 NAS 直接返回带 http(s) 的 href）
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        // 2) href 常已是百分号编码；先解码再按路径字符编码，避免 % 被二次编码成 %25
        let decoded = trimmed.removingPercentEncoding ?? trimmed
        let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? decoded
        if encoded.hasPrefix("/") {
            // 绝对路径：以 base 的 scheme/host/port 为根重建，忽略 base 的路径部分
            var comps = URLComponents()
            comps.scheme = base.scheme
            comps.user = base.user
            comps.password = base.password
            comps.host = base.host
            comps.port = base.port
            comps.path = encoded
            return comps.url
        }
        // 3) 相对当前目录：base 必须是以 / 结尾的目录 URL。
        //    若 base 是 http://host/dav/一级目录（无斜杠），URL(string:relativeTo:)
        //    会把「一级目录」当成文件名替换掉，导致多级目录路径错乱 —— 这是本 bug 的根因。
        var dirBase = base
        if !dirBase.path.hasSuffix("/"), var comps = URLComponents(url: dirBase, resolvingAgainstBaseURL: false) {
            comps.path += "/"
            dirBase = comps.url ?? dirBase
        }
        return URL(string: encoded, relativeTo: dirBase)?.absoluteURL
    }

    // 解析出可播放的完整 URL（供 Song.remoteURL 使用）
    static func resolveURL(for item: WebDAVItem, config: WebDAVConfig) -> URL? {
        // 优先用解析阶段固化的绝对 URL（与目录导航完全一致，杜绝路径错乱）
        if !item.absoluteURL.isEmpty, let abs = URL(string: item.absoluteURL) { return abs }
        guard let base = makeURL(config) else { return nil }
        return absoluteURL(from: item.href, base: base)
    }

    static func remoteURLString(for item: WebDAVItem, config: WebDAVConfig) -> String {
        resolveURL(for: item, config: config)?.absoluteString ?? item.href
    }

    /// Basic 认证头（供 FSPlayer 通过 FSOptions 的 headers 选项下发）。
    /// 很多 WebDAV 服务器（群晖/IIS/nginx-dav）只认 Authorization 头，不认 URL 里的 user:pass@host，
    /// 只塞 URL 会导致鉴权失败、FSPlayer 反复重试表现为「一直加载中」。
    static func authorizationHeader(_ config: WebDAVConfig) -> String? {
        guard !config.username.isEmpty else { return nil }
        let cred = "\(config.username):\(config.password)"
        guard let data = cred.data(using: .utf8) else { return nil }
        return "Basic \(data.base64EncodedString())"
    }

    /// 兼容旧调用：返回带 userinfo 的 URL（作为无 headers 能力时的兜底）
    static func streamingURLString(remote: String, config: WebDAVConfig) -> String {
        guard let url = URL(string: remote),
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return remote }
        if !config.username.isEmpty {
            comps.user = config.username
            comps.password = config.password
        }
        return comps.url?.absoluteString ?? remote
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
    private static func parseMultistatus(data: Data, baseURL: URL) -> [WebDAVItem] {
        let parser = MultistatusParser()
        parser.baseURL = baseURL
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()
        return parser.items
    }
}

// MARK: - XMLParserDelegate
private class MultistatusParser: NSObject, XMLParserDelegate {
    var items: [WebDAVItem] = []
    /// 本次 PROPFIND 请求的目录 URL，作为相对 href 的解析基准
    var baseURL: URL?

    private var currentHref: String = ""
    private var currentSize: String = ""
    private var isCollection = false
    private var inHref = false
    private var inSize = false
    private var currentElement = ""

    /// XMLParser 对带命名空间的标签会返回 "d:response" 这样的名字，
    /// 统一取冒号后的本地名才能正确匹配（这是之前一直列不出文件的根因）
    private static func localName(_ name: String) -> String {
        guard let i = name.lastIndex(of: ":") else { return name }
        return String(name[name.index(after: i)...])
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String : String] = [:]) {
        currentElement = Self.localName(elementName)
        switch currentElement {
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
        switch Self.localName(elementName) {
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
                // 在解析阶段就把 href 固化成完整绝对 URL，之后导航/播放全程复用，不再二次拼路径
                let abs = baseURL.flatMap { WebDAVService.absoluteURL(from: href, base: $0) }?.absoluteString ?? href
                items.append(WebDAVItem(name: name, href: href, absoluteURL: abs, size: size, isDirectory: isCollection))
            }
        default:
            break
        }
        currentElement = ""
    }
}
