//
//  NotificationTextTests.swift
//  HoverbirdTests
//
//  Notifications › Copy OTP and Open Link read the code / link out of the message text.
//

import Foundation
@testable import Hoverbird

let notificationTextTests = TestSuite("Notification text", [
    test("finds a verification code") {
        expectEqual(NotificationMirror.oneTimeCode(in: "123456 is your OTP for login"), "123456")
        expectEqual(NotificationMirror.oneTimeCode(in: "Use PIN 7391 to sign in"), "7391")
        expectEqual(NotificationMirror.oneTimeCode(in: "Your verification code is 482913"), "482913", "at the very end")
    },
    test("a code that ends a sentence (\"… is 482913.\")") {
        expectEqual(NotificationMirror.oneTimeCode(in: "Your verification code is 482913. Don't share it."), "482913")
        expectEqual(NotificationMirror.oneTimeCode(in: "Your OTP is 123456, valid for 10 minutes"), "123456")
    },
    test("needs a hint word (otp, code, verify…)") {
        expectNil(NotificationMirror.oneTimeCode(in: "Meeting moved to room 4412 at 1530"))
    },
    test("skips amounts, card digits and decimals") {
        expectNil(NotificationMirror.oneTimeCode(in: "Rs 45000 debited from a/c, call us for a code"), "amount after Rs")
        expectNil(NotificationMirror.oneTimeCode(in: "INR 25000 credited. Login to view"), "amount after INR")
        expectNil(NotificationMirror.oneTimeCode(in: "Card xxxx1234 used, code sent"), "masked card digits")
        expectNil(NotificationMirror.oneTimeCode(in: "Your code is 12.345678"), "decimal number")
        expectEqual(NotificationMirror.oneTimeCode(in: "OTP 556677 for payment of ₹2500"), "556677", "the code, not the amount")
    },
    test("a 4-digit year isn't a code") {
        expectNil(NotificationMirror.oneTimeCode(in: "Your sign in from 2026 was verified"))
    },
    test("finds the first link") {
        expectEqual(NotificationMirror.firstLink(in: "Track it at https://example.com/t/123 now")?.absoluteString, "https://example.com/t/123")
        expectEqual(NotificationMirror.firstLink(in: "Read https://a.example/1 or https://b.example/2")?.host, "a.example")
        expectNil(NotificationMirror.firstLink(in: "No link in this message"))
    },
])
