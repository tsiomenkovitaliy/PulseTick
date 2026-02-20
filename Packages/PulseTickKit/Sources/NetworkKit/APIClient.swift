//
//  APIClient.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/6/26.
//

import Alamofire
import AuthKit
import Foundation

public final class APIClient {
    private let baseURL: URL
    private let auth: AuthCoordinator
    private let session: Session

    public init(baseURL: URL, auth: AuthCoordinator) {
        self.baseURL = baseURL
        self.auth = auth
        self.session = Session()
    }

    public func request<T: Decodable & Sendable>(
        _ path: String,
        method: HTTPMethod = .get,
        parameters: Parameters? = nil, // Alamofire.Parameters == [String: Any]
        encoding: ParameterEncoding? = nil,
        requiresAuth: Bool = true
    ) async throws -> T {
        let url = baseURL.appendingPathComponent(path)
        var headers: HTTPHeaders = [:]
        if requiresAuth {
            let token = try await auth.validAccessToken()
            headers.add(.authorization(bearerToken: token))
        }
        // По умолчанию: GET -> URLEncoding, остальные -> JSONEncoding
        let resolvedEncoding: ParameterEncoding = encoding ?? (method == .get ? URLEncoding.default : JSONEncoding.default)

        do {
            let dataTask = session.request(
                url,
                method: method,
                parameters: parameters,
                encoding: resolvedEncoding,
                headers: headers
            )
            .responseString(completionHandler: { string in
                print(String(data: string.data ?? Data(), encoding: .utf8))
            })
            .validate(statusCode: 200..<300)
            .serializingData()

            let data = try await dataTask.value

            // Log response
            let body = String(data: data, encoding: .utf8) ?? "<non-utf8 data>"
            print("✅ API Response: \(method.rawValue) \(url.absoluteString)\nBody:\n\(body)")

            // Decode
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            // Log error response if possible
            if let afErr = error.asAFError {
                print("❌ API Error: \(method.rawValue) \(url.absoluteString)\nAFError: \(afErr)")
            } else {
                print("❌ API Error: \(method.rawValue) \(url.absoluteString)\nError: \(error)")
            }

            // если 401 — пробуем refresh
            if let afErr = error.asAFError, afErr.responseCode == 401, requiresAuth {
                let newToken = try await auth.validAccessToken()
                headers.update(.authorization(bearerToken: newToken))

                print("🔁 Retrying with refreshed token: \(method.rawValue) \(url.absoluteString)")

                let retryTask = session.request(
                    url,
                    method: method,
                    parameters: parameters,
                    encoding: resolvedEncoding,
                    headers: headers
                )
                .validate(statusCode: 200..<300)
                .serializingData()

                let retryData = try await retryTask.value
                let retryBody = String(data: retryData, encoding: .utf8) ?? "<non-utf8 data>"
                print("✅ API Response (retry): \(method.rawValue) \(url.absoluteString)\nBody:\n\(retryBody)")

                return try JSONDecoder().decode(T.self, from: retryData)
            }
            throw error
        }
    }
}

