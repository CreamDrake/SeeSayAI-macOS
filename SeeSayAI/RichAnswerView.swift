// SEESAY_MESSAGE_UX_V056
// SEESAY_TOOL_TABLE_V052
// SEESAY_TOOL_LOOP_V05
// SEESAY_RESUMABLE_STREAM_V04
import AppKit
import SwiftUI

nonisolated struct AnswerBlock: Equatable {
    enum Kind: Equatable { case heading(Int), paragraph, list, quote, code(String), table, rule }
    let kind: Kind
    let text: String
}
nonisolated enum AnswerMarkdown {
    static func blocks(_ raw: String) -> [AnswerBlock] {
        let lines=raw.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n")
        var output:[AnswerBlock]=[],paragraph:[String]=[],code:[String]=[],fence:String?,language="",index=0
        func flush() { if !paragraph.isEmpty { output.append(.init(kind:.paragraph,text:paragraph.joined(separator:"\n")));paragraph=[] } }
        while index<lines.count {
            let line=lines[index],trimmed=line.trimmingCharacters(in:.whitespaces)
            if let active=fence {
                if trimmed.hasPrefix(active) { output.append(.init(kind:.code(language),text:code.joined(separator:"\n")));code=[];fence=nil }
                else { code.append(line) }
                index+=1;continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flush();fence=String(trimmed.prefix(3));language=String(trimmed.dropFirst(3)).trimmingCharacters(in:.whitespaces);index+=1;continue
            }
            if trimmed.isEmpty { flush();index+=1;continue }
            if let range=trimmed.range(of:#"^#{1,6}\s+"#,options:.regularExpression) {
                flush();let level=trimmed[range].filter{$0=="#"}.count
                let text=String(trimmed[range.upperBound...]).replacingOccurrences(of:#"\s+#+\s*$"#,with:"",options:.regularExpression)
                output.append(.init(kind:.heading(level),text:text));index+=1;continue
            }
            if index+1<lines.count, lines[index+1].trimmingCharacters(in:.whitespaces).range(of:#"^(={3,}|-{3,})$"#,options:.regularExpression) != nil {
                flush();output.append(.init(kind:.heading(lines[index+1].contains("=") ? 1:2),text:trimmed));index+=2;continue
            }
            if trimmed.range(of:#"^([-*_])(?:\s*\1){2,}$"#,options:.regularExpression) != nil { flush();output.append(.init(kind:.rule,text:""));index+=1;continue }
            if trimmed.hasPrefix(">") { flush();output.append(.init(kind:.quote,text:String(trimmed.dropFirst()).trimmingCharacters(in:.whitespaces)));index+=1;continue }
            if let range=trimmed.range(of:#"^(?:[-+*]|[0-9]+[.)])\s+"#,options:.regularExpression) {
                flush();let marker=String(trimmed[range]).trimmingCharacters(in:.whitespaces)
                let prefix=marker.first?.isNumber == true ? marker+"  " : "•  "
                var body=String(trimmed[range.upperBound...]);body=body.replacingOccurrences(of:#"^\[ \]\s*"#,with:"☐ ",options:.regularExpression).replacingOccurrences(of:#"^\[[xX]\]\s*"#,with:"☑ ",options:.regularExpression)
                output.append(.init(kind:.list,text:prefix+body));index+=1;continue
            }
            if trimmed.contains("|"),index+1<lines.count, lines[index+1].range(of:#"^\s*\|?\s*:?-{3,}:?\s*\|"#,options:.regularExpression) != nil {
                flush();var rows=[trimmed];index+=2
                while index<lines.count,lines[index].contains("|"),!lines[index].trimmingCharacters(in:.whitespaces).isEmpty { rows.append(lines[index]);index+=1 }
                let clean=rows.map { row in row.trimmingCharacters(in:CharacterSet(charactersIn:" | ")).components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespaces)}.joined(separator:"   │   ") }
                output.append(.init(kind:.table,text:clean.joined(separator:"\n")));continue
            }
            paragraph.append(line);index+=1
        }
        flush();if fence != nil { output.append(.init(kind:.code(language),text:code.joined(separator:"\n"))) }
        return output
    }
    @MainActor static func attributed(_ text: String,night: Bool) -> NSAttributedString {
        let result=NSMutableAttributedString(string:"")
        let ink=night ? SeeSayTheme.nightInk : SeeSayTheme.mintInk
        for block in blocks(text) {
            let style=NSMutableParagraphStyle();style.lineSpacing=2;style.paragraphSpacing=1;style.lineBreakMode = .byWordWrapping
            var size:CGFloat=15,weight:NSFont.Weight = .regular,mono=false
            switch block.kind {
            case .heading(let level):size=level==1 ? 23:level==2 ? 20:17;weight = .semibold;style.paragraphSpacingBefore=1;style.headerLevel=level
            case .code:mono=true;size=13;style.headIndent=12;style.firstLineHeadIndent=12;style.paragraphSpacingBefore=0;style.paragraphSpacing=0
            case .table:mono=true;size=13
            case .quote:style.headIndent=14;style.firstLineHeadIndent=14
            case .list:style.headIndent=20
            case .rule:result.append(NSAttributedString(string:"\n",attributes:[.font:NSFont.systemFont(ofSize:6)]));continue
            case .paragraph:break
            }
            let baseFont=mono ? NSFont.monospacedSystemFont(ofSize:size,weight:weight):NSFont.systemFont(ofSize:size,weight:weight)
            let parsed:AttributedString?
            if case .code=block.kind { parsed=nil } else { parsed=try? AttributedString(markdown:block.text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) }
            let part=NSMutableAttributedString(string:"")
            if let parsed {
                for run in parsed.runs {
                    let value=String(parsed[run.range].characters),intent=run.inlinePresentationIntent
                    var font=baseFont
                    if intent?.contains(.code)==true { font=NSFont.monospacedSystemFont(ofSize:max(12,size-1),weight:.medium) }
                    else if intent?.contains(.stronglyEmphasized)==true { font=NSFont.systemFont(ofSize:size,weight:.semibold) }
                    if intent?.contains(.emphasized)==true { font=NSFontManager.shared.convert(font,toHaveTrait:.italicFontMask) }
                    var attributes:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:ink,.paragraphStyle:style]
                    if intent?.contains(.strikethrough)==true { attributes[.strikethroughStyle]=NSUnderlineStyle.single.rawValue }
                    if let url=run.link,["https","http"].contains(url.scheme?.lowercased() ?? "") { attributes[.link]=url;attributes[.underlineStyle]=NSUnderlineStyle.single.rawValue }
                    part.append(NSAttributedString(string:value,attributes:attributes))
                }
            } else { part.append(NSAttributedString(string:block.text,attributes:[.font:baseFont,.foregroundColor:ink,.paragraphStyle:style])) }
            if case .code=block.kind { part.addAttribute(.backgroundColor,value:(night ? SeeSayTheme.nightBase:NSColor.white).withAlphaComponent(0.55),range:NSRange(location:0,length:part.length)) }
            result.append(part);result.append(NSAttributedString(string:"\n",attributes:[.font:baseFont,.paragraphStyle:style]))
        }
        return result
    }
}

// SEESAY_FLOW25_STABILITY_01: render Markdown pipe tables as real adaptive cells.
// Non-table Markdown continues through the accepted AppKit rich text surface.
private enum VisibleAnswerPart {
    case prose(String)
    case table([[String]])
}

private enum AnswerTableSplitting {
    static func cells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
    static func isDivider(_ line: String, columns: Int) -> Bool {
        let parts = cells(line)
        guard parts.count == columns && columns > 1 else { return false }
        return parts.allSatisfy { cell in
            let c = cell.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
            return c.isEmpty && cell.filter { $0 == "-" }.count >= 3
        }
    }
    static func parse(_ text: String) -> [VisibleAnswerPart] {
        let lines=text.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n")
        var i=0, start=0, inFence=false
        var output:[VisibleAnswerPart]=[]
        while i+1<lines.count {
            let t=lines[i].trimmingCharacters(in:.whitespaces)
            if t.hasPrefix("```") || t.hasPrefix("~~~") { inFence.toggle();i+=1;continue }
            let header=cells(lines[i])
            if !inFence && lines[i].contains("|") && isDivider(lines[i+1], columns:header.count) {
                if start<i { output.append(.prose(lines[start..<i].joined(separator:"\n"))) }
                var rows=[header];i+=2
                while i<lines.count && lines[i].contains("|") && !lines[i].trimmingCharacters(in:.whitespaces).isEmpty {
                    let row=cells(lines[i])
                    if row.count == header.count { rows.append(row);i+=1 } else { break }
                }
                output.append(.table(rows));start=i
            } else { i+=1 }
        }
        if start<lines.count { output.append(.prose(lines[start...].joined(separator:"\n"))) }
        return output
    }
}

// SEESAY_TOOL_TABLE_V052: macOS-native persistent scrollbar + selectable table cells.
// The horizontal scroller belongs only to the table, not the conversation body.
private struct SelectableTableDocument: View {
    let rows: [[String]]
    let heights: [CGFloat]
    let cellWidth: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(rows[row].indices, id: \.self) { col in
                        Text(.init(rows[row][col]))
                            .textSelection(.enabled)
                            .font(.system(size: 12, weight: row == 0 ? .semibold : .regular))
                            .frame(width: cellWidth - 18,
                                   height: max(19, heights[row] - 14), alignment: .topLeading)
                            .padding(.horizontal, 9).padding(.vertical, 7)
                            .overlay(alignment: .trailing) {
                                Rectangle().fill(SeeSayTheme.edge).frame(width: 0.5)
                            }
                    }
                }
                .background(row == 0 ? SeeSayTheme.well.opacity(0.95) :
                    SeeSayTheme.well.opacity(row.isMultiple(of: 2) ? 0.22 : 0.48))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(SeeSayTheme.edge).frame(height: 0.5)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(SeeSayTheme.edge, lineWidth: 0.8))
    }
}

private struct SelectableAnswerTableScroll: NSViewRepresentable {
    let rows: [[String]]
    private let cellWidth: CGFloat = 178

    class Coordinator {
        var previousRows: [[String]] = []
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    // Determine row height from actual text rather than forcing infinite-height cells.
    private func rowHeights() -> [CGFloat] {
        rows.enumerated().map { row, cells in
            let font = NSFont.systemFont(ofSize: 12, weight: row == 0 ? .semibold : .regular)
            let highest = cells.map { cell -> CGFloat in
                let bounds = (cell as NSString).boundingRect(
                    with: CGSize(width: cellWidth - 22, height: 10000),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: font])
                return ceil(bounds.height)
            }.max() ?? 19
            return max(36, highest + 23)
        }
    }

    private func contentSize() -> CGSize {
        let count = rows.first?.count ?? 1
        return CGSize(width: CGFloat(count) * cellWidth,
                      height: max(36, rowHeights().reduce(0, +)))
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(frame: .zero)
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = false
        scroll.scrollerStyle = .legacy // visible track even with overlay-scrollbar macOS settings
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .none
        let size = contentSize()
        let hosting = NSHostingView(rootView: SelectableTableDocument(
            rows: rows, heights: rowHeights(), cellWidth: cellWidth))
        hosting.frame = CGRect(origin: .zero, size: size)
        scroll.documentView = hosting
        context.coordinator.previousRows = rows
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let hosting = scroll.documentView as? NSHostingView<SelectableTableDocument> else { return }
        if context.coordinator.previousRows != rows {
            let oldX = scroll.contentView.bounds.origin.x
            hosting.rootView = SelectableTableDocument(rows: rows,
                heights: rowHeights(), cellWidth: cellWidth)
            hosting.frame = CGRect(origin: .zero, size: contentSize())
            context.coordinator.previousRows = rows
            scroll.contentView.scroll(to: CGPoint(x: min(oldX, max(0, hosting.frame.width - scroll.contentSize.width)), y: 0))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView,
                      context: Context) -> CGSize? {
        let width = max(180, proposal.width ?? 600)
        let height = contentSize().height + 19 // reserve a separate scrollbar track
        return CGSize(width: width, height: height)
    }
}

private struct AnswerGridTable: View {
    let rows: [[String]]
    var body: some View {
        SelectableAnswerTableScroll(rows: rows)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("回答表格：支持选择单元格文字和独立横向滚动")
    }
}


// SEESAY_PERFORMANCE_LOCAL_SELECTION_03: split at blank lines except inside code fences.
// Existing complete paragraphs keep their own NSTextView and layout across updates.
private enum StreamingAnswerPieces {
    static func parse(_ text: String) -> [VisibleAnswerPart] {
        var result: [VisibleAnswerPart] = []
        for part in AnswerTableSplitting.parse(text) {
            switch part {
            case .table(let rows): result.append(.table(rows))
            case .prose(let raw):
                var fragment: [String] = []
                var fenced = false
                func flush() {
                    if !fragment.isEmpty {
                        let value = fragment.joined(separator: "\n")
                        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            result.append(.prose(value))
                        }
                        fragment.removeAll(keepingCapacity: true)
                    }
                }
                for line in raw.components(separatedBy: "\n") {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if !fenced && trimmed.isEmpty { flush(); continue }
                    fragment.append(line)
                    if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { fenced.toggle() }
                }
                flush()
            }
        }
        return result
    }
}

// SEESAY_MESSAGE_UX_V056: keep table cells stable, split compact paragraphs,
// and render fenced code separately with copy and basic built-in syntax colors.
private enum RenderedAnswerPart {
    case prose(String)
    case table([[String]])
    case code(language: String, body: String)
}

private enum AnswerRenderSegments {
    static func parse(_ source: String) -> [RenderedAnswerPart] {
        var parts: [RenderedAnswerPart] = []
        for item in AnswerTableSplitting.parse(source) {
            switch item {
            case .table(let rows):
                parts.append(.table(rows))
            case .prose(let text):
                var prose: [String] = []
                var code: [String] = []
                var fence: String? = nil
                var language = ""
                func flushProse() {
                    let value = prose.joined(separator: "\n")
                    if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        parts.append(.prose(value))
                    }
                    prose.removeAll(keepingCapacity: true)
                }
                func flushCode() {
                    parts.append(.code(language: language, body: code.joined(separator: "\n")))
                    code.removeAll(keepingCapacity: true)
                }
                for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if let active = fence {
                        if trimmed.hasPrefix(active) { flushCode(); fence = nil; language = "" }
                        else { code.append(line) }
                        continue
                    }
                    if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                        flushProse()
                        fence = String(trimmed.prefix(3))
                        language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                        continue
                    }
                    if trimmed.isEmpty { flushProse(); continue }
                    if trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) != nil {
                        flushProse()
                        parts.append(.prose(trimmed))
                        continue
                    }
                    prose.append(line)
                }
                if fence != nil { flushCode() }
                flushProse()
            }
        }
        return parts
    }
}

private enum SeeSayCodeHighlight {
    @MainActor static func highlighted(_ code: String, language: String, night: Bool) -> Text {
        let lang = language.lowercased()
        let keywordColor = night ? NSColor(srgbRed:0.71,green:0.71,blue:1,alpha:1) : NSColor(srgbRed:0.32,green:0.27,blue:0.69,alpha:1)
        let stringColor = night ? NSColor(srgbRed:0.99,green:0.77,blue:0.51,alpha:1) : NSColor(srgbRed:0.59,green:0.34,blue:0.12,alpha:1)
        let commentColor = night ? NSColor(srgbRed:0.55,green:0.75,blue:0.67,alpha:1) : NSColor(srgbRed:0.29,green:0.51,blue:0.42,alpha:1)
        let numberColor = night ? NSColor(srgbRed:0.72,green:0.83,blue:1,alpha:1) : NSColor(srgbRed:0.13,green:0.43,blue:0.68,alpha:1)
        let ink = night ? SeeSayTheme.nightInk : SeeSayTheme.mintInk
        let keywords: String
        switch lang {
        case "python", "py":
            keywords = "def|class|return|if|elif|else|for|while|in|not|and|or|import|from|as|try|except|finally|with|yield|async|await|lambda|pass|raise|True|False|None|self"
        case "json": keywords = "true|false|null"
        case "javascript", "js", "typescript", "ts":
            keywords = "const|let|var|function|return|async|await|import|export|default|class|new|if|else|for|while|try|catch|throw|true|false|null|undefined|interface|type"
        case "bash", "shell", "sh", "zsh":
            keywords = "if|then|else|fi|for|do|done|case|esac|while|function|export|return|local"
        default:
            keywords = "import|struct|class|enum|protocol|extension|func|let|var|return|if|else|guard|throw|throws|try|await|async|public|private|fileprivate|internal|static|mutating|where|in|for|while|switch|case|default|nil|true|false|self|super|some|any"
        }
        let comment = ["python", "py", "bash", "shell", "sh", "zsh"].contains(lang)
            ? #"#[^\n]*"# : #"//[^\n]*|/\*[\s\S]*?\*/"#
        let quoted = #"\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'"#
        let pattern = "(?m)(" + comment + ")|(" + quoted + ")|(\\b(?:" + keywords + ")\\b)|(\\b\\d+(?:\\.\\d+)?\\b)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return Text(code).foregroundColor(Color(nsColor: ink))
        }
        let ns = code as NSString
        let matches = regex.matches(in: code, range: NSRange(location:0,length:ns.length))
        // A huge generated code block should not spend time constructing hundreds of Text runs.
        if matches.count > 600 { return Text(code).foregroundColor(Color(nsColor: ink)) }
        var result = Text("")
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                result = result + Text(ns.substring(with:NSRange(location:cursor,length:match.range.location-cursor)))
                    .foregroundColor(Color(nsColor:ink))
            }
            let color: NSColor
            if match.range(at:1).location != NSNotFound { color = commentColor }
            else if match.range(at:2).location != NSNotFound { color = stringColor }
            else if match.range(at:3).location != NSNotFound { color = keywordColor }
            else { color = numberColor }
            result = result + Text(ns.substring(with:match.range)).foregroundColor(Color(nsColor:color))
            cursor = NSMaxRange(match.range)
        }
        if cursor < ns.length {
            result = result + Text(ns.substring(from:cursor)).foregroundColor(Color(nsColor:ink))
        }
        return result
    }
}

private struct AnswerCodePanel: View {
    let language: String
    let code: String
    let selectable: Bool
    @Environment(\.colorScheme) private var scheme
    private var caption: String { language.isEmpty ? "代码" : language.uppercased() }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                Text(caption).font(.system(size: 10, weight: .semibold))
                Spacer(minLength: 6)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                } label: {
                    Label("复制代码", systemImage: "doc.on.doc")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(AuroraPressStyle())
                .accessibilityLabel("复制代码块")
            }
            .foregroundStyle(SeeSayTheme.accent)
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider().overlay(SeeSayTheme.edge)
            ScrollView(.horizontal, showsIndicators: true) {
                let highlighted = SeeSayCodeHighlight.highlighted(code, language: language, night: scheme == .dark)
                if selectable {
                    highlighted.font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: true)
                        .padding(12)
                } else {
                    highlighted.font(.system(size: 12, design: .monospaced)).fixedSize(horizontal: true, vertical: true)
                        .padding(12)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(SeeSayTheme.well.opacity(0.40), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(SeeSayTheme.edge, lineWidth: 0.9))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("代码块：" + caption)
    }
}

struct RichAnswerView: View {
    let text: String
    var selectable = true
    var onExplain: ((String) -> Void)? = nil
    var onFollowUp: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(AnswerRenderSegments.parse(text).enumerated()), id: \.offset) { entry in
                switch entry.element {
                case .prose(let prose):
                    AnswerTextSurface(text: prose, selectable: selectable,
                        onSelection: { _ in }, onExplain: onExplain, onFollowUp: onFollowUp)
                case .code(let language, let body):
                    AnswerCodePanel(language: language, code: body, selectable: selectable)
                case .table(let rows):
                    AnswerGridTable(rows: rows)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AnswerTextSurface: NSViewRepresentable {
    let text: String
    let selectable: Bool
    var onSelection:(String)->Void
    var onExplain:((String)->Void)?
    var onFollowUp:(String)->Void
    @Environment(\.colorScheme) private var scheme
    func makeNSView(context:Context) -> AnswerTextView {
        let view=AnswerTextView(frame:.zero)
        view.isEditable=false;view.isRichText=true;view.drawsBackground=false
        view.textContainerInset = .zero;view.textContainer?.lineFragmentPadding=0
        view.isVerticallyResizable=true;view.isHorizontallyResizable=false
        view.textContainer?.widthTracksTextView=false;view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        view.delegate=view
        view.setAccessibilityLabel("回答内容，可选中局部文字追问")
        return view
    }
    func updateNSView(_ view:AnswerTextView,context:Context) {
        view.onSelection=onSelection;view.onFollowUp=onFollowUp;view.onExplain=onExplain;view.isSelectable=selectable
        let night=scheme == .dark
        if view.lastText != text || view.lastNight != night {
            view.suppressSelection=true;view.dismissSelectionActions()
            let range=view.selectedRange();view.lastText=text;view.lastNight=night
            view.textStorage?.setAttributedString(AnswerMarkdown.attributed(text,night:night))
            if NSMaxRange(range)<=view.string.utf16.count { view.setSelectedRange(range) }
            view.suppressSelection=false
            view.invalidateIntrinsicContentSize()
        }
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:AnswerTextView,context:Context) -> CGSize? {
        let width=max(100,proposal.width ?? 600)
        guard let container = nsView.textContainer else { return CGSize(width: width, height: 24) }
        // Width is driven solely by SwiftUI's proposal, not the previous NSTextView frame.
        container.widthTracksTextView = false
        container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        nsView.layoutManager?.ensureLayout(for: container)
        let used = nsView.layoutManager?.usedRect(for: container).height ?? 20
        let extra = nsView.textContainerInset.height * 2
        return CGSize(width: width, height: max(24, ceil(used + extra + 4)))
    }
    final class AnswerTextView:NSTextView,NSTextViewDelegate {
        var lastText="",lastNight=false,suppressSelection=false
        var onSelection:((String)->Void)?,onFollowUp:((String)->Void)?,onExplain:((String)->Void)?
        private var selectionTask:Task<Void,Never>?
        private var actions:NSPopover?
        private var shownRange=NSRange(location:NSNotFound,length:0)
        private var excerpt:String {
            let r=selectedRange();guard r.length>0,NSMaxRange(r)<=string.utf16.count else { return "" }
            return String((string as NSString).substring(with:r).prefix(4000))
        }
        func dismissSelectionActions() { actions?.close();actions=nil;shownRange=NSRange(location:NSNotFound,length:0) }
        func textViewDidChangeSelection(_ notification:Notification) {
            guard !suppressSelection else { return }
            onSelection?(excerpt);selectionTask?.cancel()
            if excerpt.isEmpty { dismissSelectionActions();return }
            selectionTask=Task { @MainActor [weak self] in
                try? await Task.sleep(for:.milliseconds(160))
                guard !Task.isCancelled,NSEvent.pressedMouseButtons == 0 else { return }
                self?.showSelectionActions()
            }
        }
        // NSTextView tracks a drag through mouse-up inside super.mouseDown. mouseUp alone
        // is not a reliable selection callback, so present after tracking finishes as well.
        override func mouseDown(with event:NSEvent) { super.mouseDown(with:event);onSelection?(excerpt);showSelectionActions() }
        override func keyUp(with event:NSEvent) { super.keyUp(with:event);onSelection?(excerpt);showSelectionActions() }
        private func showSelectionActions() {
            guard !suppressSelection,isSelectable,!excerpt.isEmpty,let window,window.isVisible else { return }
            let range=selectedRange()
            guard actions?.isShown != true || shownRange != range else { return }
            dismissSelectionActions();shownRange=range
            let value=excerpt,popover=NSPopover()
            popover.behavior = .transient
            popover.contentSize=NSSize(width:onExplain == nil ? 200:288,height:48)
            popover.contentViewController=NSHostingController(rootView:SelectionActions(
                night:lastNight,explain:onExplain != nil,
                follow:{ [weak self] in self?.dismissSelectionActions();self?.onFollowUp?(value) },
                clarify:{ [weak self] in self?.dismissSelectionActions();self?.onExplain?(value) },
                copy:{ [weak self] in NSPasteboard.general.clearContents();NSPasteboard.general.setString(value,forType:.string);self?.dismissSelectionActions() }))
            var actual=NSRange(location:0,length:0)
            let screenRect=firstRect(forCharacterRange:NSRange(location:NSMaxRange(range)-1,length:1),actualRange:&actual)
            let anchor=convert(window.convertFromScreen(screenRect),from:nil)
            let visible=visibleRect
            let clipped=anchor.intersection(visible)
            let destination=clipped.isEmpty ? NSRect(x:visible.midX,y:visible.minY+12,width:1,height:16):clipped
            actions=popover;popover.show(relativeTo:destination,of:self,preferredEdge:.maxY)
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow();if window==nil { selectionTask?.cancel();dismissSelectionActions() } }
        override func menu(for event:NSEvent) -> NSMenu? {
            let menu=super.menu(for:event) ?? NSMenu()
            if !excerpt.isEmpty {
                menu.addItem(.separator());let item=NSMenuItem(title:"追问所选内容…",action:#selector(followSelection),keyEquivalent:"");item.target=self;menu.addItem(item)
                if onExplain != nil { let explain=NSMenuItem(title:"进一步解释这里",action:#selector(explainSelection),keyEquivalent:"");explain.target=self;menu.addItem(explain) }
            }
            return menu
        }
        @objc private func followSelection() { if !excerpt.isEmpty { dismissSelectionActions();onFollowUp?(excerpt) } }
        @objc private func explainSelection() { if !excerpt.isEmpty { dismissSelectionActions();onExplain?(excerpt) } }
    }
}
private struct SelectionActions: View {
    let night: Bool, explain: Bool
    let follow: () -> Void, clarify: () -> Void, copy: () -> Void
    private var scheme: ColorScheme { night ? .dark : .light }
    var body: some View {
        HStack(spacing: 3) {
            Button(action: follow) { Label("追问", systemImage: "bubble.left") }
            if explain { Button(action: clarify) { Label("解释", systemImage: "sparkles") } }
            Button(action: copy) { Label("复制", systemImage: "doc.on.doc") }
        }
        .font(.system(size: 11, weight: .semibold))
        .buttonStyle(AuroraPressStyle())
        .foregroundStyle(SeeSayTheme.readableInk(scheme))
        .padding(.horizontal, 11).padding(.vertical, 10)
        .frame(width: explain ? 288 : 200, height: 48)
        .background(AuroraChromeSurface(shape: RoundedRectangle(cornerRadius: 13)))
        .environment(\.colorScheme, scheme)
        .accessibilityElement(children: .contain)
    }
}
