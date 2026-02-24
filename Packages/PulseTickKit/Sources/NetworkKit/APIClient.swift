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
    /// Единый декодер для всего API.
    /// Сервер отдаёт даты как ISO8601 строки (часто с миллисекундами: ...".000Z").
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        decoder.dateDecodingStrategy = .custom { d in
            let c = try d.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = iso.date(from: s) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid ISO8601 date: \(s)")
        }

        return decoder
    }()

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
            let data = try await performRequest(
                url: url,
                method: method,
                parameters: parameters,
                encoding: resolvedEncoding,
                headers: headers,
                logPrefix: "API"
            )
            return try decoder.decode(T.self, from: data)
        } catch {
            // Log error response if possible
            if let afErr = error.asAFError {
                print("❌ API Error: \(method.rawValue) \(url.absoluteString)\nAFError: \(afErr)")
            } else {
                print("❌ API Error: \(method.rawValue) \(url.absoluteString)\nError: \(error)")
            }

            // если 401 — пробуем refresh через AuthCoordinator (единая точка правды по токенам)
            if let afErr = error.asAFError, afErr.responseCode == 401, requiresAuth {
                let newToken = try await auth.refreshAccessTokenAfterUnauthorized()
                headers.update(.authorization(bearerToken: newToken))

                print("🔁 Retrying with refreshed token: \(method.rawValue) \(url.absoluteString)")

                let retryData = try await performRequest(
                    url: url,
                    method: method,
                    parameters: parameters,
                    encoding: resolvedEncoding,
                    headers: headers,
                    logPrefix: "API (retry)"
                )
                return try decoder.decode(T.self, from: retryData)
            }
            throw error
        }
    }

    // MARK: - Internal helpers

    private func performRequest(
        url: URL,
        method: HTTPMethod,
        parameters: Parameters?,
        encoding: ParameterEncoding,
        headers: HTTPHeaders,
        logPrefix: String
    ) async throws -> Data {
        let task = session.request(
            url,
            method: method,
            parameters: parameters,
            encoding: encoding,
            headers: headers
        )
        .validate(statusCode: 200..<300)
        .serializingData()

        let data = try await task.value
        let body = String(data: data, encoding: .utf8) ?? "<non-utf8 data>"
        print("✅ \(logPrefix) Response: \(method.rawValue) \(url.absoluteString)\nBody:\n\(body)")
        return data
    }
}

