//
//  BoringHeader.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 04/08/24.
//

import Defaults
import SwiftUI

struct BoringHeader: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @StateObject var tvm = ShelfStateViewModel.shared
    /// Over the lock screen: no tabs and no tools (IslandLockScreen).
    @ObservedObject var lockScreen = IslandLockScreen.shared
    /// Hoverbird: the top-bar buttons turned off in Settings › Top bar (read here so the bar updates live).
    @Default(.islandHiddenHeaderButtons) private var hiddenButtons
    @Default(.showMirror) private var mirrorOn

    /// Room for the buttons right of the notch (the same space the tabs get on the left).
    private var buttonSide: CGFloat {
        (openNotchSize.width - 2 * (cornerRadiusInsets.opened.bottom + 12) - vm.closedNotchSize.width) / 2 - 4
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack {
                if !lockScreen.isLocked && (!tvm.isEmpty || coordinator.alwaysShowTabs) {
                    TabSelectionView()
                } else if vm.notchState == .open {
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(vm.notchState == .closed ? 0 : 1)
            .blur(radius: vm.notchState == .closed ? 20 : 0)
            .zIndex(2)

            if vm.notchState == .open {
                Rectangle()
                    .fill(NSScreen.screen(withUUID: coordinator.selectedScreenUUID)?.safeAreaInsets.top ?? 0 > 0 ? .black : .clear)
                    .frame(width: vm.closedNotchSize.width)
                    .mask {
                        NotchShape()
                    }
            }

            HStack(spacing: 1) {
                if vm.notchState == .open {
                    if isHUDType(coordinator.sneakPeek.type) && coordinator.sneakPeek.show && Defaults[.showOpenNotchHUD] {
                        OpenNotchHUD(type: $coordinator.sneakPeek.type, value: $coordinator.sneakPeek.value, icon: $coordinator.sneakPeek.icon)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    } else if !lockScreen.isLocked {
                        // Hoverbird: Windows · Pin · Lock · Awake · Calendar · Camera · Connections · Settings
                        // (always last). Buttons turned off in Settings › Top bar are left out, so the rest
                        // close up; when all of them are on they narrow a little to fit beside the notch.
                        let items = IslandHeaderItem.visible(hidden: hiddenButtons, mirrorOn: mirrorOn)
                        ForEach(items) { item in
                            headerButton(item)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(item.label)
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("island.header.\(item.id)")
                        }
                        .environment(\.islandHeaderButtonWidth,
                                     IslandHeaderItem.buttonWidth(count: items.count, side: buttonSide, spacing: 1))
                    }
                }
            }
            .font(.system(.headline, design: .rounded))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .opacity(vm.notchState == .closed ? 0 : 1)
            .blur(radius: vm.notchState == .closed ? 20 : 0)
            .zIndex(2)
        }
        .foregroundColor(.gray)
        .environmentObject(vm)
    }

    @ViewBuilder
    private func headerButton(_ item: IslandHeaderItem) -> some View {
        switch item {
        case .windows: WindowsHeaderButton()
        case .pin: PinHeaderButton()
        case .lock: LockHeaderButton()
        case .awake: AwakeHeaderButton()
        case .calendar: CalendarHeaderButton()
        case .camera: CameraHeaderButton()
        // Connections (Wi-Fi / hotspot / Ethernet / Bluetooth) instead of the battery — this Mac's
        // battery lives in Home's Batteries card.
        case .connectivity: ConnectivityHeaderButton()
        case .settings: SettingsHeaderButton()
        }
    }

    func isHUDType(_ type: SneakContentType) -> Bool {
        switch type {
        case .volume, .brightness, .backlight, .mic:
            return true
        default:
            return false
        }
    }
}

