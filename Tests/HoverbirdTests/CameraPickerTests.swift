//
//  CameraPickerTests.swift
//  HoverbirdTests
//
//  The camera mirror starts on the Mac's camera, not a nearby iPhone (Continuity Camera).
//

@testable import Hoverbird

private func camera(_ id: String, builtIn: Bool = false, iPhone: Bool = false) -> CameraCandidate {
    CameraCandidate(id: id, name: id, isBuiltIn: builtIn, isIPhone: iPhone)
}

private let mac = camera("mac", builtIn: true)
private let phone = camera("iphone", iPhone: true)
private let webcam = camera("logitech")

let cameraPickerTests = TestSuite("CameraPicker", [
    test("the Mac's camera wins even when the iPhone is listed first") {
        expectEqual(CameraPicker.pick(.mac, in: [phone, mac])?.id, "mac")
        expectEqual(CameraPicker.pick(.mac, in: [mac, phone])?.id, "mac")
    },
    test("switching to the iPhone") {
        expectEqual(CameraPicker.pick(.iPhone, in: [mac, phone])?.id, "iphone")
        expectNil(CameraPicker.pick(.iPhone, in: [mac]), "no iPhone nearby")
    },
    test("Macs without a built-in camera use a webcam before the iPhone") {
        expectEqual(CameraPicker.pick(.mac, in: [phone, webcam])?.id, "logitech")
        expectEqual(CameraPicker.pick(.mac, in: [webcam, phone, mac])?.id, "mac", "built-in beats a webcam")
    },
    test("only an iPhone → the iPhone; no cameras → nil") {
        expectEqual(CameraPicker.pick(.mac, in: [phone])?.id, "iphone")
        expectNil(CameraPicker.pick(.mac, in: []))
    },
])
