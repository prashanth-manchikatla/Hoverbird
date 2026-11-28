//
//  TheaterSignInTests.swift
//  HoverbirdTests
//
//  Which cookie domains the Theater treats as a streaming service's sign-in.
//

@testable import Hoverbird

let theaterSignInTests = TestSuite("TheaterSignIns", [
    test("Amazon's sign-in domains count (Prime Video signs in through them)") {
        expect(TheaterSignIns.isServiceDomain("amazon.in"))
        expect(TheaterSignIns.isServiceDomain(".amazon.co.uk"))
        expect(TheaterSignIns.isServiceDomain("www.amazon.com"))
    },
    test("streaming services count, with or without a leading dot or subdomain") {
        expect(TheaterSignIns.isServiceDomain("netflix.com"))
        expect(TheaterSignIns.isServiceDomain(".netflix.com"))
        expect(TheaterSignIns.isServiceDomain("www.NETFLIX.com"), "case-insensitive")
        expect(TheaterSignIns.isServiceDomain("www.hotstar.com"))
    },
    test("look-alike domains don't count") {
        expect(!TheaterSignIns.isServiceDomain("evilamazon.com"))
        expect(!TheaterSignIns.isServiceDomain("amazon.evil.com"))
        expect(!TheaterSignIns.isServiceDomain("notnetflix.com"))
        expect(!TheaterSignIns.isServiceDomain("netflix.com.evil.example"))
        expect(!TheaterSignIns.isServiceDomain("example.com"))
        expect(!TheaterSignIns.isServiceDomain(""))
    },
])
