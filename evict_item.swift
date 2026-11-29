// evict-item FILE...: ask each file's cloud provider (iCloud Drive, or a File
// Provider app such as Google Drive or OneDrive) to drop the local copy and
// keep the file online-only. Replaces `fileproviderctl evict`, which recent
// macOS no longer has. Exits 1 if any file could not be evicted, with the
// reason on stderr; a file that has not finished uploading is refused.
// Build: swiftc -O -o evict-item evict_item.swift
import Foundation

let paths = CommandLine.arguments.dropFirst()
if paths.isEmpty {
  FileHandle.standardError.write("usage: evict-item FILE...\n".data(using: .utf8)!)
  exit(64)
}
var failed = false
for path in paths {
  do {
    try FileManager.default.evictUbiquitousItem(at: URL(fileURLWithPath: path))
  } catch {
    FileHandle.standardError.write("\(path): \(error.localizedDescription)\n".data(using: .utf8)!)
    failed = true
  }
}
exit(failed ? 1 : 0)
