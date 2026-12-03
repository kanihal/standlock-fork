import Foundation
import Testing
import CoreServices
@testable import Detection
import StandLockCore

@Suite("Quit reason")
struct QuitReasonReaderTests {
    @Test func quitAppleEventReasonIsDecoded() {
        let cases: [(OSType, SystemTerminationReason)] = [(kAEShutDown, .shutdown), (kAERestart, .restart),
                                                      (kAEReallyLogOut, .logout), (kAEQuitAll, .systemQuitAll)]
        for (code, expected) in cases {
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication),
                targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            event.setParam(NSAppleEventDescriptor(typeCode: OSType(code)), forKeyword: AEKeyword(kAEQuitReason))
            #expect(QuitReasonReader.reason(for: event) == expected)
        }
        #expect(QuitReasonReader.reason(for: nil) == .ordinaryQuit)
    }

    @Test func unknownReasonCannotBypassOrdinaryQuitEnforcement() {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication),
            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(typeCode: 0), forKeyword: AEKeyword(kAEQuitReason))
        #expect(!QuitReasonReader.reason(for: event).allowsTermination(hasUnfinishedBreak: true))
        #expect(SystemTerminationReason.shutdown.allowsTermination(hasUnfinishedBreak: true))
        #expect(SystemTerminationReason.logout.allowsTermination(hasUnfinishedBreak: true))
    }
}
