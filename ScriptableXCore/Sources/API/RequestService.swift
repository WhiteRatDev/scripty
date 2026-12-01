import Foundation

/// HTTP client exposed as `Request` in JavaScript.
final class RequestService: AsyncBridgeService {
    private let environment: RuntimeEnvironment
    private let session: URLSession

    init(environment: RuntimeEnvironment) {
        self.environment = environment
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = environment.settings.requestTimeout
        session = URLSession(configuration: configuration)
    }

    func handle(
        _ op: String,
        _ payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        guard op == "load" || op == "download" else {
            completion(.failure(
                ScriptError(name: "BridgeError", message: "Unknown Request operation “\(op)”.")
            ))
            return
        }
        guard environment.settings.allowNetwork else {
            completion(.failure(
                ScriptError(
                    name: "NetworkDisabledError",
                    message: "Network access is disabled in Settings."
                )
            ))
            return
        }
        guard var components = URLComponents(string: payload.string("url") ?? ""),
              components.scheme == "http" || components.scheme == "https" else {
            completion(.failure(
                ScriptError(name: "RequestError", message: "The request URL is invalid.")
            ))
            return
        }
        if let params = payload.dictionary("params"), !params.isEmpty {
            var items = components.queryItems ?? []
            for (key, value) in params.sorted(by: { $0.key < $1.key }) {
                items.append(URLQueryItem(name: key, value: "\(value)"))
            }
            components.queryItems = items
        }
        guard let url = components.url else {
            completion(.failure(
                ScriptError(name: "RequestError", message: "The request URL is invalid.")
            ))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = (payload.string("method") ?? "GET").uppercased()
        let timeout = payload.double("timeout") ?? environment.settings.requestTimeout
        request.timeoutInterval = max(1, timeout)
        if let headers = payload.dictionary("headers") {
            for (key, value) in headers {
                request.setValue("\(value)", forHTTPHeaderField: key)
            }
        }
        if let body = payload.string("body") {
            request.httpBody = body.data(using: .utf8)
        } else if let base64 = payload.string("bodyBase64") {
            do {
                request.httpBody = try ServiceSupport.data(fromBase64: base64)
            } catch {
                completion(.failure(error))
                return
            }
        }
        if request.httpBody != nil,
           request.value(forHTTPHeaderField: "Content-Type") == nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let wantsBinary = payload.bool("binary") ?? false
        let task = session.dataTask(with: request) { data, response, error in
            if let error {
                completion(.failure(
                    ScriptError(name: "RequestError", message: error.localizedDescription)
                ))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(
                    ScriptError(name: "RequestError", message: "The server returned an invalid response.")
                ))
                return
            }
            let data = data ?? Data()
            var headers: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                headers["\(key)"] = "\(value)"
            }
            var result: [String: Any] = [
                "statusCode": http.statusCode,
                "headers": headers,
                "url": http.url?.absoluteString ?? url.absoluteString,
                "mimeType": http.mimeType ?? "",
                "byteCount": data.count,
            ]
            let text = String(data: data, encoding: .utf8)
            if wantsBinary || text == nil {
                result["base64"] = ServiceSupport.base64(data)
            }
            if let text {
                result["text"] = text
            }
            if op == "download" {
                do {
                    let destination = try PathGuard.resolve(
                        try BridgePayload.string(payload, "path"),
                        within: AppGroup.documentsURL
                    )
                    try FileStore.ensureDirectory(destination.deletingLastPathComponent())
                    try data.write(to: destination, options: .atomic)
                    result["path"] = destination.lastPathComponent
                } catch {
                    completion(.failure(error))
                    return
                }
            }
            completion(.success(result))
        }
        task.resume()
    }
}
