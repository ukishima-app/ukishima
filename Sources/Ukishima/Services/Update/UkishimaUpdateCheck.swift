// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import Foundation

/// What an update check without a usable release means.
enum UkishimaUpdateCheck {
    /// GitHub answers 404 while the repository has no release yet: then
    /// there is nothing newer, and the app is up to date. Other answers
    /// name their reason instead of a bare dash.
    static func state(for response: URLResponse?, error: Error?) -> UpdateService.State {
        if let error { return .failed(error.localizedDescription) }
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            return .failed("Keine Antwort von GitHub.")
        }
        switch status {
        case 404: return .upToDate
        case 403, 429: return .failed("GitHub lässt gerade keine Anfragen zu. Versuch es später noch einmal.")
        case 200: return .failed("Die Antwort von GitHub enthielt kein Release.")
        default: return .failed("GitHub antwortete mit Fehler \(status).")
        }
    }
}
