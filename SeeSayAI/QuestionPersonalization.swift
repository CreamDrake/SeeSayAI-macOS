import Foundation

nonisolated enum QuestionIntent: String, Codable, CaseIterable, Sendable {
    case summary, explain, translate, extract, compare, risks, fix, rewrite, actions
    var title: String {
        switch self { case .summary:return "总结要点"; case .explain:return "解释内容"; case .translate:return "双语翻译"
        case .extract:return "提取信息"; case .compare:return "比较差异"; case .risks:return "检查风险"
        case .fix:return "修正问题"; case .rewrite:return "改写优化"; case .actions:return "整理待办" }
    }
    static func detect(_ text: String) -> Self? {
        let text=(text.components(separatedBy:"我的追问：").last ?? text).lowercased()
        let rules: [(Self,[String])] = [(.translate,["翻译","中英","translate"]),(.fix,["修正","报错","修复","debug","bug"]),(.compare,["对比","比较","差异"]),(.risks,["风险","漏洞","安全"]),(.extract,["提取","数据","日期","金额"]),(.rewrite,["改写","润色","优化表达"]),(.actions,["待办","行动","计划","下一步"]),(.summary,["总结","概括","要点","摘要"]),(.explain,["解释","为什么","原理","什么意思"])]
        return rules.first { $0.1.contains(where:text.contains) }?.0
    }
}

/// Stores task-category counts, never private excerpts, filenames, or credentials.
@MainActor final class QuestionPersonalization {
    static let shared=QuestionPersonalization()
    private let defaults: UserDefaults
    private let key="SeeSayAI.LocalQuestionHabits.v1"
    private var counts: [String:[String:Int]]
    init(defaults: UserDefaults = .standard) {
        self.defaults=defaults
        counts=defaults.data(forKey:key).flatMap { try? JSONDecoder().decode([String:[String:Int]].self,from:$0) } ?? [:]
    }
    func record(question: String, families: [AttachmentFileType.Family]) {
        guard let intent=QuestionIntent.detect(question) else { return }
        for family in Set(families.map(\.rawValue)+["all"]) {
            var values=counts[family] ?? [:]
            if values.values.reduce(0,+)>200 { values=values.mapValues { $0/2 } }
            values[intent.rawValue,default:0]+=1;counts[family]=values
        }
        if let data=try? JSONEncoder().encode(counts) { defaults.set(data,forKey:key) }
    }
    func preferred(families: [AttachmentFileType.Family]) -> [QuestionIntent] {
        let snapshot=counts
        return QuestionIntent.allCases.sorted { a,b in
            func score(_ intent: QuestionIntent) -> Int {
                families.reduce(0) { $0+(snapshot[$1.rawValue]?[intent.rawValue] ?? 0)*4 }+(snapshot["all"]?[intent.rawValue] ?? 0)
            }
            return score(a)==score(b) ? QuestionIntent.allCases.firstIndex(of:a)! < QuestionIntent.allCases.firstIndex(of:b)! : score(a)>score(b)
        }.filter { intent in (counts["all"]?[intent.rawValue] ?? 0)>0 }
    }
    func clear() { counts=[:];defaults.removeObject(forKey:key) }
}

nonisolated enum CommonFileQuestions {
    static func defaults(for family: AttachmentFileType.Family) -> [(QuestionIntent,String)] {
        switch family {
        case .image,.vector:return [(.explain,"这张图讲了什么？"),(.extract,"提取图中的文字"),(.translate,"翻译图中文字")]
        case .code,.script,.configuration,.json,.xml,.yaml,.notebook:return [(.fix,"检查并修正问题"),(.explain,"解释这段代码"),(.rewrite,"有哪些优化建议？")]
        case .spreadsheet,.database,.scientific:return [(.summary,"总结数据趋势"),(.extract,"找出异常数据"),(.compare,"比较关键指标")]
        case .audio,.video:return [(.summary,"如何提取内容摘要？"),(.extract,"如何转成文字？"),(.actions,"如何整理其中的待办？")]
        case .archive,.diskImage:return [(.explain,"如何查看文件内容？"),(.risks,"解压前要注意什么？"),(.extract,"如何整理这些文件？")]
        case .certificate,.key:return [(.explain,"这种文件有什么用？"),(.risks,"如何安全使用？"),(.extract,"如何查看有效期？")]
        case .design,.cad,.model3D,.font:return [(.explain,"如何预览此类文件？"),(.compare,"适合导出哪些格式？"),(.rewrite,"如何优化展示效果？")]
        case .email,.calendar,.contact:return [(.summary,"总结重要事项"),(.actions,"整理后续待办"),(.extract,"提取关键时间")]
        case .executable:return [(.explain,"如何查看程序信息？"),(.risks,"安装前检查什么？"),(.explain,"系统是否兼容？")]
        case .unknown:return [(.explain,"这类文件怎么打开？"),(.extract,"如何转换文件格式？"),(.risks,"使用时注意什么？")]
        default:return [(.summary,"总结核心要点"),(.extract,"提取关键信息"),(.translate,"翻译并保留原意")]
        }
    }
    static func questions(families: [AttachmentFileType.Family], preferred: [QuestionIntent]) -> [String] {
        let unique=Array(Set(families)).sorted { $0.rawValue < $1.rawValue }
        guard let first=unique.first else { return [] }
        let common=unique.flatMap { defaults(for:$0) }
        var candidates=common
        // Add habits only where the current format can meaningfully support that task.
        let readable: Set<AttachmentFileType.Family>=[.pdf,.word,.spreadsheet,.presentation,.text,.markdown,.richText,.ebook,.image,.code,.script,.json,.xml,.yaml,.configuration,.notebook]
        if readable.contains(first) {
            let extra: [(QuestionIntent,String)] = [(.summary,"总结核心要点"),(.explain,"解释关键内容"),(.translate,"翻译并保留原意"),(.compare,"比较内容差异"),(.risks,"有哪些需要注意的风险？"),(.actions,"整理后续行动")]
            candidates += extra.filter { preferred.contains($0.0) }
        }
        var result: [String]=[]
        for intent in preferred {
            if let value=candidates.first(where:{$0.0==intent})?.1, !result.contains(value) { result.append(value) }
            if result.count==2 { break }
        }
        if unique.count>1 && readable.contains(first) { result.append("综合这些资料的要点") }
        for (_,value) in candidates where !result.contains(value) { result.append(value) }
        return Array(result.prefix(3))
    }
}

nonisolated enum IdleSleepPolicy {
    static let key="SeeSayAI.idleSleepSeconds"
    static func normalize(_ seconds: Double) -> Double { seconds.isFinite ? min(7200,max(0,seconds.rounded())) : 45 }
    static func delay(timeout: Double, idleFor: Double, busy: Bool) -> Double? {
        let timeout=normalize(timeout)
        guard timeout>0,!busy else { return nil }
        return max(0,timeout-max(0,idleFor))
    }
}
