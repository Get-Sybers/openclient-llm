//
//  APIClient+URLErrors.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension APIClient {
    func mapURLError(_ error: URLError) -> APIError {
        LogManager.error("URLError \(error.code.rawValue)")
        switch error.code {
        case .cannotFindHost, .dnsLookupFailed:
            return .networkError(String(localized: "Could not find the server. Please check the URL."))
        case .cannotConnectToHost:
            return .networkError(String(localized: "Could not connect to the server."))
        case .notConnectedToInternet:
            return .networkError(String(localized: "No internet connection. Please check your network."))
        case .timedOut:
            return .networkError(String(localized: "The request timed out. The server may be slow or unreachable."))
        case .networkConnectionLost:
            return .networkError(String(localized: "The network connection was lost."))
        case .secureConnectionFailed:
            return .networkError(String(localized: "Could not establish a secure connection to the server."))
        case .serverCertificateUntrusted, .serverCertificateHasBadDate,
            .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
            return .networkError(String(localized: "The server certificate is not trusted."))
        case .cancelled:
            return .networkError(String(localized: "The request was cancelled."))
        default:
            return .networkError(String(localized: "A network error occurred. Please try again."))
        }
    }
}
