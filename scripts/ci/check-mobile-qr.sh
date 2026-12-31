#!/bin/sh
# macOS only. Build mobile_test.k first, or pass a prebuilt binary.
# The K test emits the real 224x224 KMOB card raster. Core Image is an
# independent reader and receives no module grid or encoder metadata.
set -eu
cd "$(dirname "$0")/../.."
test_bin=${1:-./build/mobile_test}
if [ ! -x "$test_bin" ]; then
    echo "Missing mobile_test binary: $test_bin" >&2
    exit 1
fi
exec xcrun swift - "$test_bin" <<'SWIFT'
import Foundation
import CoreImage

let reader = CIDetector(ofType: CIDetectorTypeQRCode,
                        context: CIContext(options: [.useSoftwareRenderer: true]),
                        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])!
for uid in ["A", "kABC123def4", "a-z_~A.94", String(repeating: "x", count: 65),
            String(repeating: "y", count: 66), String(repeating: "Z", count: 128)] {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
    process.arguments = ["--qr-rgba", uid]
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0, data.count == 224 * 224 * 4 else {
        print("Invalid QR raster for UID length", uid.utf8.count)
        exit(1)
    }
    let image = CIImage(bitmapData: data, bytesPerRow: 224 * 4,
                        size: CGSize(width: 224, height: 224), format: .RGBA8,
                        colorSpace: CGColorSpaceCreateDeviceRGB())
    let decoded = reader.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    guard decoded == ["kchat://user/" + uid] else {
        print("QR mismatch for UID length", uid.utf8.count, decoded)
        exit(1)
    }
    print("Core Image QR passed, UID bytes =", uid.utf8.count)
}
let login = "kchat://qr-login/AbCdEfGhIjKlMnOpQrStUvWx?s=https://chat.example.com"
let process = Process(), pipe = Pipe()
process.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
process.arguments = ["--qr-login", login]
process.standardOutput = pipe
try process.run()
let data = pipe.fileHandleForReading.readDataToEndOfFile()
process.waitUntilExit()
let side = data.count == 246 * 246 * 4 ? 246 : (data.count == 318 * 318 * 4 ? 318 : 0)
guard process.terminationStatus == 0, side > 0 else {
    print("Invalid login QR raster", data.count)
    exit(1)
}
let image = CIImage(bitmapData: data, bytesPerRow: side * 4,
                    size: CGSize(width: side, height: side), format: .RGBA8,
                    colorSpace: CGColorSpaceCreateDeviceRGB())
let decoded = reader.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
guard decoded == [login] else {
    print("Login QR mismatch", decoded)
    exit(1)
}
print("Core Image login QR passed")
SWIFT
