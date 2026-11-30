// Prints the free space of the volume the simulator lives on, read the way the app reads it.
//   swift Scripts/promo/free-space.swift
import Foundation

let url = URL(fileURLWithPath: NSHomeDirectory())
let keys: Set<URLResourceKey> = [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
let values = try url.resourceValues(forKeys: keys)
print("available=\(values.volumeAvailableCapacity ?? -1) important=\(values.volumeAvailableCapacityForImportantUsage ?? -1) total=\(values.volumeTotalCapacity ?? -1)")
