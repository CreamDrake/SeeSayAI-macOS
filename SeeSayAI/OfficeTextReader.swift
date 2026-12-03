import Foundation
import zlib

/// Reads only bounded XML parts from an Office ZIP. Never extracts files or executes macros.
nonisolated enum OfficeTextReader {
    struct Entry { let name: String; let method: Int; let compressed: Int; let size: Int; let offset: Int }
    nonisolated static func text(data: Data, extension ext: String) throws -> String {
        let entries = try directory(data)
        var used = 0
        func xml(_ entry: Entry) throws -> Data {
            used += entry.size
            guard used <= 16 * 1024 * 1024, entry.size <= 4 * 1024 * 1024 else { throw failure("文档 XML 内容过大，请转为 PDF 或拆分文件。") }
            let result = try inflate(entry, in: data)
            if let value = String(data: result, encoding: .utf8), value.range(of: "<!DOCTYPE", options: .caseInsensitive) != nil || value.range(of: "<!ENTITY", options: .caseInsensitive) != nil {
                throw failure("文档包含暂不支持的 XML 声明。")
            }
            return result
        }
        func parse(_ entry: Entry, mode: OfficeXMLReader.Mode, shared: [String] = []) throws -> OfficeXMLReader {
            let reader = OfficeXMLReader(mode: mode, shared: shared)
            let parser = XMLParser(data: try xml(entry)); parser.shouldResolveExternalEntities = false; parser.delegate = reader
            guard parser.parse(), !reader.exceeded else { throw failure("文档内容无法读取或超出解析限制。") }
            return reader
        }
        switch ext {
        case "docx", "docm", "dotx", "dotm":
            guard let entry = entries.first(where: { $0.name == "word/document.xml" }) else { throw failure("未找到 Word 正文。") }
            return try parse(entry, mode: .text).output
        case "pptx", "pptm", "ppsx":
            let slides = entries.filter { $0.name.range(of: #"^ppt/slides/slide[0-9]+\.xml$"#, options: .regularExpression) != nil }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            guard !slides.isEmpty else { throw failure("未找到幻灯片正文。") }
            var result = "提取幻灯片文字；不包含图表、嵌入对象或演讲者备注。\n"
            for (index, entry) in slides.prefix(30).enumerated() { result += "\n幻灯片 \(index + 1)\n" + (try parse(entry, mode: .text).output) }
            if slides.count > 30 { result += "\n仅提取前 30 张幻灯片。" }
            return result
        case "xlsx", "xlsm", "xltx":
            var shared: [String] = []
            if let entry = entries.first(where: { $0.name == "xl/sharedStrings.xml" }) { shared = try parse(entry, mode: .sharedStrings).strings }
            let sheets = entries.filter { $0.name.range(of: #"^xl/worksheets/sheet[0-9]+\.xml$"#, options: .regularExpression) != nil }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            guard !sheets.isEmpty else { throw failure("未找到工作表数据。") }
            var result = "提取工作表单元格（不重新计算公式，不包含图表、隐藏状态或格式）；工作表以 XML 编号标识，非原始标签名。\n"
            for entry in sheets.prefix(8) { result += "\n\(entry.name)\n" + (try parse(entry, mode: .sheet, shared: shared).output) }
            if sheets.count > 8 { result += "\n仅提取前 8 个工作表。" }
            return result
        default: throw failure("该 Office 格式暂不能读取，请转为 PDF、DOCX、XLSX 或 PPTX。")
        }
    }
    private nonisolated static func failure(_ message: String) -> AIError { .context(message) }
    private nonisolated static func u16(_ data: Data, _ at: Int) throws -> Int {
        guard at >= 0, at <= data.count - 2 else { throw failure("文档归档损坏。") }
        return Int(data[at]) | Int(data[at + 1]) << 8
    }
    private nonisolated static func u32(_ data: Data, _ at: Int) throws -> Int {
        guard at >= 0, at <= data.count - 4 else { throw failure("文档归档损坏。") }
        return try u16(data, at) | u16(data, at + 2) << 16
    }
    private nonisolated static func directory(_ data: Data) throws -> [Entry] {
        guard data.count >= 22 else { throw failure("Office 文件不是有效归档。") }
        var end: Int?
        for at in stride(from: data.count - 22, through: max(0, data.count - 65_557), by: -1) {
            if try u32(data, at) == 0x06054b50, try at + 22 + u16(data, at + 20) == data.count { end = at; break }
        }
        guard let end, try u16(data, end + 4) == 0, try u16(data, end + 6) == 0 else { throw failure("暂不支持分卷或 ZIP64 文档。") }
        let count = try u16(data, end + 10), centralSize = try u32(data, end + 12)
        var at = try u32(data, end + 16)
        guard count > 0, count <= 4096, at <= end, centralSize <= end - at else { throw failure("文档归档项目过多或损坏。") }
        var entries: [Entry] = []
        for _ in 0..<count {
            guard try u32(data, at) == 0x02014b50 else { throw failure("文档目录损坏。") }
            let flags = try u16(data, at + 8), nameLength = try u16(data, at + 28), extra = try u16(data, at + 30), comment = try u16(data, at + 32)
            let finish = at + 46 + nameLength + extra + comment
            guard finish <= end, flags & 1 == 0 else { throw failure("文档已加密或目录损坏，请提供未加密副本。") }
            let name = String(data: data.subdata(in: at + 46..<at + 46 + nameLength), encoding: .utf8) ?? ""
            entries.append(Entry(name: name, method: try u16(data, at + 10), compressed: try u32(data, at + 20), size: try u32(data, at + 24), offset: try u32(data, at + 42)))
            at = finish
        }
        return entries
    }
    private nonisolated static func inflate(_ entry: Entry, in data: Data) throws -> Data {
        guard entry.offset <= data.count - 30, try u32(data, entry.offset) == 0x04034b50 else { throw failure("文档数据损坏。") }
        let start = try entry.offset + 30 + u16(data, entry.offset + 26) + u16(data, entry.offset + 28)
        guard start <= data.count, entry.compressed <= data.count - start, entry.size >= 0 else { throw failure("文档数据长度无效。") }
        let input = data.subdata(in: start..<start + entry.compressed)
        if entry.method == 0 {
            guard input.count == entry.size else { throw failure("文档数据长度不匹配。") }
            return input
        }
        guard entry.method == 8 else { throw failure("暂不支持此文档的压缩方法。") }
        let capacity = max(1,entry.size)
        var output = Data(count: capacity), stream = z_stream()
        let initialized = inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initialized == Z_OK else { throw failure("无法解压文档内容。") }
        defer { inflateEnd(&stream) }
        let status: Int32 = output.withUnsafeMutableBytes { destination in
            input.withUnsafeBytes { source in
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(input.count)
                stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(capacity)
                return zlib.inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.total_out == entry.size else { throw failure("文档解压失败或大小不匹配。") }
        output.count = entry.size
        return output
    }
}

private nonisolated final class OfficeXMLReader: NSObject, XMLParserDelegate {
    enum Mode { case text, sharedStrings, sheet }
    let mode: Mode, shared: [String]
    var output = "", strings: [String] = [], exceeded = false
    private var textDepth = 0, current = "", cell = "", cellType = "", value = "", formula = "", readValue = false, readFormula = false
    init(mode: Mode, shared: [String]) { self.mode = mode; self.shared = shared }
    private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String]) {
        let name = local(elementName)
        if name == "t" { textDepth += 1 }
        if mode == .sharedStrings && name == "si" { current = "" }
        if mode == .sheet {
            if name == "c" { cell = attributes["r"] ?? "?"; cellType = attributes["t"] ?? ""; value = ""; formula = ""; current = "" }
            if name == "v" { readValue = true }; if name == "f" { readFormula = true }
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if textDepth > 0 {
            if mode == .text { output += string } else { current += string }
        }
        if readValue { value += string }; if readFormula { formula += string }
        if output.utf8.count + current.utf8.count + value.utf8.count + formula.utf8.count > 200_000 { exceeded = true; parser.abortParsing() }
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = local(elementName)
        if name == "t" { textDepth = max(0,textDepth - 1) }
        if mode == .text && ["p", "tr", "br"].contains(name) { output += "\n" }
        if mode == .sharedStrings && name == "si" { strings.append(current) }
        if mode == .sheet {
            if name == "v" { readValue = false }; if name == "f" { readFormula = false }
            if name == "c" {
                let text: String
                if cellType == "s", let index = Int(value), shared.indices.contains(index) { text = shared[index] }
                else if cellType == "inlineStr" { text = current }
                else { text = value }
                output += cell + ": " + text + (formula.isEmpty ? "" : " [公式: " + formula + "]") + " | "
            }
            if name == "row" { output += "\n" }
        }
        if output.utf8.count > 200_000 || strings.count > 50_000 { exceeded = true; parser.abortParsing() }
    }
}
