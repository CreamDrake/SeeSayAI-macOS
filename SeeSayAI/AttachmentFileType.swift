import Foundation

nonisolated struct AttachmentFileType: Equatable, Sendable {
    enum Family: String, CaseIterable, Sendable {
        case pdf, word, spreadsheet, presentation, text, markdown, richText, ebook
        case image, vector, audio, video, archive, diskImage, code, script, json, xml, yaml, configuration
        case database, font, design, cad, model3D, scientific, notebook, certificate, key, email, calendar, contact, executable, unknown
        var label: String {
            switch self {
            case .pdf: return "PDF 文档"
            case .word: return "文字文档"
            case .spreadsheet: return "电子表格"
            case .presentation: return "演示文稿"
            case .text: return "文本"
            case .markdown: return "Markdown"
            case .richText: return "富文本"
            case .ebook: return "电子书"
            case .image: return "图片"
            case .vector: return "矢量图"
            case .audio: return "音频"
            case .video: return "视频"
            case .archive: return "压缩包"
            case .diskImage: return "磁盘映像"
            case .code: return "代码"
            case .script: return "脚本"
            case .json: return "JSON 数据"
            case .xml: return "XML 数据"
            case .yaml: return "YAML 数据"
            case .configuration: return "配置文件"
            case .database: return "数据库"
            case .font: return "字体"
            case .design: return "设计稿"
            case .cad: return "CAD 图纸"
            case .model3D: return "3D 模型"
            case .scientific: return "科学数据"
            case .notebook: return "计算笔记本"
            case .certificate: return "证书"
            case .key: return "密钥文件"
            case .email: return "邮件"
            case .calendar: return "日历"
            case .contact: return "联系人"
            case .executable: return "程序"
            case .unknown: return "文件"
            }
        }
        var symbol: String {
            switch self {
            case .pdf: return "doc.text"
            case .word: return "doc.richtext"
            case .spreadsheet: return "tablecells"
            case .presentation: return "rectangle.stack"
            case .text: return "doc.plaintext"
            case .markdown: return "text.alignleft"
            case .richText: return "textformat"
            case .ebook: return "book.closed"
            case .image: return "photo"
            case .vector: return "pencil.tip.crop.circle"
            case .audio: return "waveform"
            case .video: return "film"
            case .archive: return "doc.zipper"
            case .diskImage: return "externaldrive"
            case .code: return "curlybraces"
            case .script: return "terminal"
            case .json: return "curlybraces.square"
            case .xml: return "chevron.left.forwardslash.chevron.right"
            case .yaml: return "list.bullet.indent"
            case .configuration: return "gearshape"
            case .database: return "cylinder.split.1x2"
            case .font: return "textformat.abc"
            case .design: return "paintpalette"
            case .cad: return "ruler"
            case .model3D: return "cube"
            case .scientific: return "chart.xyaxis.line"
            case .notebook: return "square.and.pencil"
            case .certificate: return "lock.doc"
            case .key: return "key"
            case .email: return "envelope"
            case .calendar: return "calendar"
            case .contact: return "person.crop.rectangle"
            case .executable: return "app.badge"
            case .unknown: return "doc"
            }
        }
        var colorHex: UInt32 {
            switch self {
            case .pdf: return 0xC14E55
            case .word: return 0x376CC3
            case .spreadsheet: return 0x2B855C
            case .presentation: return 0xC77736
            case .text: return 0x667788
            case .markdown: return 0x42576D
            case .richText: return 0x527B96
            case .ebook: return 0x9B743D
            case .image: return 0x4D9D88
            case .vector: return 0x497E9D
            case .audio: return 0x9568AD
            case .video: return 0xB45E8B
            case .archive: return 0xA48548
            case .diskImage: return 0x697788
            case .code: return 0x4C799D
            case .script: return 0x537768
            case .json: return 0xAD863E
            case .xml: return 0x8872B0
            case .yaml: return 0x638591
            case .configuration: return 0x737D88
            case .database: return 0x527DB0
            case .font: return 0x6D6090
            case .design: return 0xAC699C
            case .cad: return 0x4F8D98
            case .model3D: return 0x6288A5
            case .scientific: return 0x4E8B86
            case .notebook: return 0xC28840
            case .certificate: return 0x688B61
            case .key: return 0x9A8451
            case .email: return 0x628DC4
            case .calendar: return 0xC66767
            case .contact: return 0x897660
            case .executable: return 0x6F7D9E
            case .unknown: return 0x7F8C91
            }
        }
    }
    let family: Family
    let badge: String
    private static let groups: [(Family, String)] = [
        (.pdf,"pdf"), (.word,"doc docx docm dot dotx dotm odt pages wps"),
        (.spreadsheet,"xls xlsx xlsm xlsb xlt xltx ods numbers csv tsv tab"),
        (.presentation,"ppt pptx pptm pps ppsx pot potx odp key"),
        (.text,"txt text log nfo asc lst"), (.markdown,"md markdown mdown mdx rst"),
        (.richText,"rtf rtfd"), (.ebook,"epub mobi azw azw3 djvu fb2"),
        (.image,"png jpg jpeg jpe heic heif tiff tif gif bmp webp avif ico icns raw dng cr2 cr3 nef arw raf orf rw2 exr hdr"),
        (.vector,"svg eps ps"), (.audio,"mp3 m4a aac wav aiff aif flac ogg opus wma mid midi caf amr"),
        (.video,"mp4 mov m4v mkv avi webm mpg mpeg wmv flv mts m2ts 3gp"),
        (.archive,"zip rar 7z tar gz tgz bz2 tbz2 xz zst lz4 cab sit sitx jar war"),
        (.diskImage,"dmg iso img vhd vhdx vmdk qcow2 sparseimage sparsebundle"),
        (.code,"swift m mm h c cc cpp cxx hpp cs java kt kts js jsx tsx ts css scss sass less html htm vue svelte go rs rb php dart scala sql graphql gql proto asm s lua r tex"),
        (.script,"py pyw sh bash zsh fish ps1 bat cmd command applescript scpt pl awk"),
        (.json,"json jsonl ndjson geojson ipynbjson"), (.xml,"xml xsd xsl xslt plist xaml"),
        (.yaml,"yaml yml"), (.configuration,"ini cfg conf config toml env properties editorconfig gitignore gitattributes lock"),
        (.database,"db sqlite sqlite3 db3 mdb accdb sqlitedb realm parquet arrow feather orc"),
        (.font,"ttf otf woff woff2 ttc dfont"), (.design,"psd psb ai sketch fig xd indd idml afdesign afphoto procreate xcf kra"),
        (.cad,"dwg dxf step stp iges igs skp sldprt sldasm 3dm"),
        (.model3D,"obj fbx gltf glb usdz usd usda usdc blend stl 3mf dae abc ply"),
        (.scientific,"mat h5 hdf5 hdf npy npz fits fit nc grib sav dta rds rdata"),
        (.notebook,"ipynb rmd qmd nb"), (.certificate,"cer crt der p12 pfx p7b p7c mobileprovision"),
        (.key,"pem pub p8 ppk keystore jks"), (.email,"eml msg mbox emlx"),
        (.calendar,"ics ical icalendar"), (.contact,"vcf vcard"),
        (.executable,"exe msi pkg app apk aab deb rpm wasm bin dll dylib so")
    ]
    static func resolve(_ name: String) -> AttachmentFileType {
        let base = (name as NSString).lastPathComponent
        let lower = base.lowercased()
        if [".env", ".gitignore", ".gitattributes", ".editorconfig", ".npmrc", ".zshrc", ".bashrc"].contains(lower) || lower.hasPrefix(".env.") {
            return Self(family: .configuration, badge: lower == ".env" || lower.hasPrefix(".env.") ? "ENV" : "CONF")
        }
        if ["readme", "license", "licence", "changelog", "authors"].contains(lower) { return Self(family: .text, badge: "TXT") }
        if lower == "dockerfile" || lower == "makefile" { return Self(family: .script, badge: lower == "dockerfile" ? "DOCKER" : "MAKE") }
        let ext = (lower as NSString).pathExtension
        let family = groups.first { $0.1.split(separator: " ").contains(Substring(ext)) }?.0 ?? .unknown
        return Self(family: family, badge: ext.isEmpty ? "FILE" : String(ext.uppercased().prefix(6)))
    }
}
