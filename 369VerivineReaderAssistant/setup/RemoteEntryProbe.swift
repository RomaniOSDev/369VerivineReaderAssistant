//
//  RemoteEntryProbe.swift
//

import Foundation

/// GET preflight with redirect follow-up. Success is HTTP 200 only.
final class RemoteEntryProbe {

    private let session: URLSession
    private var task: URLSessionDataTask?
    private let timeout: TimeInterval
    private let maxAttempts: Int

    private static let customHeaders: [String: String] = [
        "Accept": "text/html,application/xhtml+xml,*/*;q=0.8",
        "Accept-Language": Locale.preferredLanguages.first ?? "en",
        "X-Entry-Channel": "launch-flow",
        "Cache-Control": "no-cache",
    ]

    init(
        timeout: TimeInterval = 12,
        maxAttempts: Int = 2,
        session: URLSession? = nil
    ) {
        self.timeout = timeout
        self.maxAttempts = max(1, maxAttempts)
        self.session = session ?? RemoteEntryProbe.makeSession(timeout: timeout)
    }

    private static func makeSession(timeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = customHeaders
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    func probe(
        entryURL: URL,
        onProgress: ((Double) -> Void)? = nil,
        completion: @escaping (_ success: Bool, _ finalURL: URL?, _ statusCode: Int?) -> Void
    ) {
        cancel()
        onProgress?(0.2)
        attempt(entryURL: entryURL, remainingAttempts: maxAttempts, onProgress: onProgress, completion: completion)
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    private func attempt(
        entryURL: URL,
        remainingAttempts: Int,
        onProgress: ((Double) -> Void)?,
        completion: @escaping (_ success: Bool, _ finalURL: URL?, _ statusCode: Int?) -> Void
    ) {
        var request = URLRequest(url: entryURL)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        for (field, value) in RemoteEntryProbe.customHeaders {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

        task = session.dataTask(with: request) { [weak self] _, response, error in
            guard let self else { return }
            self.task = nil

            if let error = error as NSError?, error.code == NSURLErrorCancelled {
                return
            }

            if let error {
                if remainingAttempts > 1 {
                    self.attempt(
                        entryURL: entryURL,
                        remainingAttempts: remainingAttempts - 1,
                        onProgress: onProgress,
                        completion: completion
                    )
                } else {
                    onProgress?(1.0)
                    completion(false, nil, nil)
                }
                return
            }

            guard let http = response as? HTTPURLResponse else {
                completion(false, nil, nil)
                return
            }

            onProgress?(0.85)

            if http.statusCode == 200 {
                let finalURL = http.url ?? entryURL
                onProgress?(1.0)
                completion(true, finalURL, http.statusCode)
            } else if remainingAttempts > 1 {
                self.attempt(
                    entryURL: entryURL,
                    remainingAttempts: remainingAttempts - 1,
                    onProgress: onProgress,
                    completion: completion
                )
            } else {
                onProgress?(1.0)
                completion(false, nil, http.statusCode)
            }
        }
        task?.resume()
    }
}
