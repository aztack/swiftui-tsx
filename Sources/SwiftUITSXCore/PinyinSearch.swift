import Foundation

/// Zero-dependency, thread-safe Chinese Pinyin converter backed by macOS Foundation CFStringTransform
/// with per-scalar caching, automatic ü (u/v) expansion, and common polyphone readings for search.
public enum PinyinConverter {
    private struct ScalarPinyinEntry: Sendable {
        let toneMark: String
        let plainU: String
        let plainV: String
        let searchReadings: [String]
    }

    private final class Cache: @unchecked Sendable {
        static let shared = Cache()
        private let lock = NSLock()
        private var entries: [UInt32: ScalarPinyinEntry] = [:]

        func entry(for scalar: Unicode.Scalar) -> ScalarPinyinEntry {
            let key = scalar.value
            if let existing = lock.withLock({ entries[key] }) {
                return existing
            }
            let built = Self.computeEntry(for: scalar)
            lock.withLock {
                entries[key] = built
            }
            return built
        }

        private static func computeEntry(for scalar: Unicode.Scalar) -> ScalarPinyinEntry {
            let raw = String(scalar)
            let latinRaw = (raw.applyingTransform(.toLatin, reverse: false) ?? raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()

            let (plainU, plainV) = Self.stripDiacriticsWithUmlaut(latinRaw)

            var readings: [String] = []
            func appendUnique(_ r: String) {
                guard !r.isEmpty, !readings.contains(r) else { return }
                readings.append(r)
            }

            appendUnique(plainU)
            if plainV != plainU {
                appendUnique(plainV)
            }
            if let extras = PinyinConverter.commonPolyphones[scalar.value] {
                for extra in extras {
                    appendUnique(extra)
                }
            }

            return ScalarPinyinEntry(
                toneMark: latinRaw,
                plainU: plainU,
                plainV: plainV,
                searchReadings: readings
            )
        }

        /// Strips tone marks while detecting Unicode COMBINING DIAERESIS (U+0308) on 'u'
        /// so every ü/ǖ/ǘ/ǚ/ǜ syllable automatically produces both standard 'u' and IME 'v' forms.
        private static func stripDiacriticsWithUmlaut(_ latin: String) -> (plainU: String, plainV: String) {
            let nfd = latin.decomposedStringWithCanonicalMapping
            var uOut = ""
            var vOut = ""
            uOut.reserveCapacity(latin.count)
            vOut.reserveCapacity(latin.count)

            let scalars = Array(nfd.unicodeScalars)
            var i = 0
            while i < scalars.count {
                let sc = scalars[i]
                if sc.properties.generalCategory == .nonspacingMark {
                    i += 1
                    continue
                }
                if sc == "u" {
                    var hasDiaeresis = false
                    var j = i + 1
                    while j < scalars.count && scalars[j].properties.generalCategory == .nonspacingMark {
                        if scalars[j].value == 0x0308 {
                            hasDiaeresis = true
                        }
                        j += 1
                    }
                    uOut.append("u")
                    vOut.append(hasDiaeresis ? "v" : "u")
                    i = j
                    continue
                }
                let ch = Character(sc)
                uOut.append(ch)
                vOut.append(ch)
                i += 1
            }

            return (uOut, vOut)
        }
    }

    /// High-frequency everyday polyphones whose secondary readings are commonly typed in Chinese search.
    private static let commonPolyphones: [UInt32: [String]] = [
        0x884C: ["xing", "hang"],        // 行 (银行/行业/行动)
        0x91CD: ["zhong", "chong"],      // 重 (重要/重庆/重新)
        0x4E50: ["le", "yue"],           // 乐 (快乐/音乐)
        0x957F: ["chang", "zhang"],      // 长 (长短/成长)
        0x8C03: ["diao", "tiao"],        // 调 (调查/调整)
        0x4F1A: ["hui", "kuai"],         // 会 (会议/会计)
        0x4F20: ["chuan", "zhuan"],      // 传 (传递/传记)
        0x85CF: ["cang", "zang"],        // 藏 (隐藏/西藏)
        0x5DEE: ["cha", "chai", "ci"],   // 差 (差异/出差)
        0x671D: ["chao", "zhao"],        // 朝 (朝向/朝阳)
        0x79F0: ["cheng", "chen"],       // 称 (名称/称职)
        0x5355: ["dan", "shan"],         // 单 (单独/姓单)
        0x5F97: ["de", "dei"],           // 得 (得到/得去)
        0x5730: ["di", "de"],            // 地 (地址/快速地)
        0x90FD: ["dou", "du"],           // 都 (都是/首都)
        0x5EA6: ["du", "duo"],           // 度 (速度/忖度)
        0x7ED9: ["gei", "ji"],           // 给 (给我/供给)
        0x8FD8: ["hai", "huan"],         // 还 (还有/归还)
        0x548C: ["he", "huo"],           // 和 (和平/和面)
        0x964D: ["jiang", "xiang"],      // 降 (降低/投降)
        0x89E3: ["jie", "xie"],          // 解 (解决/解数)
        0x89C9: ["jue", "jiao"],         // 觉 (感觉/睡觉)
        0x5361: ["ka", "qia"],           // 卡 (卡片/关卡)
        0x9732: ["lu", "lou"],           // 露 (暴露/露面)
        0x843D: ["luo", "la"],           // 落 (落下/丢三落四)
        0x79D8: ["mi", "bi"],            // 秘 (秘密/秘鲁)
        0x6A21: ["mo", "mu"],            // 模 (模式/模样)
        0x4FBF: ["bian", "pian"],        // 便 (方便/便宜)
        0x533A: ["qu", "ou"],            // 区 (区域/区姓)
        0x5708: ["quan", "juan"],        // 圈 (圆圈/猪圈)
        0x7701: ["sheng", "xing"],       // 省 (省份/反省)
        0x7387: ["lv", "lu", "shuai"],   // 率 (效率/率领)
        0x8BF4: ["shuo", "shui"],        // 说 (说明/游说)
        0x63D0: ["ti", "di"],            // 提 (提示/提防)
        0x7CFB: ["xi", "ji"],            // 系 (系统/系带)
        0x6821: ["xiao", "jiao"],        // 校 (学校/校验)
        0x8840: ["xue", "xie"],          // 血 (血液/流血)
        0x6298: ["zhe", "she"],          // 折 (折叠/折本)
        0x7740: ["zhe", "zhao", "zhuo"], // 着 (看着/着急/着手)
        0x5F39: ["dan", "tan"],          // 弹 (弹窗/弹性)
        0x53C2: ["can", "shen", "cen"],  // 参 (参数/人参)
        0x66FE: ["ceng", "zeng"],        // 曾 (曾经/姓曾)
        0x67E5: ["cha", "zha"],          // 查 (查询/查姓)
        0x76DB: ["sheng", "cheng"],      // 盛 (盛大/盛饭)
        0x5927: ["da", "dai"],           // 大 (大家/大夫)
        0x5408: ["he", "ge"],            // 合 (合并/合升)
        0x80D6: ["pang", "pan"],         // 胖
        0x70AE: ["pao", "bao"],          // 炮
        0x5C4F: ["ping", "bing"],        // 屏 (屏幕/屏息)
        0x5947: ["qi", "ji"],            // 奇 (奇怪/奇数)
        0x5F3A: ["qiang", "jiang"],      // 强 (强大/倔强)
        0x585E: ["sai", "se"],           // 塞 (阻塞/塞车)
        0x8272: ["se", "shai"],          // 色 (颜色/落色)
        0x53A6: ["sha", "xia"],          // 厦 (大厦/厦门)
        0x4EC0: ["shen", "shi"],         // 什 (什么/什锦)
        0x8BC6: ["shi", "zhi"],          // 识 (识别/博闻强识)
        0x4F3C: ["si", "shi"],           // 似 (类似/似的)
        0x6570: ["shu", "shuo"],         // 数 (数字/数见不鲜)
        0x5BBF: ["su", "xiu"],           // 宿 (宿主/星宿)
        0x6CA1: ["mei", "mo"],           // 没 (没有/淹没)
        0x524A: ["xue", "xiao"],         // 削 (削减/削皮)
        0x6076: ["e", "wu"],             // 恶 (恶意/厌恶)
        0x53F6: ["ye", "xie"],           // 叶 (叶子)
        0x62E9: ["ze", "zhai"],          // 择 (选择/择菜)
        0x624E: ["zha", "za"],           // 扎 (扎根/包扎)
        0x7C98: ["zhan", "nian"]         // 粘 (粘贴/粘性)
    ]

    /// Fast scalar check for CJK Unified Ideographs.
    @inline(__always)
    public static func isHanScalar(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (v >= 0x4E00 && v <= 0x9FFF)
            || (v >= 0x3400 && v <= 0x4DBF)
            || (v >= 0xF900 && v <= 0xFAFF)
            || (v >= 0x20000 && v <= 0x2EBEF)
    }

    /// Returns true if the text contains at least one CJK Han character.
    public static func containsChinese(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            if isHanScalar(scalar) { return true }
        }
        return false
    }

    /// Returns all normalized lowercase ASCII Pinyin readings for a single Han scalar
    /// (primary reading first, followed by 'v' umlaut variant and common polyphone readings).
    public static func readings(for scalar: Unicode.Scalar) -> [String] {
        guard isHanScalar(scalar) else { return [String(scalar).lowercased()] }
        return Cache.shared.entry(for: scalar).searchReadings
    }

    /// Converts Chinese characters in text to Pinyin while preserving non-Chinese text cleanly.
    public static func toPinyin(
        _ text: String,
        separator: String = " ",
        toneMarks: Bool = false,
        vForUmlaut: Bool = false
    ) -> String {
        guard !text.isEmpty, containsChinese(text) else { return text }

        enum PrevKind { case none, han, word, other }
        var out = ""
        out.reserveCapacity(text.count * 3)
        var prev: PrevKind = .none

        for ch in text {
            if let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1, isHanScalar(scalar) {
                let entry = Cache.shared.entry(for: scalar)
                let syllable: String
                if toneMarks {
                    syllable = entry.toneMark
                } else if vForUmlaut {
                    syllable = entry.plainV
                } else {
                    syllable = entry.plainU
                }
                if !separator.isEmpty && (prev == .han || prev == .word) {
                    out.append(separator)
                }
                out.append(syllable)
                prev = .han
            } else if ch.isASCII && (ch.isLetter || ch.isNumber) {
                if !separator.isEmpty && prev == .han {
                    out.append(separator)
                }
                out.append(ch)
                prev = .word
            } else {
                out.append(ch)
                prev = .other
            }
        }
        return out
    }

    /// Extracts lowercase Pinyin initials for Han characters while preserving ASCII alphanumeric text.
    public static func toInitials(_ text: String, separator: String = "") -> String {
        guard !text.isEmpty else { return "" }

        var parts: [String] = []
        var asciiBuf = ""

        func flushASCII() {
            if !asciiBuf.isEmpty {
                parts.append(asciiBuf)
                asciiBuf.removeAll(keepingCapacity: true)
            }
        }

        for ch in text {
            if let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1, isHanScalar(scalar) {
                flushASCII()
                let entry = Cache.shared.entry(for: scalar)
                if let first = entry.plainU.first {
                    parts.append(String(first))
                }
            } else if ch.isASCII && (ch.isLetter || ch.isNumber) {
                asciiBuf.append(ch)
            } else {
                flushASCII()
            }
        }
        flushASCII()
        return parts.joined(separator: separator)
    }
}

/// Unified Pinyin-aware text search matcher used across ListBrowser, PickMatcher, ClipboardHistoryStore,
/// OpenBTTApp search bars, and the JS runtime.
public enum TextSearchMatcher {
    /// Maximum characters indexed into the Pinyin token stream per item (raw substring search still covers full text).
    private static let maxPinyinIndexChars = 4096

    enum Token: Sendable {
        case han(char: Character, readings: [[Character]])
        case literal(Character)

        @inline(__always)
        func canStart(_ qChar: Character) -> Bool {
            switch self {
            case .literal(let c):
                return c == qChar
            case .han(let ch, let readings):
                if ch == qChar { return true }
                for r in readings where r.first == qChar { return true }
                return false
            }
        }
    }

    /// Pre-tokenized searchable text for fast repeated queries across keystrokes.
    public struct PreparedText: Sendable {
        public let rawLower: String
        public let hasChinese: Bool
        let tokens: [Token]
        let tokenRanges: [Range<String.Index>]

        public init(_ text: String) {
            let lower = text.lowercased()
            self.rawLower = lower
            let hasHan = PinyinConverter.containsChinese(lower)
            self.hasChinese = hasHan
            if hasHan {
                let built = Self.buildTokens(from: text)
                self.tokens = built.tokens
                self.tokenRanges = built.ranges
            } else {
                self.tokens = []
                self.tokenRanges = []
            }
        }

        private static func buildTokens(from original: String) -> (tokens: [Token], ranges: [Range<String.Index>]) {
            var tokens: [Token] = []
            var ranges: [Range<String.Index>] = []
            let cap = min(original.count, TextSearchMatcher.maxPinyinIndexChars)
            tokens.reserveCapacity(cap)
            ranges.reserveCapacity(cap)
            var count = 0
            var idx = original.startIndex
            while idx < original.endIndex && count < TextSearchMatcher.maxPinyinIndexChars {
                let nextIdx = original.index(after: idx)
                let ch = original[idx]
                if let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1, PinyinConverter.isHanScalar(scalar) {
                    let readingStrings = PinyinConverter.readings(for: scalar)
                    let readingChars = readingStrings.map { Array($0) }
                    tokens.append(.han(char: ch, readings: readingChars))
                    ranges.append(idx..<nextIdx)
                    count += 1
                } else if ch.isLetter || ch.isNumber {
                    let lowered = Character(String(ch).lowercased())
                    tokens.append(.literal(lowered))
                    ranges.append(idx..<nextIdx)
                    count += 1
                }
                idx = nextIdx
            }
            return (tokens, ranges)
        }
    }

    public static func matches(query: String, in text: String, allowSubsequence: Bool = false) -> Bool {
        score(query: query, in: text, allowSubsequence: allowSubsequence) > 0
    }

    public static func matches(query: String, inAny fields: [String], allowSubsequence: Bool = false) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        for field in fields where !field.isEmpty {
            if score(query: q, in: field, allowSubsequence: allowSubsequence) > 0 {
                return true
            }
        }
        if q.contains(where: \.isWhitespace) {
            let combined = fields.filter { !$0.isEmpty }.joined(separator: " ")
            if !combined.isEmpty && score(query: q, in: combined, allowSubsequence: allowSubsequence) > 0 {
                return true
            }
        }
        return false
    }

    public static func score(query: String, in text: String, allowSubsequence: Bool = true) -> Int {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 1 }
        guard !text.isEmpty else { return 0 }

        let lower = text.lowercased()
        if lower == q { return 1000 }
        if lower.hasPrefix(q) { return 600 }
        if lower.contains(q) { return 400 }

        if !PinyinConverter.containsChinese(lower) {
            return scoreNonChinese(query: q, rawLower: lower, allowSubsequence: allowSubsequence)
        }

        let prepared = PreparedText(text)
        return scorePrepared(normalizedQuery: q, in: prepared, allowSubsequence: allowSubsequence)
    }

    public static func score(query: String, in prepared: PreparedText, allowSubsequence: Bool = true) -> Int {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 1 }
        guard !prepared.rawLower.isEmpty else { return 0 }
        return scorePrepared(normalizedQuery: q, in: prepared, allowSubsequence: allowSubsequence)
    }

    /// Returns sorted, merged highlight ranges in `text` matching `query` via contiguous substring
    /// (case-insensitive, supporting multi-term queries) or Chinese Pinyin full/initials matching.
    public static func matchRanges(query: String, in text: String) -> [Range<String.Index>] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !text.isEmpty else { return [] }

        var collected: [Range<String.Index>] = []

        func collectSubstringRanges(of needle: String) -> Bool {
            guard !needle.isEmpty else { return false }
            var found = false
            var cursor = text.startIndex
            while cursor < text.endIndex,
                  let range = text.range(of: needle, options: [.caseInsensitive], range: cursor..<text.endIndex) {
                collected.append(range)
                found = true
                cursor = range.upperBound > cursor ? range.upperBound : text.index(after: cursor)
            }
            return found
        }

        let fullHit = collectSubstringRanges(of: trimmed)
        if !fullHit {
            let terms = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
            let hasChinese = PinyinConverter.containsChinese(text)
            lazy var prepared = PreparedText(text)

            if terms.count > 1 {
                for term in terms {
                    if !collectSubstringRanges(of: term),
                       hasChinese,
                       isPinyinEligible(term.lowercased()) {
                        collected.append(contentsOf: matchPinyinRanges(query: Array(term.lowercased()), in: prepared))
                    }
                }
                if collected.isEmpty && hasChinese {
                    let compact = terms.joined().lowercased()
                    if isPinyinEligible(compact) {
                        collected.append(contentsOf: matchPinyinRanges(query: Array(compact), in: prepared))
                    }
                }
            } else if let only = terms.first, hasChinese {
                let low = only.lowercased()
                if isPinyinEligible(low) {
                    collected.append(contentsOf: matchPinyinRanges(query: Array(low), in: prepared))
                }
            }
        }

        return mergeRanges(collected)
    }

    private static func mergeRanges(_ ranges: [Range<String.Index>]) -> [Range<String.Index>] {
        guard ranges.count > 1 else { return ranges }
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = [sorted[0]]
        for r in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            if r.lowerBound <= last.upperBound {
                let upper = r.upperBound > last.upperBound ? r.upperBound : last.upperBound
                merged[merged.count - 1] = last.lowerBound..<upper
            } else {
                merged.append(r)
            }
        }
        return merged
    }

    private static func matchPinyinRanges(query: [Character], in prepared: PreparedText) -> [Range<String.Index>] {
        let tokens = prepared.tokens
        guard !query.isEmpty, !tokens.isEmpty, tokens.count == prepared.tokenRanges.count else { return [] }
        let firstChar = query[0]
        var out: [Range<String.Index>] = []
        var startIdx = 0
        while startIdx < tokens.count {
            guard tokens[startIdx].canStart(firstChar) else {
                startIdx += 1
                continue
            }
            var failedStates = Set<Int>()
            if let endIdx = matchEndIndex(tokIdx: startIdx, qPos: 0, query: query, tokens: tokens, failed: &failedStates) {
                for i in startIdx..<endIdx {
                    out.append(prepared.tokenRanges[i])
                }
                startIdx = max(startIdx + 1, endIdx)
            } else {
                startIdx += 1
            }
        }
        return out
    }

    private static func matchEndIndex(
        tokIdx: Int,
        qPos: Int,
        query: [Character],
        tokens: [Token],
        failed: inout Set<Int>
    ) -> Int? {
        if qPos >= query.count { return tokIdx }
        if tokIdx >= tokens.count { return nil }
        let stateKey = (tokIdx << 16) ^ qPos
        if failed.contains(stateKey) { return nil }

        let remainingLen = query.count - qPos
        switch tokens[tokIdx] {
        case .literal(let ch):
            if query[qPos] == ch,
               let end = matchEndIndex(tokIdx: tokIdx + 1, qPos: qPos + 1, query: query, tokens: tokens, failed: &failed) {
                return end
            }
        case .han(let hanChar, let readings):
            if query[qPos] == hanChar,
               let end = matchEndIndex(tokIdx: tokIdx + 1, qPos: qPos + 1, query: query, tokens: tokens, failed: &failed) {
                return end
            }
            for r in readings {
                if remainingLen <= r.count && hasPrefix(r, query: query, qPos: qPos, len: remainingLen) {
                    return tokIdx + 1
                }
                if r.count <= remainingLen && hasPrefix(query, at: qPos, prefix: r),
                   let end = matchEndIndex(tokIdx: tokIdx + 1, qPos: qPos + r.count, query: query, tokens: tokens, failed: &failed) {
                    return end
                }
            }
            var triedInitial = false
            for r in readings where r.count > 1 {
                if r[0] == query[qPos] {
                    if triedInitial { continue }
                    triedInitial = true
                    if let end = matchEndIndex(tokIdx: tokIdx + 1, qPos: qPos + 1, query: query, tokens: tokens, failed: &failed) {
                        return end
                    }
                }
            }
        }
        failed.insert(stateKey)
        return nil
    }
    private static func scoreNonChinese(query q: String, rawLower: String, allowSubsequence: Bool) -> Int {
        let terms = q.split(whereSeparator: \.isWhitespace).map(String.init)
        if terms.count > 1 {
            if terms.allSatisfy({ rawLower.contains($0) }) {
                return 350
            }
            return 0
        }
        if allowSubsequence {
            return subsequenceScore(query: q, in: rawLower)
        }
        return 0
    }

    private static func scorePrepared(normalizedQuery q: String, in prepared: PreparedText, allowSubsequence: Bool) -> Int {
        let rawLower = prepared.rawLower
        if rawLower == q { return 1000 }
        if rawLower.hasPrefix(q) { return 600 }
        if rawLower.contains(q) { return 400 }

        let terms = q.split(whereSeparator: \.isWhitespace).map(String.init)
        if terms.count == 1 {
            let term = terms[0]
            if prepared.hasChinese && isPinyinEligible(term) {
                let pyScore = matchTokensScore(query: Array(term), in: prepared.tokens)
                if pyScore > 0 { return pyScore }
            }
            if allowSubsequence {
                return subsequenceScore(query: term, in: rawLower)
            }
            return 0
        }

        let compact = terms.joined()
        if prepared.hasChinese && isPinyinEligible(compact) {
            let compactScore = matchTokensScore(query: Array(compact), in: prepared.tokens)
            if compactScore > 0 { return compactScore }
        }

        var allRaw = true
        var bestTermScore = Int.max
        for term in terms {
            if rawLower.contains(term) {
                bestTermScore = min(bestTermScore, 350)
                continue
            }
            allRaw = false
            if prepared.hasChinese && isPinyinEligible(term) {
                let s = matchTokensScore(query: Array(term), in: prepared.tokens)
                if s > 0 {
                    bestTermScore = min(bestTermScore, s)
                    continue
                }
            }
            return 0
        }
        return allRaw ? 350 : max(160, min(bestTermScore, 240))
    }

    private static func isPinyinEligible(_ term: String) -> Bool {
        guard !term.isEmpty else { return false }
        for ch in term {
            if !(ch.isLetter || ch.isNumber) {
                return false
            }
        }
        return true
    }

    private struct TokenMatchOutcome {
        let matched: Bool
        let usedInitialShortcut: Bool
    }

    private static func matchTokensScore(query: [Character], in tokens: [Token]) -> Int {
        guard !query.isEmpty, !tokens.isEmpty else { return 0 }
        let firstChar = query[0]
        var bestScore = 0

        for startIdx in 0..<tokens.count {
            guard tokens[startIdx].canStart(firstChar) else { continue }
            var failedStates = Set<Int>()
            let outcome = matchFrom(
                tokIdx: startIdx,
                qPos: 0,
                query: query,
                tokens: tokens,
                usedShortcut: false,
                failed: &failedStates
            )
            guard outcome.matched else { continue }
            let atStart = (startIdx == 0)
            let candidateScore: Int
            if !outcome.usedInitialShortcut {
                candidateScore = atStart ? 320 : 260
            } else {
                candidateScore = atStart ? 220 : 180
            }
            if candidateScore > bestScore {
                bestScore = candidateScore
                if bestScore == 320 { return 320 }
            }
        }
        return bestScore
    }

    private static func matchFrom(
        tokIdx: Int,
        qPos: Int,
        query: [Character],
        tokens: [Token],
        usedShortcut: Bool,
        failed: inout Set<Int>
    ) -> TokenMatchOutcome {
        if qPos >= query.count {
            return TokenMatchOutcome(matched: true, usedInitialShortcut: usedShortcut)
        }
        if tokIdx >= tokens.count {
            return TokenMatchOutcome(matched: false, usedInitialShortcut: usedShortcut)
        }

        let stateKey = ((tokIdx << 16) ^ (qPos << 1) ^ (usedShortcut ? 1 : 0))
        if failed.contains(stateKey) {
            return TokenMatchOutcome(matched: false, usedInitialShortcut: usedShortcut)
        }

        let remainingLen = query.count - qPos
        switch tokens[tokIdx] {
        case .literal(let ch):
            if query[qPos] == ch {
                let res = matchFrom(
                    tokIdx: tokIdx + 1,
                    qPos: qPos + 1,
                    query: query,
                    tokens: tokens,
                    usedShortcut: usedShortcut,
                    failed: &failed
                )
                if res.matched { return res }
            }

        case .han(let hanChar, let readings):
            if query[qPos] == hanChar {
                let res = matchFrom(
                    tokIdx: tokIdx + 1,
                    qPos: qPos + 1,
                    query: query,
                    tokens: tokens,
                    usedShortcut: usedShortcut,
                    failed: &failed
                )
                if res.matched { return res }
            }

            for r in readings {
                if remainingLen <= r.count && hasPrefix(r, query: query, qPos: qPos, len: remainingLen) {
                    return TokenMatchOutcome(matched: true, usedInitialShortcut: usedShortcut)
                }
                if r.count <= remainingLen && hasPrefix(query, at: qPos, prefix: r) {
                    let res = matchFrom(
                        tokIdx: tokIdx + 1,
                        qPos: qPos + r.count,
                        query: query,
                        tokens: tokens,
                        usedShortcut: usedShortcut,
                        failed: &failed
                    )
                    if res.matched { return res }
                }
            }

            var triedInitial = false
            for r in readings where r.count > 1 {
                if r[0] == query[qPos] {
                    if triedInitial { continue }
                    triedInitial = true
                    let res = matchFrom(
                        tokIdx: tokIdx + 1,
                        qPos: qPos + 1,
                        query: query,
                        tokens: tokens,
                        usedShortcut: true,
                        failed: &failed
                    )
                    if res.matched { return res }
                }
            }
        }

        failed.insert(stateKey)
        return TokenMatchOutcome(matched: false, usedInitialShortcut: usedShortcut)
    }

    @inline(__always)
    private static func hasPrefix(_ reading: [Character], query: [Character], qPos: Int, len: Int) -> Bool {
        for i in 0..<len {
            if reading[i] != query[qPos + i] { return false }
        }
        return true
    }

    @inline(__always)
    private static func hasPrefix(_ query: [Character], at qPos: Int, prefix: [Character]) -> Bool {
        for i in 0..<prefix.count {
            if query[qPos + i] != prefix[i] { return false }
        }
        return true
    }

    private static func subsequenceScore(query: String, in candidate: String) -> Int {
        var qIdx = query.startIndex
        var consecutive = 0
        var bestRun = 0
        for ch in candidate {
            if qIdx < query.endIndex && ch == query[qIdx] {
                qIdx = query.index(after: qIdx)
                consecutive += 1
                if consecutive > bestRun { bestRun = consecutive }
            } else {
                consecutive = 0
            }
        }
        guard qIdx == query.endIndex else { return 0 }
        return 50 + bestRun * 10
    }
}
