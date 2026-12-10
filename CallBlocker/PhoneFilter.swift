import Foundation

struct BlockRule: Codable, Hashable, Identifiable {
    let normalizedPrefix: String // e.g., "842873" (prefix) or "84912345678" (exact 11-digit VN number)
    let isPrefix: Bool

    var id: String { "\(isPrefix ? "P" : "E")_\(normalizedPrefix)" }

    var displayText: String {
        let local: String
        if normalizedPrefix.hasPrefix("84") {
            local = "0" + normalizedPrefix.dropFirst(2)
        } else {
            local = "+" + normalizedPrefix
        }
        return isPrefix ? "\(local)* (Đầu số +\(normalizedPrefix))" : "\(local) (+\(normalizedPrefix))"
    }

    /// Trả về dải số E.164 (Int64) cần chặn.
    /// Số di động/cố định VN chuẩn quốc tế gồm 11 chữ số bắt đầu bằng 84 (tương đương 10 số bắt đầu bằng 0).
    /// Với đầu số ngắn (VD: 02873 -> 842873, dài 6 ký tự), tự động phủ toàn bộ 5 chữ số đuôi (100.000 số)
    /// và hỗ trợ cả dải 10 chữ số (VD: 1900 / 1800) nếu nhập đầu số dịch vụ.
    func phoneRanges() -> [ClosedRange<Int64>] {
        guard let baseVal = Int64(normalizedPrefix) else { return [] }

        if !isPrefix {
            return [baseVal...baseVal]
        }

        // Đầu số Việt Nam dạng 84... có tổng độ dài chuẩn 11 chữ số (VD: 84 + 9 chữ số = 11 chữ số)
        // Ngoài ra một số tổng đài/cố định cũ có thể 10 hoặc 11 chữ số -> phủ cả 10 và 11 chữ số nếu prefix <= 9 chữ số
        var ranges: [ClosedRange<Int64>] = []
        let len = normalizedPrefix.count

        if normalizedPrefix.hasPrefix("84") {
            // Phủ dải 11 chữ số (chuẩn số 10 số VN: 0xxx xxx xxx -> 84xxx xxx xxx)
            if len < 11 {
                let missing11 = 11 - len
                let mult11 = pow10(missing11)
                let start11 = baseVal * mult11
                let end11 = start11 + mult11 - 1
                ranges.append(start11...end11)
            } else {
                ranges.append(baseVal...baseVal)
            }
        } else {
            // Các đầu số đặc biệt như 1800, 1900 (tổng 8 hoặc 10 chữ số)
            for targetLen in [8, 10, 11] where len < targetLen {
                let mult = pow10(targetLen - len)
                let start = baseVal * mult
                let end = start + mult - 1
                ranges.append(start...end)
            }
            if ranges.isEmpty {
                ranges.append(baseVal...baseVal)
            }
        }

        return ranges
    }

    private func pow10(_ exp: Int) -> Int64 {
        var result: Int64 = 1
        for _ in 0..<exp {
            result *= 10
        }
        return result
    }
}

struct PhoneFilter {
    static let suiteName = "group.com.jixi.callblocker"
    static let keyRulesV2 = "blocked_rules_v2"
    static let keyEnabled = "blocking_enabled"
    static let keyLastExtSync = "last_ext_sync_count"

    static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: suiteName)
    }

    static func isAppGroupAvailable() -> Bool {
        return sharedDefaults != nil
    }

    static func isBlockingEnabled() -> Bool {
        guard let defaults = sharedDefaults else { return true }
        if defaults.object(forKey: keyEnabled) == nil {
            return true
        }
        return defaults.bool(forKey: keyEnabled)
    }

    static func setBlockingEnabled(_ enabled: Bool) {
        sharedDefaults?.set(enabled, forKey: keyEnabled)
        sharedDefaults?.synchronize()
    }

    /// Chuẩn hóa chuỗi nhập vào thành (normalizedDigits, isPrefix)
    /// - Nhập "02873" hoặc "02873*" -> prefix "842873" (chặn mọi số 10 chữ số bắt đầu bằng 02873)
    /// - Nhập đủ 10 số bắt đầu bằng 0 (VD: "0912345678") -> exact "84912345678"
    /// - Chặn đầu số quá ngắn (< 4 số sau khi đổi 84, VD "02" / "09") bị giới hạn tối thiểu 5 chữ số dạng 84xxx (tức >= 4 số dạng 0xxx)
    ///   để tránh vượt quá 1.000.000 số gây tràn RAM Extension của iOS.
    static func parseRule(_ raw: String) -> (rule: BlockRule?, error: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitWildcard = trimmed.hasSuffix("*")
        let digits = trimmed.filter { $0.isNumber }

        guard digits.count >= 3 else {
            return (nil, "Vui lòng nhập ít nhất 3 chữ số (VD: 02873 hoặc 0912345678)")
        }

        let normalized: String
        if digits.hasPrefix("0") {
            normalized = "84" + digits.dropFirst()
        } else if digits.hasPrefix("84") {
            normalized = digits
        } else if digits.hasPrefix("1800") || digits.hasPrefix("1900") {
            normalized = digits
        } else {
            normalized = "84" + digits
        }

        // Kiểm tra xem đây là đầu số hay số đầy đủ
        let isFullVNNumber = normalized.hasPrefix("84") && normalized.count >= 11 && !explicitWildcard
        let isPrefix = !isFullVNNumber

        if isPrefix && normalized.hasPrefix("84") && normalized.count < 5 {
            return (nil, "Đầu số quá ngắn (nhập tối thiểu 4 số, VD: 0287 hoặc 02873 để tránh quá tải RAM iOS)")
        }

        return (BlockRule(normalizedPrefix: normalized, isPrefix: isPrefix), nil)
    }

    static func getRules() -> [BlockRule] {
        guard let defaults = sharedDefaults,
              let data = defaults.data(forKey: keyRulesV2),
              let rules = try? JSONDecoder().decode([BlockRule].self, from: data) else {
            return []
        }
        return rules.sorted { $0.normalizedPrefix < $1.normalizedPrefix }
    }

    static func addRule(_ raw: String) -> (success: Bool, error: String?) {
        let parsed = parseRule(raw)
        guard let newRule = parsed.rule else {
            return (false, parsed.error ?? "Số không hợp lệ")
        }
        guard let defaults = sharedDefaults else {
            return (false, "Lỗi App Group (group.com.jixi.callblocker)")
        }

        var current = Set(getRules())
        current.insert(newRule)
        let sorted = Array(current).sorted { $0.normalizedPrefix < $1.normalizedPrefix }
        if let encoded = try? JSONEncoder().encode(sorted) {
            defaults.set(encoded, forKey: keyRulesV2)
            defaults.synchronize()
            return (true, nil)
        }
        return (false, "Không thể lưu quy tắc")
    }

    static func removeRule(_ rule: BlockRule) {
        guard let defaults = sharedDefaults else { return }
        var current = Set(getRules())
        current.remove(rule)
        let sorted = Array(current).sorted { $0.normalizedPrefix < $1.normalizedPrefix }
        if let encoded = try? JSONEncoder().encode(sorted) {
            defaults.set(encoded, forKey: keyRulesV2)
            defaults.synchronize()
        }
    }

    /// Gộp và sắp xếp các dải số tăng dần tuyệt đối, không chồng lấn
    static func mergedSortedRanges() -> [ClosedRange<Int64>] {
        if !isBlockingEnabled() {
            return []
        }

        var allRanges: [ClosedRange<Int64>] = []
        for rule in getRules() {
            allRanges.append(contentsOf: rule.phoneRanges())
        }

        guard !allRanges.isEmpty else { return [] }

        allRanges.sort {
            if $0.lowerBound == $1.lowerBound {
                return $0.upperBound < $1.upperBound
            }
            return $0.lowerBound < $1.lowerBound
        }

        var merged: [ClosedRange<Int64>] = [allRanges[0]]
        for current in allRanges.dropFirst() {
            let last = merged[merged.count - 1]
            if current.lowerBound <= last.upperBound + 1 {
                let newUpper = max(last.upperBound, current.upperBound)
                merged[merged.count - 1] = last.lowerBound...newUpper
            } else {
                merged.append(current)
            }
        }
        return merged
    }

    static func totalBlockedCount() -> Int64 {
        return mergedSortedRanges().reduce(0) { $0 + ($1.upperBound - $1.lowerBound + 1) }
    }

    static func setLastExtensionSyncCount(_ count: Int64) {
        sharedDefaults?.set(count, forKey: keyLastExtSync)
        sharedDefaults?.synchronize()
    }

    static func getLastExtensionSyncCount() -> Int64 {
        return (sharedDefaults?.object(forKey: keyLastExtSync) as? NSNumber)?.int64Value ?? -1
    }
}
