// อ่านอย่างเดียว: Desktop ปัจจุบันของแต่ละจอ + หน้าต่างปกติอยู่ Desktop ไหน (ใส่ pid = ดูเฉพาะแอปนั้น)
import AppKit
@_silgen_name("CGSMainConnectionID") func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") func CGSCopyManagedDisplaySpaces(_ cid: Int32) -> CFArray
@_silgen_name("CGSCopySpacesForWindows") func CGSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ wids: CFArray) -> CFArray
let only = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) : nil
let cid = CGSMainConnectionID()
var label: [Int: String] = [:]
for (d, display) in ((CGSCopyManagedDisplaySpaces(cid) as? [[String: Any]]) ?? []).enumerated() {
    let current = (display["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int
    var desk = 0
    var names: [String] = []
    for space in (display["Spaces"] as? [[String: Any]]) ?? [] {
        guard let id = space["ManagedSpaceID"] as? Int else { continue }
        let type = space["type"] as? Int ?? 0
        if type == 0 { desk += 1 }
        let name = "จอ\(d + 1)-" + (type == 0 ? "D\(desk)" : "เต็มจอ") + (id == current ? "*" : "")
        label[id] = name
        names.append(name)
    }
    print("จอ \(d + 1):", names.joined(separator: " "))
}
let list = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
var rows: [String] = []
for w in list where (w[kCGWindowLayer as String] as? Int) == 0 {
    guard let id = w[kCGWindowNumber as String] as? Int, let owner = w[kCGWindowOwnerName as String] as? String,
          let pid = w[kCGWindowOwnerPID as String] as? Int, only == nil || only == pid,
          let b = w[kCGWindowBounds as String] as? [String: CGFloat], (b["Width"] ?? 0) > 200, (b["Height"] ?? 0) > 150,
          (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
    let spaces = (CGSCopySpacesForWindows(cid, 7, [id] as CFArray) as? [Int]) ?? []
    guard !spaces.isEmpty else { continue }
    rows.append("\(spaces.map { label[$0] ?? "space\($0)" }.joined(separator: "+"))  \(owner)  \(Int(b["X"]!)),\(Int(b["Y"]!)) \(Int(b["Width"]!))x\(Int(b["Height"]!))")
}
print(rows.sorted().joined(separator: "\n"))
