#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
for lang in en ru; do
    plutil -lint "Resources/$lang.lproj/Localizable.strings" "Resources/$lang.lproj/InfoPlist.strings"
done
# Parse with the same Foundation format used by the app and check key/format parity.
swift - <<'SWIFT'
import Foundation
func read(_ language: String, _ table: String) throws -> [String:String] {
    let path = "Resources/\(language).lproj/\(table).strings"
    let data = try Data(contentsOf: URL(fileURLWithPath:path))
    return try PropertyListSerialization.propertyList(from:data,format:nil) as! [String:String]
}
for table in ["Localizable","InfoPlist"] {
    let ru = try read("ru",table), en = try read("en",table)
    precondition(!ru.isEmpty && Set(ru.keys)==Set(en.keys), "Missing localization key")
    let pattern = try NSRegularExpression(pattern: "%(?:[0-9]+\\$)?(?:0[0-9]+)?[d@]")
    func formats(_ s:String) -> [String] {
        pattern.matches(in:s,range:NSRange(s.startIndex...,in:s)).map { String(s[Range($0.range,in:s)!]) }.sorted()
    }
    for key in ru.keys { precondition(formats(ru[key]!) == formats(en[key]!), "Format mismatch: \(key)") }
    if table=="Localizable" {
        precondition(ru["Настройки"]=="Настройки" && en["Настройки"]=="Settings")
        precondition(String(format:en["Полка · %@"]!, "2")=="Shelf · 2")
    }
    print("PASS: \(table) has \(ru.count) matching Russian/English entries")
}
SWIFT
