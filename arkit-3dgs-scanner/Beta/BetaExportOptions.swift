// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026. See LICENSE and NOTICE.
import SwiftUI

struct BetaExportOptions: View {
    @AppStorage("beta.export.selection") private var selection = 1
    private func option(_ bit: Int) -> Binding<Bool> {
        Binding(get: { selection & bit != 0 }, set: { enabled in
            let next = enabled ? selection | bit : selection & ~bit
            if next & 7 != 0 { selection = next }
        })
    }
    var body: some View {
        Menu {
            Toggle(L10n.text("基础"), isOn: option(1))
            Toggle(L10n.text("LiDAR 点云"), isOn: option(2))
            Toggle(L10n.text("原始视频（MP4）"), isOn: option(4))
        } label: {
            Image(systemName: "gearshape").frame(minWidth: 44, minHeight: 44)
        }.accessibilityLabel(L10n.text("保存内容"))
            .accessibilityIdentifier("betaExportOptions")
    }
}
