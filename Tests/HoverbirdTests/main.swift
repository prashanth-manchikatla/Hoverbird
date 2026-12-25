//
//  main.swift
//  HoverbirdTests
//
//  Lists the suites and runs them. Add a new suite here after creating its file.
//  Run with ./Scripts/test.sh (options: --filter <text>, --list).
//

import Foundation

// test.sh runs this with HOME pointed at a throwaway folder; refuse to run against your real one.
guard ProcessInfo.processInfo.environment["HOVERBIRD_TESTS"] == "1" else {
    print("Run the tests with ./Scripts/test.sh (it gives them a throwaway home folder).")
    exit(2)
}

let suites: [TestSuite] = [
    sandboxTests,
    linkCleanerTests,
    notificationTextTests,
    claudePlanTests,
    tileLayoutTests,
    ottDetectorTests,
    theaterSignInTests,
    cameraPickerTests,
    islandTuningTests,
    aiPricingTests,
    claudeLogTests,
    theaterPolicyTests,
    theaterFocusTests,
    lockScreenTests,
    diagnosticsRedactionTests,
    privateFilesTests,
    concealedCopyTests,
    securityMiscTests,
    updateCheckerTests,
    selfUpdateTests,
    cinemaSignInReuseTests,
    islandGlassLookTests,
    islandHeaderItemTests,
    islandHitAreaTests,
    otherAppMenuCloserTests,
    cinemaSuggestionTests,
    theaterContinuityTests,
    featureRegressionTests,
    islandContextRouterTests,
    permissionsSetupTests,
    permissionHealthTests,
    notificationOpenTests,
    aiSessionDetailTests,
    netflixPosterTests,
    notificationKeepAliveTests,
    meetingAlertTests,
    assistantCoreTests,
    smartActionsTests,
    awakeOnByDefaultTests,
    clipboardLimitTests,
    notificationAITests,
    askParserTests,
    askBriefTests,
    askBrainTests,
    askRound4Tests,
    askCloudTests,
    askCancelTests,
    askFieldVisibilityTests,
    orderArrivalTests,
    orderStepTests,
]

let status = await TestRunner.run(suites, arguments: Array(CommandLine.arguments.dropFirst()))
exit(status)
