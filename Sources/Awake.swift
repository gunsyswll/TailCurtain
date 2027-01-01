import IOKit.pwr_mgt

/// Under the curtain the Mac must go on working. macOS would turn the screen off after a few minutes without input,
/// and with it lock the Mac and go to sleep: automation stops, and a remote view gets the lock screen.
/// This holds off both, on battery too. Closing the lid, choosing Sleep or locking the Mac still works, and macOS
/// lets go of it by itself when this process ends.
final class Awake {
    private var id = IOPMAssertionID(0)
    private var isOn = false, failed = false

    func set(_ on: Bool) {
        guard on != isOn else { return }
        if on {
            let rc = IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "TailCurtain: the curtain is up" as CFString, &id)
            isOn = rc == kIOReturnSuccess
            if !isOn && !failed { log("the Mac may go to sleep under the curtain (error \(rc))") }
            failed = !isOn
        } else {
            IOPMAssertionRelease(id)
            isOn = false
        }
    }
}
