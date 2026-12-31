import AppKit
import CoreGraphics
import CoreImage
import Darwin
import Foundation
import IOKit
import Metal

// Ensure we ALWAYS restore display settings even on signal/crash.
private func restoreAll() {
    CGDisplayRestoreColorSyncSettings()
    if let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
       let sym = dlsym(handle, "CGDisplayForceToGray") {
        typealias ForceGrayFn = @convention(c) (Bool) -> Void
        let fn = unsafeBitCast(sym, to: ForceGrayFn.self)
        fn(false)
    }
}

signal(SIGINT) { _ in restoreAll(); _exit(130) }
signal(SIGTERM) { _ in restoreAll(); _exit(143) }
defer { restoreAll() }

print("=== Flatpage Phase 0 Spike (macOS 26.5.1) ===")
print("OS: \(ProcessInfo.processInfo.operatingSystemVersionString)")

// 1. Enumerate Displays
var displayCount: UInt32 = 0
CGGetActiveDisplayList(0, nil, &displayCount)
var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
CGGetActiveDisplayList(displayCount, &displays, &displayCount)
print("\n[1] Active Displays (\(displays.count)):")
for id in displays {
    let screen = NSScreen.screens.first {
        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
    }
    let name = screen?.localizedName ?? "Display \(id)"
    let isBuiltin = CGDisplayIsBuiltin(id) != 0
    let isMain = CGDisplayIsMain(id) != 0
    let bounds = CGDisplayBounds(id)
    let scale = screen?.backingScaleFactor ?? 1.0
    let edr = screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1.0
    print("  - ID=\(id) name=\"\(name)\" builtin=\(isBuiltin) main=\(isMain) bounds=\(Int(bounds.width))x\(Int(bounds.height)) scale=\(scale)x maxEDR=\(edr)")
}

// 2. Gamma LUT Check (CGSetDisplayTransferByTable)
print("\n[2] Gamma LUT Test (CGSetDisplayTransferByTable):")
for id in displays {
    var origR = [CGGammaValue](repeating: 0, count: 256)
    var origG = [CGGammaValue](repeating: 0, count: 256)
    var origB = [CGGammaValue](repeating: 0, count: 256)
    var sampleCount: UInt32 = 0
    let getErr = CGGetDisplayTransferByTable(id, 256, &origR, &origG, &origB, &sampleCount)
    print("  - ID=\(id) readOrig=\(getErr.rawValue) samples=\(sampleCount) orig[0]=\(origR.first ?? -1) orig[last]=\(sampleCount > 0 ? origR[Int(sampleCount) - 1] : -1)")

    var testR = [CGGammaValue](repeating: 0, count: 256)
    var testG = [CGGammaValue](repeating: 0, count: 256)
    var testB = [CGGammaValue](repeating: 0, count: 256)
    for i in 0..<256 {
        let t = Float(i) / 255.0
        let v = 0.04 + t * (0.80 - 0.04)
        testR[i] = v
        testG[i] = v * 0.96
        testB[i] = v * 0.88
    }
    let setErr = CGSetDisplayTransferByTable(id, 256, testR, testG, testB)
    var readR = [CGGammaValue](repeating: 0, count: 256)
    var readG = [CGGammaValue](repeating: 0, count: 256)
    var readB = [CGGammaValue](repeating: 0, count: 256)
    var readCount: UInt32 = 0
    let verifyErr = CGGetDisplayTransferByTable(id, 256, &readR, &readG, &readB, &readCount)
    let firstVal = readCount > 0 ? readR[0] : -1
    let lastVal = readCount > 0 ? readR[Int(readCount) - 1] : -1
    print("    setErr=\(setErr.rawValue) verifyErr=\(verifyErr.rawValue) readBack[0]=\(String(format: "%.3f", firstVal)) readBack[last]=\(String(format: "%.3f", lastVal))")
}
CGDisplayRestoreColorSyncSettings()
print("  - Restored ColorSync settings cleanly.")

// 3. Desaturation Tracks Check
print("\n[3] Desaturation Track Availability:")
// Track B: CGDisplayForceToGray / CGDisplayUsesForceToGray
if let appServices = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY) {
    let usesSym = dlsym(appServices, "CGDisplayUsesForceToGray")
    let setSym = dlsym(appServices, "CGDisplayForceToGray")
    print("  - Track B (CGDisplayForceToGray): usesSym=\(usesSym != nil) setSym=\(setSym != nil)")
    if let usesSym, let setSym {
        typealias UsesGrayFn = @convention(c) () -> Bool
        typealias ForceGrayFn = @convention(c) (Bool) -> Void
        let usesGray = unsafeBitCast(usesSym, to: UsesGrayFn.self)
        let forceGray = unsafeBitCast(setSym, to: ForceGrayFn.self)
        let before = usesGray()
        forceGray(true)
        let during = usesGray()
        forceGray(before)
        let after = usesGray()
        print("    before=\(before) during=\(during) after=\(after)")
    }
}

// Track A: MediaAccessibility MADisplayFilterPref (macOS system Color Filters)
if let ma = dlopen("/System/Library/Frameworks/MediaAccessibility.framework/MediaAccessibility", RTLD_LAZY) {
    let s1 = dlsym(ma, "MADisplayFilterPrefGetCategoryEnabled")
    let s2 = dlsym(ma, "MADisplayFilterPrefSetCategoryEnabled")
    let s3 = dlsym(ma, "MADisplayFilterPrefGetType")
    let s4 = dlsym(ma, "MADisplayFilterPrefSetType")
    print("  - Track A-MA (MediaAccessibility DisplayFilterPref): getEnabled=\(s1 != nil) setEnabled=\(s2 != nil) getType=\(s3 != nil) setType=\(s4 != nil)")
}

// Track C: Check SkyLight / CoreGraphics CGSWindowFilter & CALayer.backgroundFilters
if let sl = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) {
    let cgsMain = dlsym(sl, "SLSMainConnectionID")
    let newFilter = dlsym(sl, "SLSNewCIFilterByName")
    let addFilter = dlsym(sl, "SLSAddWindowFilter")
    let setFilterVal = dlsym(sl, "SLSSetCIFilterValuesFromDictionary")
    let releaseFilter = dlsym(sl, "SLSReleaseCIFilter")
    let removeFilter = dlsym(sl, "SLSRemoveWindowFilter")
    print("  - Track A-Backdrop (SkyLight SLS*CIFilter): conn=\(cgsMain != nil) new=\(newFilter != nil) add=\(addFilter != nil) set=\(setFilterVal != nil) rel=\(releaseFilter != nil) rem=\(removeFilter != nil)")
}

// 4. Hardware Backlight (DisplayServices) & Apple Silicon Dither check
print("\n[4] Flicker-Free Backlight & Dither Check:")
if let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY) {
    let getB = dlsym(ds, "DisplayServicesGetBrightness")
    let setB = dlsym(ds, "DisplayServicesSetBrightness")
    print("  - DisplayServices: getBrightness=\(getB != nil) setBrightness=\(setB != nil)")
    if let getB {
        typealias GetBFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        let fn = unsafeBitCast(getB, to: GetBFn.self)
        for id in displays {
            var b: Float = -1
            let r = fn(id, &b)
            print("    ID=\(id) brightnessErr=\(r) value=\(String(format: "%.3f", b))")
        }
    }
}

// Inspect AppleCLCD2 / IOMobileFramebuffer enableDither property (read-only)
var iter: io_iterator_t = 0
let match = IOServiceMatching("IOMobileFramebuffer")
let kr = IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter)
if kr == KERN_SUCCESS {
    var count = 0
    while case let svc = IOIteratorNext(iter), svc != 0 {
        count += 1
        var nameBuf = [CChar](repeating: 0, count: 128)
        IORegistryEntryGetName(svc, &nameBuf)
        let name = String(cString: nameBuf)
        let ditherProp = IORegistryEntryCreateCFProperty(svc, "enableDither" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        print("  - IOMobileFramebuffer[\(count)] name=\(name) enableDither=\(String(describing: ditherProp))")
        IOObjectRelease(svc)
    }
    IOObjectRelease(iter)
} else {
    print("  - IOMobileFramebuffer matching failed: \(kr)")
}

// 5. Metal Runtime Shader Compilation + NSWindow Overlay & sharingType = .none Check
print("\n[5] Metal + NSWindow Overlay + sharingType=.none Test:")
if let device = MTLCreateSystemDefaultDevice() {
    print("  - Metal Device: \(device.name)")
    let testShader = """
    #include <metal_stdlib>
    using namespace metal;
    fragment float4 test_frag(float4 pos [[position]]) {
        return float4(0.5, 0.5, 0.5, 0.05);
    }
    """
    do {
        let lib = try device.makeLibrary(source: testShader, options: nil)
        print("  - Runtime Metal library compiled OK: functions=\(lib.functionNames)")
    } catch {
        print("  - Runtime Metal compile ERROR: \(error)")
    }
} else {
    print("  - Metal Device unavailable!")
}

// Start minimal NSApplication to test NSWindow, backgroundFilters, and sharingType=.none
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

if let mainScreen = NSScreen.main {
    let rect = NSRect(x: mainScreen.frame.minX + 100, y: mainScreen.frame.minY + 100, width: 320, height: 180)
    let win = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
    win.isOpaque = false
    win.backgroundColor = NSColor(calibratedRed: 1.0, green: 0.0, blue: 1.0, alpha: 0.5)
    win.ignoresMouseEvents = true
    win.level = .screenSaver
    win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    win.sharingType = .none
    win.contentView?.wantsLayer = true
    win.contentView?.layerUsesCoreImageFilters = true
    if let filter = CIFilter(name: "CIColorControls", parameters: [kCIInputSaturationKey: 0.0]) {
        win.contentView?.layer?.backgroundFilters = [filter]
    }
    win.orderFrontRegardless()
    let winNum = win.windowNumber

    // Check window sharingType property readback
    print("  - NSWindow created winNum=\(winNum) level=\(win.level.rawValue) ignoresMouse=\(win.ignoresMouseEvents) sharingType=\(win.sharingType.rawValue)")
    if let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
        let found = infoList.first { ($0[kCGWindowNumber as String] as? Int) == winNum }
        let sharing = found?[kCGWindowSharingState as String]
        print("  - CGWindowListCopyWindowInfo sharingState=\(String(describing: sharing)) (0 = none)")
    }

    // Also test SLS backdrop filter attachment on our own window (verify if it attaches cleanly without error)
    if let sl = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
       let connSym = dlsym(sl, "SLSMainConnectionID"),
       let newSym = dlsym(sl, "SLSNewCIFilterByName"),
       let setSym = dlsym(sl, "SLSSetCIFilterValuesFromDictionary"),
       let addSym = dlsym(sl, "SLSAddWindowFilter"),
       let remSym = dlsym(sl, "SLSRemoveWindowFilter"),
       let relSym = dlsym(sl, "SLSReleaseCIFilter") {
        typealias ConnFn = @convention(c) () -> Int32
        typealias NewFn = @convention(c) (Int32, CFString, UnsafeMutablePointer<Int32>) -> Int32
        typealias SetFn = @convention(c) (Int32, Int32, CFDictionary) -> Int32
        typealias AddFn = @convention(c) (Int32, Int32, Int32, Int32) -> Int32
        typealias RemFn = @convention(c) (Int32, Int32, Int32) -> Int32
        typealias RelFn = @convention(c) (Int32, Int32) -> Int32
        let cid = unsafeBitCast(connSym, to: ConnFn.self)()
        var fid: Int32 = 0
        let e1 = unsafeBitCast(newSym, to: NewFn.self)(cid, "CIColorControls" as CFString, &fid)
        let e2 = unsafeBitCast(setSym, to: SetFn.self)(cid, fid, ["inputSaturation": 0.25] as CFDictionary)
        // type 1 = background filter behind window
        let e3 = unsafeBitCast(addSym, to: AddFn.self)(cid, Int32(winNum), fid, 1)
        let e4 = unsafeBitCast(remSym, to: RemFn.self)(cid, Int32(winNum), fid)
        let e5 = unsafeBitCast(relSym, to: RelFn.self)(cid, fid)
        print("  - SkyLight CIColorControls backdrop test: cid=\(cid) fid=\(fid) new=\(e1) set=\(e2) add=\(e3) rem=\(e4) rel=\(e5)")
    }

    win.orderOut(nil)
}

print("\n=== Phase 0 Spike Complete ===")
