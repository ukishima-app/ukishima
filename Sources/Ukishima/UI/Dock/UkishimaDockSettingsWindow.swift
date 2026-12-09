// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit

/// The dock's settings used to have a window of their own. They now live on
/// the dock's page in Ukishima's settings; this only keeps the old way in.
@MainActor
final class UkishimaDockSettingsWindow {
    static let shared = UkishimaDockSettingsWindow()

    func show() { UkishimaDockSettingsRoute.open() }
}
