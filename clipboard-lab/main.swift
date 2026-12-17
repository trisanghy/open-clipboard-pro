import AppKit
import SwiftUI
import Carbon
import ApplicationServices
import ServiceManagement
import CryptoKit
import Security
import Combine
import ImageIO
import UniformTypeIdentifiers
import Darwin

// Compatibility state for standalone CLT SDKs where SwiftUI.State is a macro
// whose compiler plugin is not installed. StateObject preserves storage for
// the view identity; the Binding exposes the same writable view-local value.
private final class ClipboardStateStorage<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}
@propertyWrapper
private struct ClipboardViewState<Value>: DynamicProperty {
    @StateObject private var storage: ClipboardStateStorage<Value>
    init(wrappedValue: Value) {
        _storage = StateObject(wrappedValue: ClipboardStateStorage(wrappedValue))
    }
    init(initialValue: Value) { self.init(wrappedValue: initialValue) }
    
    var wrappedValue: Value {
        get { storage.value }
        nonmutating set { storage.value = newValue }
    }
    var projectedValue: Binding<Value> {
        Binding(get: { storage.value }, set: { storage.value = $0 })
    }
}

enum BuildInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.12"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "local"
    static let commit = Bundle.main.object(forInfoDictionaryKey: "OpenClipboardCommit") as? String ?? "local"
    static var label: String { "v\(version) · build \(build) · \(commit)" }
}
struct GlobalShortcut: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let key: String
    var label: String {
        var prefix = ""
        if modifiers & UInt32(controlKey) != 0 { prefix += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { prefix += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { prefix += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { prefix += "⌘" }
        return prefix + key
    }
    func conflicts(with other: GlobalShortcut) -> Bool { code == other.code && modifiers == other.modifiers }
    static func defaultsFor(_ legacy: String) -> [String: GlobalShortcut] {
        let codes: [String:Int] = ["V":kVK_ANSI_V,"C":kVK_ANSI_C,"B":kVK_ANSI_B,"Space":kVK_Space]
        let mods = UInt32(controlKey | optionKey)
        var result = ["window":GlobalShortcut(code: UInt32(codes[legacy] ?? kVK_ANSI_V), modifiers: mods, key: legacy == "Space" ? "Space" : (codes[legacy] == nil ? "V" : legacy)),
                "plain":GlobalShortcut(code: UInt32(kVK_ANSI_T), modifiers: mods, key:"T"),
                "next":GlobalShortcut(code: UInt32(kVK_ANSI_N), modifiers: mods, key:"N")]
        let nums = [kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9,kVK_ANSI_0]
        for (i, code) in nums.enumerated() {
            let key = String((i + 1) % 10)
            result["recent\(i)"] = GlobalShortcut(code: UInt32(code), modifiers: mods, key: key)
            result["favorite\(i)"] = GlobalShortcut(code: UInt32(code), modifiers: mods | UInt32(shiftKey), key: key)
        }
        return result
    }
    static func load() -> [String: GlobalShortcut] {
        let fallback = defaultsFor(UserDefaults.standard.string(forKey:"hotkey") ?? "V")
        guard let data = UserDefaults.standard.data(forKey:"globalShortcuts"), let stored = try? JSONDecoder().decode([String:GlobalShortcut].self, from:data) else { return fallback }
        return fallback.merging(stored) { _, new in new }
    }
    static let functionCodes: Set<UInt32> = [122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90]
    static let selectableKeys: [GlobalShortcut] = {
        let letters: [UInt32] = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6]
        let digits: [UInt32] = [29,18,19,20,21,23,22,26,28,25]
        let functions: [UInt32] = [122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90]
        var keys = zip(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init), letters).map { GlobalShortcut(code:$0.1, modifiers:0, key:$0.0) }
        keys += digits.enumerated().map { GlobalShortcut(code:$0.element, modifiers:0, key:String($0.offset)) }
        keys += functions.enumerated().map { GlobalShortcut(code:$0.element, modifiers:0, key:"F\($0.offset+1)") }
        let extras: [(UInt32,String)] = [(49,"Space"),(36,"Return"),(48,"Tab"),(53,"Esc"),(51,"Delete"),(117,"Forward Delete"),(123,"←"),(124,"→"),(125,"↓"),(126,"↑"),(115,"Home"),(119,"End"),(116,"Page Up"),(121,"Page Down"),(27,"-"),(24,"="),(33,"["),(30,"]"),(42,"Backslash"),(41,";"),(39,"'"),(43,","),(47,"."),(44,"/"),(50,"Grave"),(65,"Keypad ."),(67,"Keypad *"),(69,"Keypad +"),(71,"Keypad Clear"),(75,"Keypad /"),(76,"Keypad Enter"),(78,"Keypad -"),(81,"Keypad ="),(82,"Keypad 0"),(83,"Keypad 1"),(84,"Keypad 2"),(85,"Keypad 3"),(86,"Keypad 4"),(87,"Keypad 5"),(88,"Keypad 6"),(89,"Keypad 7"),(91,"Keypad 8"),(92,"Keypad 9")]
        keys += extras.map { GlobalShortcut(code:$0.0, modifiers:0, key:$0.1) }
        return keys
    }()
    var isValidGlobal: Bool { modifiers & UInt32(cmdKey | controlKey | optionKey) != 0 || Self.functionCodes.contains(code) }
    static func capture(_ event: NSEvent) -> GlobalShortcut? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let functionKeys: Set<UInt16> = [122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90]
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option) || functionKeys.contains(event.keyCode) else { return nil }
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        let code = UInt32(event.keyCode)
        let special: [UInt32:String] = [53:"Esc",49:"Space",36:"Return",48:"Tab",51:"Delete",117:"Forward Delete",123:"←",124:"→",125:"↓",126:"↑",115:"Home",119:"End",116:"Page Up",121:"Page Down",122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",101:"F9",109:"F10",103:"F11",111:"F12",105:"F13",107:"F14",113:"F15",106:"F16",64:"F17",79:"F18",80:"F19",90:"F20"]
        let raw = event.charactersIgnoringModifiers ?? ""
        let key = special[code] ?? raw.uppercased()
        guard !key.isEmpty, special[code] != nil || !key.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || $0.value >= 0xF700 && $0.value <= 0xF8FF }) else { return nil }
        return GlobalShortcut(code:code, modifiers:mods, key:key)
    }
}
struct Payload: Codable, Hashable {
    var formats: [String: Data]
}
// History thumbnails are derived on demand; never decode a full-size NSImage
// for a list row or just to display the source dimensions.
private final class ClipboardThumbnailCache {
    static let shared = ClipboardThumbnailCache()
    private final class Preview {
        let image: NSImage?
        init(_ image: NSImage?) { self.image = image }
    }
    private let thumbnails = NSCache<NSString, Preview>()
    private let dimensions = NSCache<NSString, NSString>()
    private init() {
        thumbnails.countLimit = 128
        thumbnails.totalCostLimit = 4 * 1024 * 1024
        dimensions.countLimit = 512
    }
    private func key(_ clip: Clip) -> NSString {
        // Include the content revision so a synchronized replacement cannot
        // accidentally reuse the old image; do not hash the full payload.
        (clip.id.uuidString + ":" + String(clip.updated.timeIntervalSinceReferenceDate)) as NSString
    }
    private func source(_ clip: Clip) -> CGImageSource? {
        for type in [NSPasteboard.PasteboardType.png, .tiff, NSPasteboard.PasteboardType("public.jpeg")] {
            if let data = clip.first(type),
               let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache:false] as CFDictionary) {
                return source
            }
        }
        return nil
    }
    func dimensionLabel(_ clip: Clip) -> String {
        let id = key(clip)
        if let value = dimensions.object(forKey:id) { return value as String }
        var label = "Image"
        if let source = source(clip),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, [kCGImageSourceShouldCache:false] as CFDictionary) as? [CFString:Any],
           let width = props[kCGImagePropertyPixelWidth] as? NSNumber,
           let height = props[kCGImagePropertyPixelHeight] as? NSNumber,
           width.intValue > 0, height.intValue > 0 {
            label = "\(width.intValue) × \(height.intValue)"
        }
        dimensions.setObject(label as NSString, forKey:id)
        return label
    }
    func thumbnail(_ clip: Clip) -> NSImage? {
        let id = key(clip)
        if let hit = thumbnails.object(forKey:id) { return hit.image }
        guard let source = source(clip),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways:true,
                  kCGImageSourceCreateThumbnailWithTransform:true,
                  kCGImageSourceThumbnailMaxPixelSize:96,
                  kCGImageSourceShouldCacheImmediately:true
              ] as CFDictionary) else {
            thumbnails.setObject(Preview(nil), forKey:id, cost:1)
            return nil
        }
        let image = NSImage(cgImage:cg, size:NSSize(width:CGFloat(cg.width),height:CGFloat(cg.height)))
        thumbnails.setObject(Preview(image), forKey:id, cost:cg.bytesPerRow * cg.height)
        return image
    }
    func clear() { thumbnails.removeAllObjects(); dimensions.removeAllObjects() }
}

struct Clip: Codable, Identifiable, Hashable {
    var id = UUID()
    var items: [Payload]
    var date = Date()
    var app: String
    var bundle: String
    var title = ""
    var favorite = false
    var pinnedAt: Date? = nil
    var isPinned: Bool { pinnedAt != nil }
    var canEditText: Bool { files.isEmpty && kind != "Image" && (first(.string) != nil || first(.rtf) != nil || first(.html) != nil || first(.URL) != nil) }
    var updated = Date()
    private static let hexDigits = Array("0123456789abcdef".utf8)
    var fingerprint: String {
        var hash = SHA256()
        for item in items {
            for key in item.formats.keys.sorted() {
                hash.update(data: Data(key.utf8)); hash.update(data: Data([0])); hash.update(data: item.formats[key] ?? Data())
            }
            hash.update(data: Data([255]))
        }
        var hex = [UInt8]()
        hex.reserveCapacity(SHA256.Digest.byteCount * 2)
        for byte in hash.finalize() {
            hex.append(Self.hexDigits[Int(byte >> 4)])
            hex.append(Self.hexDigits[Int(byte & 15)])
        }
        return String(decoding: hex, as: UTF8.self)
    }
    func first(_ type: NSPasteboard.PasteboardType) -> Data? {
        for item in items {
            if let data = item.formats[type.rawValue] { return data }
        }
        return nil
    }
    var files: [URL] { items.compactMap { p in
        guard let d = p.formats[NSPasteboard.PasteboardType.fileURL.rawValue], let s = String(data: d, encoding: .utf8) else { return nil }; return URL(string: s)
    } }
    var text: String { 
        if let d = first(.string), let s = String(data: d, encoding: .utf8) { return s }
        if let d = first(.rtf), let s = NSAttributedString(rtf: d, documentAttributes: nil)?.string { return s }
        if let d = first(.html), let s = NSAttributedString(html: d, documentAttributes: nil)?.string { return s }
        if let d = first(.URL), let s = String(data: d, encoding: .utf8) { return s }
        return ""
    }
    var image: NSImage? { for t in [NSPasteboard.PasteboardType.png, .tiff, NSPasteboard.PasteboardType("public.jpeg")] { if let d = first(t), let image = NSImage(data: d) { return image } }; return nil }
    var hasImageData: Bool { first(.png) != nil || first(.tiff) != nil || first(NSPasteboard.PasteboardType("public.jpeg")) != nil }
    var kind: String { if !files.isEmpty { return "Files" }; if hasImageData { return "Image" }; if first(.rtf) != nil || first(.html) != nil { return "Rich text" }; if !text.isEmpty { return "Text" }; return "Other" }
    var summary: String { if !title.isEmpty { return title }; if !files.isEmpty { return files.map(\.lastPathComponent).joined(separator: ", ") }; if kind == "Image" { return ClipboardThumbnailCache.shared.dimensionLabel(self) }; if !text.isEmpty { return text }; return "\(items.count) clipboard item(s)" }
}
// A single rich clipboard document, in visible list order. Plain text is a fallback.
enum BatchClipboard {
    static func escapeHTML(_ s:String)->String {
        s.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
    }
    // Standard RTF with inline PNG pictures: Word does not reliably import RTFD
    // packages or HTML data URLs, especially for large mixed batches.
    static func rtfText(_ value:String)->Data {
        var out=Data()
        for u in value.utf16 {
            switch u {
            case 10: out.append(contentsOf:"\\par\n".utf8)
            case 13: continue
            case 9: out.append(contentsOf:"\\tab ".utf8)
            case 92,123,125: out.append(92);out.append(UInt8(u))
            case 32...126: out.append(UInt8(u))
            default: out.append(contentsOf:"\\u\(Int16(bitPattern:u))?".utf8)
            }
        }
        return out
    }
    static func appendPNG(_ bytes:Data, image:NSImage, to rtf:inout Data)->Bool {
        guard let rep=NSBitmapImageRep(data:bytes),rep.pixelsWide>0,rep.pixelsHigh>0 else{return false}
        let w=rep.pixelsWide,h=rep.pixelsHigh
        let pointW=max(1,image.size.width),pointH=max(1,image.size.height)
        guard pointW.isFinite,pointH.isFinite else{return false}
        let scale=min(1,min(432/pointW,600/pointH))
        let goalW=max(1,Int((pointW*scale*20).rounded())),goalH=max(1,Int((pointH*scale*20).rounded()))
        let header="{\\pict\\pngblip\\picw\(w)\\pich\(h)\\picwgoal\(goalW)\\pichgoal\(goalH)\n"
        guard rtf.count<=maxRichBytes-header.utf8.count-2,
              bytes.count<=(maxRichBytes-rtf.count-header.utf8.count-2)/2 else{return false}
        rtf.append(contentsOf:header.utf8)
        let hex=Array("0123456789abcdef".utf8)
        var chunk=[UInt8]();chunk.reserveCapacity(65536)
        for b in bytes {
            chunk.append(hex[Int(b>>4)]);chunk.append(hex[Int(b&15)])
            if chunk.count>=65536 {rtf.append(contentsOf:chunk);chunk.removeAll(keepingCapacity:true)}
        }
        rtf.append(contentsOf:chunk);rtf.append(contentsOf:"}\n".utf8)
        return true
    }
    static let maxItems=1000
    static let maxBytes=1024*1024*1024
    static let maxRichBytes=2*1024*1024*1024
    static func compose(_ clips:[Clip], failure: ((String,String)->Void)?=nil) -> Payload? {
        func fail(_ vi:String,_ en:String)->Payload? { failure?(vi,en);return nil }
        guard clips.count>=2,clips.count<=maxItems else{return fail("Chọn từ 2–1.000 mục.","Select 2–1,000 items.")}
        let rich=NSMutableAttributedString(string:"")
        let hasImage=clips.contains { $0.hasImageData && $0.files.isEmpty }
        var html="<html><body>",texts:[String]=[],size=0,textBytes=0
        var rtf=Data("{\\rtf1\\ansi\\ansicpg1252\\uc1\\deff0{\\fonttbl{\\f0 Helvetica;}}\\f0\\fs22\n".utf8)
        for (index,c) in clips.enumerated(){
            func tooLarge()->Payload? { fail("Vượt 1.024 MiB tại mục \(index+1). Hãy chia nhóm nhỏ hơn.","Batch exceeds 1,024 MiB at item \(index+1). Split the batch.") }
            if hasImage && index>0 {rich.append(NSAttributedString(string:"\n"));html+="<br>";rtf.append(contentsOf:"\\par\n".utf8)}
            let files = c.files
            if files.isEmpty && c.hasImageData {
                var png=c.first(.png)
                if png==nil,let tiff=c.image?.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff){png=rep.representation(using:.png,properties:[:])}
                guard let bytes=png,!bytes.isEmpty,let image=NSImage(data:bytes) else{return fail("Ảnh ở mục \(index+1) không đọc được.","Image at item \(index+1) cannot be decoded.")}
                guard bytes.count<=maxBytes-size else{return tooLarge()}
                size+=bytes.count
                guard appendPNG(bytes,image:image,to:&rtf) else{return fail("Không thể nhúng ảnh mục \(index+1) vào RTF; hãy chia nhóm nhỏ hơn.","Could not embed image at item \(index+1) in RTF; split the batch.")}
                let wrapper=FileWrapper(regularFileWithContents:bytes);wrapper.preferredFilename="image-\(index+1).png"
                let attachment=NSTextAttachment(fileWrapper:wrapper)
                attachment.bounds=CGRect(origin:.zero,size:image.size)
                rich.append(NSAttributedString(attachment:attachment))
                html+="<img src=\"data:image/png;base64,\(bytes.base64EncodedString())\">"
            }else{
                let value=files.isEmpty ? c.text : files.map(\.path).joined(separator:"\n")
                guard !value.isEmpty else{return fail("Mục \(index+1) không đọc được. Hãy bỏ chọn riêng mục đó.","Item \(index+1) is unreadable. Deselect it.")}
                let byteCount = value.utf8.count
                guard byteCount <= maxBytes - size else { return tooLarge() }
                size += byteCount
                textBytes += byteCount
                texts.append(value)
                if hasImage {
                    let encoded=rtfText(value)
                    guard encoded.count<=maxRichBytes-rtf.count-1 else{return tooLarge()}
                    rtf.append(encoded)
                    rich.append(NSAttributedString(string:value));html+="<div style=\"white-space:pre-wrap\">"+escapeHTML(value)+"</div>"
                }
            }
        }
        var formats:[String:Data]=[:]
        if !texts.isEmpty {
            var plain = Data(capacity: textBytes + texts.count - 1)
            for (index, text) in texts.enumerated() {
                if index > 0 { plain.append(10) }
                plain.append(contentsOf: text.utf8)
            }
            formats[NSPasteboard.PasteboardType.string.rawValue] = plain
        }
        if hasImage {
            guard rtf.count<maxRichBytes else{return fail("RTF gộp vượt 2 GiB.","Combined RTF exceeds 2 GiB.")}
            rtf.append(125)
            formats[NSPasteboard.PasteboardType.rtf.rawValue]=rtf
            if let rtfd=try? rich.data(from:NSRange(location:0,length:rich.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtfd]),rtfd.count<=maxRichBytes {formats[NSPasteboard.PasteboardType.rtfd.rawValue]=rtfd}
            guard html.utf8.count<=maxRichBytes-14 else{return fail("HTML gộp vượt 2 GiB. Hãy chia nhóm nhỏ hơn.","Combined HTML exceeds 2 GiB. Split the batch.")}
            formats[NSPasteboard.PasteboardType.html.rawValue]=Data((html+"</body></html>").utf8)
        }
        return Payload(formats:formats)
    }
}
struct Archive: Codable { var clips: [Clip]; var deleted: [UUID: Date] = [:] }

// Preserve the existing JSON format and atomic replacement semantics, but
// encode one clip at a time instead of allocating an entire base64 archive.
private enum HistoryArchiveWriter {
    static func write(_ archive: Archive, to url: URL) throws {
        let fm = FileManager.default
        let temp = url.deletingLastPathComponent().appendingPathComponent(".history-" + UUID().uuidString + ".tmp")
        defer { try? fm.removeItem(at: temp) }
        guard fm.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = try FileHandle(forWritingTo: temp)
        defer { try? handle.close() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let bufferLimit = 64 * 1024
        var buffer = Data("{\"clips\":[".utf8)
        buffer.reserveCapacity(bufferLimit)
        for (index, clip) in archive.clips.enumerated() {
            try autoreleasepool {
                let encoded = try encoder.encode(clip)
                if index > 0 { buffer.append(44) }
                if encoded.count > bufferLimit - buffer.count {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
                if encoded.count >= bufferLimit {
                    try handle.write(contentsOf: encoded)
                } else {
                    buffer.append(encoded)
                }
            }
        }
        buffer.append(contentsOf: "],\"deleted\":".utf8)
        try handle.write(contentsOf: buffer)
        try handle.write(contentsOf: encoder.encode(archive.deleted))
        try handle.write(contentsOf: Data([125]))
        try handle.synchronize()
        try handle.close()
        // POSIX rename on the same volume is atomic; on failure keep old file.
        let status = temp.withUnsafeFileSystemRepresentation { src in
            url.withUnsafeFileSystemRepresentation { dst in
                guard let src, let dst else { return Int32(-1) }
                return Darwin.rename(src, dst)
            }
        }
        guard status == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}

enum PortableSync {
    static let magic = Data([79,67,80,49])
    static let maxBytes = 4 * 1024 * 1024
    static func seal(_ plain: Data, key: Data, limit:Int = maxBytes) throws -> Data {
        guard key.count == 32, !plain.isEmpty, plain.count <= limit else { throw CocoaError(.fileWriteUnknown) }
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: key), authenticating: magic)
        guard let combined = box.combined else { throw CocoaError(.fileWriteUnknown) }
        return magic + combined
    }
    static func open(_ packet: Data, key: Data, limit:Int = maxBytes) throws -> Data {
        guard key.count == 32, packet.count > 32, packet.count <= limit + 32, packet.prefix(4) == magic else { throw CocoaError(.fileReadCorruptFile) }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: Data(packet.dropFirst(4))), using: SymmetricKey(data: key), authenticating: magic)
    }
    static func read(_ url: URL, max: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        let data = try handle.read(upToCount: max + 1) ?? Data()
        guard data.count <= max else { throw CocoaError(.fileReadCorruptFile) }; return data
    }
    static func chooseKey() throws -> Data? {
        let p = NSOpenPanel(); p.prompt = "Choose private key"; p.allowedContentTypes = [UTType(filenameExtension: "ocpkey") ?? .data]
        guard p.runModal() == .OK, let url = p.url else { return nil }
        let key = try read(url, max: 32); guard key.count == 32 else { throw CocoaError(.fileReadCorruptFile) }; return key
    }
    static func createKey() throws {
        let p = NSSavePanel(); p.nameFieldStringValue = "OpenClipboard-private.ocpkey"; p.allowedContentTypes = [UTType(filenameExtension: "ocpkey") ?? .data]
        guard p.runModal() == .OK, let url = p.url else { return }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        try key.write(to: url, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    static func encode(_ texts: [String]) throws -> Data {
        var data = Data()
        for t in texts {
            guard !t.isEmpty, !t.contains("\0"), let bytes = t.data(using: .utf16LittleEndian), bytes.count <= maxBytes - 4, data.count <= maxBytes - bytes.count - 4 else { throw CocoaError(.fileWriteUnknown) }
            var n = UInt32(bytes.count).littleEndian
            withUnsafeBytes(of: &n) { data.append(contentsOf: $0) }; data.append(bytes)
        }
        guard !data.isEmpty, texts.count <= 1000 else { throw CocoaError(.fileWriteUnknown) }; return data
    }
    static func decode(_ data: Data) throws -> [String] {
        let b = [UInt8](data); var i = 0; var out: [String] = []
        while i < b.count {
            guard b.count - i >= 4, out.count < 1000 else { throw CocoaError(.fileReadCorruptFile) }
            let n = Int(UInt32(b[i]) | UInt32(b[i+1]) << 8 | UInt32(b[i+2]) << 16 | UInt32(b[i+3]) << 24); i += 4
            guard n > 0, n % 2 == 0, n <= b.count-i, let t = String(data: Data(b[i..<i+n]), encoding: .utf16LittleEndian), !t.contains("\0"), !t.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            out.append(t); i += n
        }
        guard !out.isEmpty else { throw CocoaError(.fileReadCorruptFile) }; return out
    }
}


struct PinnedNote: Codable, Identifiable {
    var id = UUID()
    var title = ""
    var text = ""
    var imageData: Data? = nil
    var color = "Yellow"
    var floating = true
    var visible = true
    var created = Date()
}
// Original synthesized UI cues. No external sound files, downloads, or licensed samples.
enum ClipboardCue: Int, CaseIterable { case copy, paste, direct, selectAll, cut }
enum ClipboardSound {
    static let themes = ["Minimal","Mechanical","Digital","Water","Bell","Wood","Glass","Bubble","Retro 8-bit","Soft Piano","Marimba","Crystal","Space","Zen","Typewriter","Camera","Rubber Pop","Cyber","Soft Chime","Bamboo","Starship Console","Warp Jump","Hologram","Alien Signal","Neon Grid","Arcade Coin","Pixel Quest","Combo Bonus","Tiny Robot","Synth Bass","Mechanical Keyboard","Film Shutter","Clockwork","Magnetic Snap","Ceramic Tap","Paper Fold","Rain on Glass","Deep Ocean","Bamboo Forest","Firefly","Velvet Rhodes","Kalimba","Harp Glissando","Music Box","Temple Bowl","Steel Tongue Drum","Luxury Chime","Magic Spark","Cartoon Bounce","Jelly Pop"]
    static func wave(theme: Int, cue: ClipboardCue, volume: Double) -> Data {
        let t = min(themes.count-1, max(0, theme)), e = cue.rawValue
        let rate = 22050, durations = [0.085,0.07,0.115,0.14,0.19,0.09,0.13,0.11,0.105,0.23,0.14,0.22,0.2,0.24,0.065,0.095,0.1,0.13,0.25,0.12,0.160,0.220,0.180,0.190,0.130,0.130,0.190,0.200,0.140,0.160,0.075,0.120,0.120,0.085,0.140,0.100,0.200,0.230,0.170,0.190,0.230,0.200,0.240,0.240,0.250,0.220,0.220,0.190,0.170,0.100]
        let n = Int(durations[t] * Double(rate)), level = min(1,max(0,volume))
        let base = [620.0,190.0,760.0,490.0,880.0,280.0,1100.0,340.0,520.0,440.0,540.0,1280.0,360.0,220.0,240.0,170.0,270.0,680.0,740.0,310.0,720.0,310.0,880.0,440.0,560.0,990.0,520.0,660.0,290.0,115.0,210.0,180.0,260.0,150.0,980.0,190.0,830.0,190.0,390.0,1150.0,330.0,740.0,440.0,1040.0,290.0,490.0,780.0,900.0,280.0,360.0][t]
        let ratios = [1.0,1.25,1.5,1.8,0.78]
        var data = Data()
        func bytes(_ s: String) { data.append(contentsOf: s.utf8) }
        func u16(_ v: UInt16) { data.append(UInt8(truncatingIfNeeded:v)); data.append(UInt8(truncatingIfNeeded:v >> 8)) }
        func u32(_ v: UInt32) { u16(UInt16(truncatingIfNeeded:v)); u16(UInt16(truncatingIfNeeded:v >> 16)) }
        bytes("RIFF"); u32(UInt32(36+n*2)); bytes("WAVEfmt "); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate*2)); u16(2); u16(16); bytes("data"); u32(UInt32(n*2))
        var seed: UInt32 = 1234567
        var prevNoise = 0.0
        let pi = Double.pi
        func pulse(_ u: Double, _ center: Double, _ width: Double) -> Double { let z = (u-center)/width; return exp(-z*z) }
        for i in 0..<n {
            let time = Double(i)/Double(rate), u = Double(i)/Double(n)
            let f = base * ratios[e], phase = 2*Double.pi*f*time
            let env = min(1,time/0.004)*pow(max(0,1-u),2.2)
            seed = seed &* 1664525 &+ 1013904223
            let noise = Double(seed & 65535)/32767.5-1
            var x: Double
            switch t {
            case 1: x = 0.64*sin(phase)*exp(-u*6)+0.36*noise*exp(-u*13)
            case 2: x = 0.7*sin(phase)+0.24*sin(phase*2.01)*exp(-u*3)
            case 3: x = 0.8*sin(phase*(1+0.65*u))+0.15*sin(phase*1.7)
            case 4: x = 0.7*sin(phase)+0.22*sin(phase*2.76)*exp(-u*4)
            case 5: x = 0.65*sin(phase)*exp(-u*5)+0.25*sin(phase*2.4)*exp(-u*9)
            case 6: x = 0.58*sin(phase)+0.28*sin(phase*2.32)*exp(-u*3)+0.08*sin(phase*4.1)*exp(-u*8)
            case 7: x = 0.88*sin(phase*(1+0.85*u))*exp(-u*2)+0.08*noise*exp(-u*12)
            case 8: x = 0.65*sin(phase)+0.2*sin(phase*3)+0.1*sin(phase*5)
            case 9: x = 0.66*sin(phase)+0.20*sin(phase*2)*exp(-u*3)+0.08*sin(phase*3)*exp(-u*6)
            case 10: x = 0.72*sin(phase)+0.20*sin(phase*4.02)*exp(-u*8)
            case 11: x = 0.54*sin(phase)+0.24*sin(phase*1.51)+0.12*sin(phase*3.12)*exp(-u*4)
            case 12: x = 0.75*sin(phase*(1+0.25*u)+0.7*sin(phase*0.5))*exp(-u*1.5)
            case 13: x = 0.66*sin(phase)+0.23*sin(phase*1.5)+0.08*sin(phase*2)
            case 14: x = 0.48*noise*exp(-u*10)+0.44*sin(phase)*exp(-u*7)
            case 15: x = (0.65*noise+0.25*sin(phase))*exp(-u*6)*(0.7+0.3*cos(2*Double.pi*25*time))
            case 16: x = 0.88*sin(phase*(1-0.34*u))*exp(-u*3)+0.07*noise*exp(-u*8)
            case 17: x = 0.70*sin(phase+0.55*sin(phase*2))*exp(-u*1.2)+0.16*sin(phase*1.5)
            case 18: x = 0.55*sin(phase)+0.24*sin(phase*1.25)+0.12*sin(phase*1.5)
            case 19: x = 0.73*sin(phase)*exp(-u*2)+0.18*sin(phase*2.8)*exp(-u*8)
            case 20: x = 0.58*sin(phase+2.2*sin(phase*0.65))+0.24*sin(phase*2.4)*pulse(u,0.48,0.17)
            case 21: x = 0.68*sin(phase*(0.45+1.4*u))+0.22*sin(phase*3.1)*pulse(u,0.72,0.16)
            case 22: x = 0.48*sin(phase)*sin(phase*0.13)+0.38*sin(phase*1.503)*pulse(u,0.40,0.28)
            case 23: x = 0.64*sin(phase+3.4*sin(phase*0.41))*(0.35+0.65*pulse(u,0.47,0.18))+0.18*sin(phase*2.9)
            case 24: x = 0.45*sin(phase)+0.24*sin(phase*3)*exp(-u*4)+0.23*sin(phase*5)*pulse(u,0.31,0.12)
            case 25: x = 0.55*sin(phase)+0.32*sin(phase*1.5)*pulse(u,0.55,0.26)
            case 26: x = 0.52*sin(phase*(1+0.3*u))+0.25*sin(phase*3)*pulse(u,0.30,0.13)+0.15*sin(phase*4)*pulse(u,0.68,0.12)
            case 27: x = 0.48*sin(phase)*pulse(u,0.17,0.18)+0.42*sin(phase*1.5)*pulse(u,0.52,0.20)+0.30*sin(phase*2)*pulse(u,0.78,0.13)
            case 28: x = 0.65*sin(phase+2.0*sin(phase*1.3))+0.16*noise*pulse(u,0.15,0.09)
            case 29: x = 0.64*sin(phase*(1.25-0.42*u))+0.24*sin(phase*2)*exp(-u*5)
            case 30: x = 0.55*noise*pulse(u,0.09,0.065)+0.30*sin(phase)*exp(-u*10)+0.23*noise*pulse(u,0.42,0.075)
            case 31: x = 0.50*noise*pulse(u,0.11,0.08)+0.38*noise*pulse(u,0.49,0.08)+0.18*sin(phase)*exp(-u*7)
            case 32: x = 0.42*sin(phase*2.17)*pulse(u,0.12,0.10)+0.42*noise*pulse(u,0.34,0.06)+0.20*sin(phase*3.4)*pulse(u,0.58,0.10)
            case 33: x = 0.72*sin(phase*(1.6-0.9*u))*exp(-u*4)+0.28*noise*pulse(u,0.08,0.045)
            case 34: x = 0.48*sin(phase)*exp(-u*3)+0.30*sin(phase*2.71)*exp(-u*8)+0.13*sin(phase*4.12)*exp(-u*10)
            case 35: x = 0.45*(noise-prevNoise)*pulse(u,0.22,0.14)+0.18*sin(phase)*pulse(u,0.55,0.13)
            case 36: x = 0.55*sin(phase*(1-0.28*u))*pulse(u,0.12,0.16)+0.24*sin(phase*1.38)*pulse(u,0.62,0.11)+0.10*noise*exp(-u*4)
            case 37: x = 0.65*sin(phase+1.8*sin(phase*0.29))*(0.55+0.45*sin(pi*u))+0.18*sin(phase*0.52)
            case 38: x = 0.48*sin(phase)*exp(-u*3)+0.30*sin(phase*2.37)*exp(-u*8)+0.15*noise*pulse(u,0.08,0.04)
            case 39: x = 0.46*sin(phase*(0.85+0.35*u))*pulse(u,0.35,0.25)+0.30*sin(phase*1.7)*pulse(u,0.65,0.16)
            case 40: x = 0.66*sin(phase+0.65*exp(-u*4)*sin(phase*2))+0.19*sin(phase*2.003)*exp(-u*3)
            case 41: x = 0.60*sin(phase)*exp(-u*2)+0.23*sin(phase*2.76)*exp(-u*7)+0.10*sin(phase*5.2)*exp(-u*12)
            case 42: x = 0.46*sin(phase)*pulse(u,0.14,0.20)+0.36*sin(phase*1.25)*pulse(u,0.43,0.23)+0.30*sin(phase*1.67)*pulse(u,0.72,0.23)
            case 43: x = 0.50*sin(phase)+0.23*sin(phase*2.01)*exp(-u*3)+0.19*sin(phase*1.5)*pulse(u,0.57,0.24)
            case 44: x = 0.54*sin(phase)+0.26*sin(phase*1.58)*exp(-u*2)+0.15*sin(phase*2.34)*exp(-u*5)
            case 45: x = 0.56*sin(phase)*exp(-u*1.5)+0.24*sin(phase*1.99)*exp(-u*4)+0.13*sin(phase*3.02)*exp(-u*8)
            case 46: x = 0.47*sin(phase)+0.30*sin(phase*1.498)*pulse(u,0.35,0.28)+0.14*sin(phase*2.4)*exp(-u*4)
            case 47: x = 0.45*sin(phase*(0.75+0.48*u))+0.26*sin(phase*2.63)*pulse(u,0.25,0.22)+0.18*noise*pulse(u,0.56,0.16)
            case 48: x = 0.72*sin(phase*(1.55-0.8*u)+0.5*sin(phase*0.6))+0.15*sin(phase*2)*exp(-u*4)
            case 49: x = 0.75*sin(phase*(1.3-0.7*u))*exp(-u*2)+0.18*noise*pulse(u,0.11,0.08)
            default: x = 0.86*sin(phase)+0.1*sin(phase*2)
            }
            prevNoise = noise
            if t >= 20 {
                if e == 0 { x *= 0.64+0.36*exp(-u*5) }
                else if e == 1 { x *= 0.72+0.28*sin(pi*u) }
                else if e == 2 { x *= 0.40+0.55*pulse(u,0.57,0.15)+0.45*pulse(u,0.12,0.12) }
                else if e == 3 { x = 0.76*x+0.18*sin(phase*1.5)*pulse(u,0.40,0.24) }
                else { x = 0.72*x+0.23*noise*pulse(u,0.19,0.10) }
            } else if e == 2 { x *= 0.72+0.28*cos(2*Double.pi*12*time) }
            let sample = Int16(max(-32767,min(32767,x*env*level*16000)))
            u16(UInt16(bitPattern:sample))
        }
        return data
    }
}
struct SavedPasteQueue: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var items: [UUID]
}
struct PasteQueueState: Codable {
    var pending: [UUID]
    var saved: [SavedPasteQueue]
}
struct OCPTheme {
    let canvas: Color
    let surface: Color
    let accent: Color
    static let names = ["System","Light","Dark","AMOLED","Graphite","Ocean","Forest","Lavender","Rose","Amber","UE Violet","Midnight","Tropical","Cyber","Cherry","Mocha","Sand","Ivory","Glacier","Sage"]
    static let lightNames = ["Light","Sand","Ivory","Glacier","Sage"]
    static func color(_ h: UInt32) -> Color {
        Color(red: Double((h >> 16) & 255)/255, green: Double((h >> 8) & 255)/255, blue: Double(h & 255)/255)
    }
    static func palette(_ name: String, light: Bool = false) -> OCPTheme {
        let key = name == "System" ? (light ? "Light" : "Dark") : name
        let v: (UInt32, UInt32, UInt32)
        switch key {
        case "Light": v = (0xF3F5F8, 0xFFFFFF, 0x6254BD)
        case "Dark": v = (0x15171E, 0x242833, 0xBA9CFF)
        case "AMOLED": v = (0x000000, 0x101115, 0xB8AEFF)
        case "Graphite": v = (0x1C2024, 0x30363D, 0xBAC7D7)
        case "Ocean": v = (0x102735, 0x163B4C, 0x62DDEB)
        case "Forest": v = (0x142820, 0x213B2B, 0x8BD9A6)
        case "Lavender": v = (0x26213A, 0x3B3156, 0xD4BCFF)
        case "Rose": v = (0x311E2C, 0x4C2D40, 0xFF9FCD)
        case "Amber": v = (0x2D241B, 0x493829, 0xFFCA79)
        case "UE Violet": v = (0x211638, 0x39235C, 0xC39AFF)
        case "Midnight": v = (0x10192F, 0x1C2C49, 0x83B3FF)
        case "Tropical": v = (0x132F30, 0x22504B, 0x6EE7C1)
        case "Cyber": v = (0x19192A, 0x30234A, 0xFA91E8)
        case "Cherry": v = (0x351923, 0x502631, 0xFF9399)
        case "Mocha": v = (0x2F2521, 0x4A3930, 0xE9B99D)
        case "Sand": v = (0xF4EADF, 0xFFF9EF, 0x93603B)
        case "Ivory": v = (0xF6F3E9, 0xFFFCF5, 0x7D6943)
        case "Glacier": v = (0xE9F3F8, 0xFAFDFF, 0x216C91)
        case "Sage": v = (0xE6EFE6, 0xF6FCF4, 0x42764F)
        default: v = (0x15171E, 0x242833, 0xBA9CFF)
        }
        return OCPTheme(canvas: color(v.0), surface: color(v.1), accent: color(v.2))
    }
    static func scheme(_ name: String) -> ColorScheme? {
        name == "System" ? nil : (lightNames.contains(name) ? .light : .dark)
    }
}
struct OCPSoftButton: ButtonStyle {
    let accent: Color
    let surface: Color
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(5)
            .foregroundStyle(enabled ? accent : Color.secondary)
            .background(configuration.isPressed ? accent.opacity(0.22) : surface.opacity(0.82), in: RoundedRectangle(cornerRadius: 11))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
            .opacity(enabled ? 1 : 0.48)
    }
}
struct OCPToolbarButton: ButtonStyle {
    let accent: Color
    let surface: Color
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 7)
            .frame(height: 40)
            .foregroundStyle(enabled ? Color.primary : Color.secondary)
            .background(configuration.isPressed ? accent.opacity(0.28) : surface, in: RoundedRectangle(cornerRadius: 8))
            .opacity(enabled ? 1 : 0.58)
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}
struct OCPThemeGrid: View {
    @ObservedObject var store: Store
    @Environment(\.colorScheme) private var systemScheme
    @ClipboardViewState private var expanded = false
    private let modes = ["Light","Dark","System","AMOLED"]
    private let accents = ["Theme","Blue","Teal","Green","Orange","Pink","Gray","Purple"]

    private func preview(_ p: OCPTheme, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 3) {
                Circle().fill(Color(red:0.92,green:0.42,blue:0.40)).frame(width:4,height:4)
                Circle().fill(Color(red:0.91,green:0.72,blue:0.34)).frame(width:4,height:4)
                Circle().fill(Color(red:0.40,green:0.72,blue:0.45)).frame(width:4,height:4)
                Spacer(minLength:0)
            }
            HStack(spacing:4) {
                VStack(alignment:.leading,spacing:4) {
                    RoundedRectangle(cornerRadius:2).fill(accent.opacity(0.85)).frame(height:6)
                    ForEach(0..<3) { _ in Capsule().fill(Color.gray.opacity(0.5)).frame(width:13,height:2) }
                    Spacer(minLength:0)
                }.padding(4).frame(width:24).background(p.surface.opacity(0.92),in:RoundedRectangle(cornerRadius:4))
                VStack(alignment:.leading,spacing:5) {
                    Capsule().fill(Color.gray.opacity(0.55)).frame(width:22,height:4)
                    RoundedRectangle(cornerRadius:3).fill(accent.opacity(0.19)).frame(height:11)
                        .overlay { Capsule().fill(accent).frame(width:18,height:2) }
                    RoundedRectangle(cornerRadius:3).fill(accent).frame(width:19,height:7)
                    Spacer(minLength:0)
                }.padding(5).frame(maxWidth:.infinity,alignment:.leading).background(p.surface,in:RoundedRectangle(cornerRadius:4))
            }.frame(height:46)
        }.padding(5).background(p.canvas,in:RoundedRectangle(cornerRadius:6))
    }

    private func modeCard(_ name: String) -> some View {
        let selected = store.theme == name
        let p = OCPTheme.palette(name,light:systemScheme == .light)
        let accent = store.accentName == "Theme" ? p.accent : store.themeAccent
        let symbol = name == "Light" ? "sun.max" : name == "Dark" ? "moon" : name == "System" ? "desktopcomputer" : "moon.stars"
        return Button {
            if store.theme != name { store.theme = name }
        } label: {
            VStack(spacing:7) {
                if name == "System" {
                    preview(OCPTheme.palette("Light"),accent:accent)
                        .overlay(alignment:.trailing) {
                            GeometryReader { geo in
                                preview(OCPTheme.palette("Dark"),accent:accent)
                                    .frame(width:geo.size.width)
                                    .mask(alignment:.trailing) { Rectangle().frame(width:geo.size.width/2) }
                            }
                        }
                } else {
                    preview(p,accent:accent)
                }
                HStack(spacing:3) {
                    Image(systemName:symbol)
                    Text(store.tr(name)).lineLimit(1).minimumScaleFactor(0.7)
                }.font(.caption.weight(selected ? .semibold : .regular))
            }.padding(6).frame(maxWidth:.infinity)
                .background(Color.primary.opacity(selected ? 0.045 : 0.025),in:RoundedRectangle(cornerRadius:11))
                .overlay { RoundedRectangle(cornerRadius:11).strokeBorder(selected ? store.themeAccent : Color.primary.opacity(0.12),lineWidth:selected ? 1.7 : 0.7) }
                .contentShape(RoundedRectangle(cornerRadius:11))
        }.buttonStyle(.plain).help(store.tr(name)).accessibilityLabel(Text(store.tr(name)))
    }

    private func accentTitle(_ name:String) -> String {
        switch name {
        case "Theme": return store.local("Mặc định","Default")
        case "Teal": return store.local("Xanh ngọc","Teal")
        case "Gray": return store.local("Xám","Gray")
        case "Purple": return store.local("Tím","Purple")
        case "Blue": return store.local("Xanh dương","Blue")
        case "Green": return store.local("Xanh lá","Green")
        case "Orange": return store.local("Cam","Orange")
        case "Pink": return store.local("Hồng","Pink")
        default: return store.local("Tùy chỉnh","Custom")
        }
    }

    private func swatch(_ name:String) -> some View {
        let color = store.accentColor(for:name)
        let selected = store.accentName == name
        return Button {
            if store.accentName != name { store.accentName = name }
        } label: {
            ZStack {
                Circle().fill(color).frame(width:24,height:24)
                if selected {
                    Circle().strokeBorder(color,lineWidth:1.5).frame(width:30,height:30)
                    Image(systemName:"checkmark").font(.system(size:11,weight:.bold))
                        .foregroundStyle(store.accentCheckColor(color))
                }
            }.frame(width:32,height:32).contentShape(Rectangle())
        }.buttonStyle(.plain).help(accentTitle(name)).accessibilityLabel(Text(accentTitle(name)))
    }

    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Label(store.local("Giao diện","Appearance"),systemImage:"paintpalette").font(.headline)
                Spacer()
                Button {
                    store.theme = "Dark"
                    store.accentName = "Theme"
                } label: { Label(store.local("Đặt lại","Reset"),systemImage:"arrow.counterclockwise").font(.caption) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Text(store.local("Chế độ hiển thị","Display mode")).font(.subheadline.weight(.semibold))
            HStack(spacing:7) { ForEach(modes,id:\.self) { modeCard($0) } }
            Divider()
            HStack {
                VStack(alignment:.leading,spacing:3) {
                    Text(store.local("Màu nhấn","Accent color")).font(.subheadline.weight(.semibold))
                    Text(store.local("Áp dụng đồng nhất trên toàn ứng dụng","Used throughout the app")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength:4)
                Text(accentTitle(store.accentName)).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing:5) {
                ForEach(accents,id:\.self) { swatch($0) }
                OCPAccentColorWell(store:store).frame(width:32,height:32)
                Spacer(minLength:0)
            }
            Divider()
            DisclosureGroup(isExpanded:$expanded) {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:104),spacing:7)],spacing:7) {
                    ForEach(OCPTheme.names.filter{!modes.contains($0)},id:\.self) { name in
                        let p = OCPTheme.palette(name)
                        Button {
                            if store.theme != name { store.theme = name }
                        } label: {
                            HStack(spacing:4) {
                                Circle().fill(p.canvas).frame(width:12,height:12)
                                Circle().fill(p.accent).frame(width:12,height:12)
                                Text(store.tr(name)).font(.caption).lineLimit(1)
                                Spacer(minLength:0)
                                if store.theme == name { Image(systemName:"checkmark").font(.caption2) }
                            }.padding(7).foregroundStyle(OCPTheme.lightNames.contains(name) ? Color.black : Color.white)
                                .background(p.surface,in:RoundedRectangle(cornerRadius:7))
                                .overlay { RoundedRectangle(cornerRadius:7).strokeBorder(store.theme == name ? store.themeAccent : Color.clear,lineWidth:1.5) }
                        }.buttonStyle(.plain)
                    }
                }.padding(.top,7)
            } label: {
                HStack {
                    Text(store.local("Theme phối màu","More themes")).font(.caption.weight(.medium))
                    if !modes.contains(store.theme) {
                        Spacer()
                        Text(store.tr(store.theme)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
final class Store: ObservableObject {
    @Published var soundEnabled = UserDefaults.standard.object(forKey:"soundEnabled") as? Bool ?? true { didSet { defaults.set(soundEnabled,forKey:"soundEnabled"); if !soundEnabled { activeSounds.values.forEach { $0.stop() }; activeSounds.removeAll() }; controller?.configurePasteMonitor() } }
    @Published var soundTheme = UserDefaults.standard.string(forKey:"soundTheme") ?? "Minimal" { didSet { defaults.set(soundTheme,forKey:"soundTheme") } }
    @Published var soundVolume = UserDefaults.standard.object(forKey:"soundVolume") as? Double ?? 0.35 { didSet { defaults.set(soundVolume,forKey:"soundVolume") } }
    @Published var soundCopy = UserDefaults.standard.object(forKey:"soundCopy") as? Bool ?? true { didSet { defaults.set(soundCopy,forKey:"soundCopy") } }
    @Published var soundPaste = UserDefaults.standard.object(forKey:"soundPaste") as? Bool ?? true { didSet { defaults.set(soundPaste,forKey:"soundPaste"); controller?.configurePasteMonitor() } }
    @Published var soundDirect = UserDefaults.standard.object(forKey:"soundDirect") as? Bool ?? true { didSet { defaults.set(soundDirect,forKey:"soundDirect") } }
    @Published var soundSelectAll = UserDefaults.standard.object(forKey:"soundSelectAll") as? Bool ?? true { didSet { defaults.set(soundSelectAll,forKey:"soundSelectAll"); controller?.configurePasteMonitor() } }
    @Published var soundCut = UserDefaults.standard.object(forKey:"soundCut") as? Bool ?? true { didSet { defaults.set(soundCut,forKey:"soundCut"); controller?.configurePasteMonitor() } }
    @Published var pasteMonitorNotice = ""
    private var activeSounds: [ClipboardCue: NSSound] = [:]
    private var lastSoundTimes: [ClipboardCue: Double] = [:]
    static func migratePasteSoundDefaults(_ prefs: UserDefaults) {
        // Previous releases defaulted to off. Apply the new default once; later choices persist.
        guard !prefs.bool(forKey:"pasteSoundDefaultsV2") else { return }
        prefs.set(true,forKey:"soundPaste")
        prefs.set(true,forKey:"pasteSoundDefaultsV2")
    }
    func playCue(_ cue: ClipboardCue, preview: Bool = false) {
        if !preview {
            if cue == .copy, let cutTime = lastSoundTimes[.cut], ProcessInfo.processInfo.systemUptime-cutTime < 0.6 { return }
            guard soundEnabled, (cue == .copy ? soundCopy : cue == .paste ? soundPaste : cue == .direct ? soundDirect : cue == .selectAll ? soundSelectAll : soundCut) else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard now-(lastSoundTimes[cue] ?? -1) > 0.065 else { return }
            lastSoundTimes[cue] = now
        }
        let theme = ClipboardSound.themes.firstIndex(of:soundTheme) ?? 0
        let data = ClipboardSound.wave(theme:theme,cue:cue,volume:soundVolume)
        activeSounds[cue]?.stop()
        if let sound = NSSound(data:data) {
            activeSounds[cue] = sound
            sound.play()
        }
    }
    @Published var notes: [PinnedNote] = []
    var notesURL: URL { dir.appendingPathComponent("notes.json") }
    private var notesReadable = true
    private var pendingNotes: DispatchWorkItem?
    func loadNotes() {
        guard FileManager.default.fileExists(atPath: notesURL.path) else { return }
        do { notes = try JSONDecoder().decode([PinnedNote].self, from: Data(contentsOf: notesURL)) }
        catch { notesReadable = false; self.error = "Notes could not be read; original file retained: " + error.localizedDescription }
    }
    func saveNotes() {
        guard notesReadable else { return }
        pendingNotes?.cancel()
        let snapshot = notes, url = notesURL
        let work = DispatchWorkItem { [weak self] in
            do {
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            } catch {
                DispatchQueue.main.async { [weak self] in self?.error = "Notes: " + error.localizedDescription }
            }
        }
        pendingNotes = work; disk.asyncAfter(deadline: .now() + 0.35, execute: work)
    }
    func flushNotes() {
        guard notesReadable else { return }
        pendingNotes?.cancel()
        let snapshot = notes, url = notesURL
        disk.sync {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            }
        }
    }
    func newNote(_ clip: Clip? = nil) {
        guard notesReadable else { error = tr("Notes storage unavailable"); return }
        var n = PinnedNote()
        if let clip = clip {
            n.title = clip.title
            n.text = !clip.files.isEmpty ? clip.files.map(\.path).joined(separator: "\n") : clip.text
            if let data = clip.first(.png) ?? clip.first(.tiff) ?? clip.first(NSPasteboard.PasteboardType("public.jpeg")) {
                if data.count <= 10 * 1024 * 1024 { n.imageData = data }
                else { n.text += (n.text.isEmpty ? "" : "\n") + clip.summary; status = tr("Image too large for note") }
            }
            if n.text.isEmpty && n.imageData == nil { n.text = clip.summary }
        }
        notes.insert(n, at: 0); saveNotes(); controller?.showNote(n.id)
    }
    func editNote(_ id: UUID, _ edit: (inout PinnedNote) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        edit(&notes[i]); saveNotes()
    }
    func copyNote(_ id: UUID) {
        guard let n = notes.first(where: { $0.id == id }) else { return }
        if n.text.isEmpty, let data = n.imageData, let image = NSImage(data: data) {
            let pb = NSPasteboard.general; pb.clearContents(); let ok = pb.writeObjects([image]); lastChange = pb.changeCount; status = ok ? "Copied to clipboard" : "Copy failed"; if ok { playCue(.copy) }
        } else { copyTransformed(n.text) }
    }
    @Published var language = Store.initialLanguage(UserDefaults.standard.string(forKey: "language")) { didSet { defaults.set(language, forKey: "language") } }
    @Published var globalShortcuts = GlobalShortcut.load() { didSet { if let data = try? JSONEncoder().encode(globalShortcuts) { defaults.set(data, forKey: "globalShortcuts") } } }
    @Published var disabledShortcuts = Set(UserDefaults.standard.stringArray(forKey: "disabledShortcuts") ?? []) { didSet { defaults.set(Array(disabledShortcuts), forKey: "disabledShortcuts") } }
    var windowShortcutLabel: String { disabledShortcuts.contains("window") ? "—" : (globalShortcuts["window"]?.label ?? "⌃⌥V") }
    @Published var accentName = UserDefaults.standard.string(forKey: "accentName") ?? "Theme" { didSet { defaults.set(accentName, forKey: "accentName") } }
    static let vi: [String: String] = [
        "Sounds": "Âm thanh",
        "Enable sounds": "Bật âm thanh",
        "Sound theme": "Chủ đề âm thanh",
        "Sound volume": "Âm lượng",
        "Copy sound": "Âm sao chép",
        "Paste shortcut sound": "Âm phím tắt dán",
        "Direct paste sound": "Âm dán trực tiếp",
        "Listen": "Nghe thử",
        "Minimal": "Tối giản",
        "Mechanical": "Cơ học",
        "Digital": "Kỹ thuật số",
        "Water": "Giọt nước",
        "Bell": "Chuông nhẹ",
        "Wood": "Gõ gỗ",
        "Glass": "Thủy tinh",
        "Bubble": "Bong bóng",
        "Retro 8-bit": "Game 8-bit",
        "Soft Piano": "Piano nhẹ",
        "Marimba": "Marimba",
        "Crystal": "Pha lê",
        "Space": "Không gian",
        "Zen": "Thiền",
        "Typewriter": "Máy đánh chữ",
        "Camera": "Máy ảnh",
        "Rubber Pop": "Bật nảy",
        "Cyber": "Cyber",
        "Soft Chime": "Chuông gió",
        "Bamboo": "Ống tre",
        "Starship Console": "Bảng điều khiển tàu vũ trụ",
        "Warp Jump": "Nhảy siêu không gian",
        "Hologram": "Hologram",
        "Alien Signal": "Tín hiệu ngoài hành tinh",
        "Neon Grid": "Lưới neon",
        "Arcade Coin": "Xu arcade",
        "Pixel Quest": "Phiêu lưu pixel",
        "Combo Bonus": "Thưởng combo",
        "Tiny Robot": "Robot tí hon",
        "Synth Bass": "Bass điện tử",
        "Mechanical Keyboard": "Bàn phím cơ",
        "Film Shutter": "Màn trập phim",
        "Clockwork": "Bánh răng đồng hồ",
        "Magnetic Snap": "Chốt nam châm",
        "Ceramic Tap": "Gõ gốm",
        "Paper Fold": "Gấp giấy",
        "Rain on Glass": "Mưa trên kính",
        "Deep Ocean": "Đại dương sâu",
        "Bamboo Forest": "Rừng tre",
        "Firefly": "Đom đóm",
        "Velvet Rhodes": "Piano điện Rhodes",
        "Kalimba": "Đàn ngón Kalimba",
        "Harp Glissando": "Đàn hạc lướt",
        "Music Box": "Hộp nhạc",
        "Temple Bowl": "Chuông thiền",
        "Steel Tongue Drum": "Trống thép",
        "Luxury Chime": "Chuông sang trọng",
        "Magic Spark": "Tia phép thuật",
        "Cartoon Bounce": "Nảy hoạt hình",
        "Jelly Pop": "Thạch bật nảy",
        "Notes": "Ghi chú",
        "Pin note": "Ghim lên đầu",
        "Unpin": "Bỏ ghim",
        "Open floating window": "Mở trong cửa sổ nổi",
        "Edit content": "Sửa nội dung",
        "Edit clipping": "Sửa nội dung clipboard",
        "Editing saves plain text; original formatting will be removed.": "Khi lưu thay đổi, nội dung sẽ thành văn bản thuần và mất định dạng cũ.",
        "Unable to save edited content; it may duplicate another item.": "Không lưu được nội dung sửa; có thể bị trùng với mục khác.",
        "Content saved": "Đã lưu nội dung",
        "Pinned to top": "Đã ghim lên đầu",
        "Unpinned": "Đã bỏ ghim",
        "New note": "Ghi chú mới",
        "Note title": "Tiêu đề ghi chú",
        "Note color": "Màu ghi chú",
        "Keep on top": "Luôn nổi",
        "Hide note": "Ẩn ghi chú",
        "Delete note": "Xóa ghi chú",
        "Delete this note?": "Xóa ghi chú này?",
        "No notes yet": "Chưa có ghi chú",
        "Show note": "Mở ghi chú",
        "Notes storage unavailable": "Không thể truy cập dữ liệu ghi chú",
        "Image too large for note": "Ảnh quá lớn để ghim vào ghi chú (tối đa 10 MB)",
        "Yellow": "Vàng",
        "Mint": "Xanh bạc hà",
        "Blue note": "Xanh dương",
        "Pink note": "Hồng",
        "Purple note": "Tím",
        "White": "Trắng",
        "All": "Tất cả",
        "Favorites": "Yêu thích",
        "Queue": "Hàng đợi",
        "All types": "Mọi loại",
        "Text": "Văn bản",
        "Rich text": "Văn bản định dạng",
        "Image": "Hình ảnh",
        "Files": "Tệp",
        "Other": "Khác",
        "Copy": "Sao chép",
        "Paste": "Dán",
        "Preview": "Xem trước",
        "Favorite": "Yêu thích",
        "Direct paste": "Dán trực tiếp",
        "Paste as plain text": "Dán văn bản thuần",
        "Remove favorite": "Bỏ yêu thích",
        "Add favorite": "Thêm yêu thích",
        "Rename": "Đổi tên",
        "Add to serial queue": "Thêm vào hàng đợi",
        "Delete": "Xóa",
        "Resume capture": "Tiếp tục ghi",
        "Pause capture": "Tạm dừng ghi",
        "Settings": "Cài đặt",
        "Search clipboard…": "Tìm trong clipboard…",
        "Paste next": "Dán tiếp",
        "Clear": "Xóa hết",
        "No clippings yet": "Chưa có lịch sử",
        "No matching clippings": "Không tìm thấy kết quả",
        "Copy text, an image or files to get started.": "Sao chép văn bản, hình ảnh hoặc tệp để bắt đầu.",
        "Try another search or filter.": "Thử từ khóa hoặc bộ lọc khác.",
        "Paused": "Đã tạm dừng",
        "Focus search": "Tìm kiếm",
        "Rename selected": "Đổi tên mục đã chọn",
        "Delete selected": "Xóa mục đã chọn",
        "Clear non-favorites": "Xóa mục thường (giữ ghim và yêu thích)",
        "Quit Open Clipboard Pro": "Thoát Open Clipboard Pro",
        "Rename clipping": "Đổi tên mục",
        "Label": "Tên",
        "Cancel": "Hủy",
        "Save": "Lưu",
        "Delete selected clippings?": "Xóa các mục đã chọn?",
        "Clear non-favorite history?": "Xóa lịch sử thường? Mục ghim và yêu thích được giữ lại.",
        "Done": "Xong",
        "Reveal": "Hiện trong Finder",
        "Open": "Mở",
        "History limit": "Giới hạn lịch sử",
        "Unlimited": "Không giới hạn",
        "Paste text without formatting": "Dán văn bản không định dạng",
        "Double-click to paste": "Bấm đúp để dán",
        "Launch at login": "Khởi động cùng macOS",
        "Keep window on top": "Luôn nổi trên cửa sổ khác",
        "Favorites do not count against the history limit.": "Mục yêu thích không tính vào giới hạn lịch sử.",
        "General": "Chung",
        "Theme": "Giao diện",
        "Row height": "Chiều cao dòng",
        "Window opacity": "Độ trong suốt",
        "Appearance": "Hiển thị",
        "Open window: ⌃⌥": "Mở cửa sổ: ⌃⌥",
        "Enable 20 quick-paste shortcuts": "Bật 20 phím dán nhanh",
        "Open Accessibility settings": "Mở cài đặt Trợ năng",
        "Accessibility is only required for direct paste.": "Chỉ cần Trợ năng khi dán trực tiếp.",
        "Shortcuts": "Phím tắt",
        "Ignore concealed, transient and Handoff data": "Bỏ qua dữ liệu ẩn, tạm thời và Handoff",
        "Ignored application bundle IDs (comma separated)": "ID ứng dụng loại trừ (cách nhau bằng dấu phẩy)",
        "Clipboard history is saved locally in your user account. Sensitive data may not be marked by its source application; pause recording before copying secrets. Backups and sync files are not encrypted by this app.": "Lịch sử được lưu cục bộ. Ứng dụng nguồn có thể không đánh dấu dữ liệu nhạy cảm; hãy tạm dừng trước khi sao chép bí mật. Bản sao lưu và tệp đồng bộ không được ứng dụng mã hóa.",
        "Privacy": "Riêng tư",
        "Backup & optional folder sync": "Sao lưu và đồng bộ thư mục",
        "Export backup": "Xuất bản sao lưu",
        "Import backup": "Nhập bản sao lưu",
        "Select a folder in iCloud Drive or another trusted file-sync service on each Mac. Favorites only by default. No automatic upload without choosing a folder.": "Chọn thư mục iCloud Drive hoặc dịch vụ đồng bộ tin cậy trên từng Mac. Mặc định chỉ đồng bộ mục yêu thích. Không tự tải lên khi chưa chọn thư mục.",
        "Sync disabled": "Tắt đồng bộ",
        "Sync entire history (including potentially sensitive contents)": "Đồng bộ toàn bộ lịch sử (có thể chứa dữ liệu nhạy cảm)",
        "Choose folder…": "Chọn thư mục…",
        "Sync now": "Đồng bộ ngay",
        "Disable": "Tắt",
        "Data": "Dữ liệu",
        "System": "Hệ thống",
        "Light": "Sáng",
        "Dark": "Tối",
        "AMOLED": "AMOLED",
        "Ocean": "Đại dương",
        "Forest": "Rừng xanh",
        "Lavender": "Oải hương",
        "Rose": "Hồng",
        "Amber": "Hổ phách",
        "Graphite": "Than chì",
        "Resume recording": "Tiếp tục ghi",
        "Pause recording": "Tạm dừng ghi",
        "Quit": "Thoát",
        "Ready": "Sẵn sàng",
        "Copied to clipboard": "Đã sao chép",
        "Copy failed": "Sao chép thất bại",
        "Queue is empty": "Hàng đợi trống",
        "Backup exported": "Đã xuất bản sao lưu",
        "Backup imported": "Đã nhập bản sao lưu",
        "Paste sent": "Đã gửi lệnh dán",
        "Newest": "Mới nhất",
        "Oldest": "Cũ nhất",
        "A–Z": "A–Z",
        "Any application": "Mọi ứng dụng",
        "Today": "Hôm nay",
        "Any time": "Mọi thời điểm",
        "Last 7 days": "7 ngày qua",
        "Copy trimmed text": "Sao chép văn bản đã bỏ khoảng trắng",
        "Copy uppercase": "Sao chép chữ in hoa",
        "Copy lowercase": "Sao chép chữ thường",
        "Compact sidebar": "Thu gọn sidebar",
        "Language": "Ngôn ngữ",
        "Custom accent": "Màu nhấn tùy chọn",
        "Open Clipboard Pro 0.2.0 • Native macOS • All features unlocked": "Open Clipboard Pro 0.2.0 • Native macOS • Mở toàn bộ tính năng"
    ]
    static let localeNames=[("vi","Tiếng Việt"),("en","English"),("zh-CN","简体中文"),("ja","日本語"),("ko","한국어"),("ru","Русский"),("es","Español"),("fr","Français")]
    static func migrateLanguageDefault(_ prefs: UserDefaults) {
        guard !prefs.bool(forKey:"vietnameseDefaultV1") else { return }
        if prefs.string(forKey:"language") == "en" { prefs.set("vi",forKey:"language") }
        prefs.set(true,forKey:"vietnameseDefaultV1")
    }
    static func initialLanguage(_ saved: String?) -> String { localeNames.contains { $0.0 == saved } ? (saved ?? "vi") : "vi" }
    private static let extraLanguages=["zh-CN","ja","ko","ru","es","fr"]
    private static let localizedCore:[String:[String]]=[
        "All": ["全部","すべて","전체","Все","Todos","Tout"],
        "Favorites": ["收藏","お気に入り","즐겨찾기","Избранное","Favoritos","Favoris"],
        "Queue": ["队列","キュー","대기열","Очередь","Cola","File d’attente"],
        "Copy": ["复制","コピー","복사","Копировать","Copiar","Copier"],
        "Paste": ["粘贴","貼り付け","붙여넣기","Вставить","Pegar","Coller"],
        "Direct paste": ["直接粘贴","直接貼り付け","직접 붙여넣기","Прямая вставка","Pegar directamente","Coller directement"],
        "Preview": ["预览","プレビュー","미리보기","Предпросмотр","Vista previa","Aperçu"],
        "Favorite": ["收藏","お気に入り","즐겨찾기","Избранное","Favorito","Favori"],
        "Pin to top": ["置顶","先頭に固定","상단 고정","Закрепить сверху","Fijar arriba","Épingler en haut"],
        "Unpin": ["取消置顶","固定を解除","고정 해제","Открепить","Desfijar","Désépingler"],
        "Open floating window": ["打开浮动窗口","フローティングウィンドウ","플로팅 창 열기","Плавающее окно","Abrir ventana flotante","Ouvrir la fenêtre flottante"],
        "Edit content": ["编辑内容","内容を編集","내용 편집","Редактировать","Editar contenido","Modifier le contenu"],
        "Settings": ["设置","設定","설정","Настройки","Ajustes","Paramètres"],
        "General": ["常规","一般","일반","Общие","General","Général"],
        "Appearance": ["外观","外観","모양","Внешний вид","Apariencia","Apparence"],
        "Sounds": ["声音","サウンド","소리","Звуки","Sonidos","Sons"],
        "Shortcuts": ["快捷键","ショートカット","단축키","Горячие клавиши","Atajos","Raccourcis"],
        "Privacy": ["隐私","プライバシー","개인정보","Конфиденциальность","Privacidad","Confidentialité"],
        "Data": ["数据","データ","데이터","Данные","Datos","Données"],
        "Language": ["语言","言語","언어","Язык","Idioma","Langue"],
        "Search clipboard…": ["搜索剪贴板…","クリップボードを検索…","클립보드 검색…","Поиск в буфере…","Buscar en el portapapeles…","Rechercher dans le presse-papiers…"],
        "All types": ["所有类型","すべての種類","모든 유형","Все типы","Todos los tipos","Tous les types"],
        "Text": ["文本","テキスト","텍스트","Текст","Texto","Texte"],
        "Rich text": ["富文本","リッチテキスト","서식 있는 텍스트","Форматированный текст","Texto enriquecido","Texte enrichi"],
        "Image": ["图片","画像","이미지","Изображение","Imagen","Image"],
        "Files": ["文件","ファイル","파일","Файлы","Archivos","Fichiers"],
        "Other": ["其他","その他","기타","Другое","Otro","Autre"],
        "Newest": ["最新","新しい順","최신순","Сначала новые","Más recientes","Plus récents"],
        "Oldest": ["最早","古い順","오래된 순","Сначала старые","Más antiguos","Plus anciens"],
        "Any application": ["所有应用","すべてのアプリ","모든 앱","Все приложения","Todas las aplicaciones","Toutes les applications"],
        "Any time": ["所有时间","すべての期間","모든 기간","За всё время","Cualquier fecha","Toute date"],
        "Today": ["今天","今日","오늘","Сегодня","Hoy","Aujourd’hui"],
        "Last 7 days": ["过去7天","過去7日間","최근 7일","Последние 7 дней","Últimos 7 días","7 derniers jours"],
        "Delete": ["删除","削除","삭제","Удалить","Eliminar","Supprimer"],
        "Cancel": ["取消","キャンセル","취소","Отмена","Cancelar","Annuler"],
        "Save": ["保存","保存","저장","Сохранить","Guardar","Enregistrer"],
        "Done": ["完成","完了","완료","Готово","Listo","Terminé"],
        "Close": ["关闭","閉じる","닫기","Закрыть","Cerrar","Fermer"],
        "Quit": ["退出","終了","종료","Выход","Salir","Quitter"],
        "Notes": ["便签","メモ","메모","Заметки","Notas","Notes"],
        "New note": ["新建便签","新規メモ","새 메모","Новая заметка","Nueva nota","Nouvelle note"],
        "Note title": ["便签标题","メモのタイトル","메모 제목","Заголовок заметки","Título de nota","Titre de note"],
        "Delete note": ["删除便签","メモを削除","메모 삭제","Удалить заметку","Eliminar nota","Supprimer la note"],
        "Rename": ["重命名","名前を変更","이름 변경","Переименовать","Renombrar","Renommer"],
        "Select all": ["全选","すべて選択","모두 선택","Выбрать всё","Seleccionar todo","Tout sélectionner"],
        "Deselect all": ["取消全选","選択を解除","모두 해제","Снять выбор","Deseleccionar todo","Tout désélectionner"],
        "Select multiple to delete…": ["选择多项删除…","複数項目を削除…","여러 항목 삭제…","Выбрать для удаления…","Seleccionar varios para eliminar…","Sélectionner plusieurs éléments…"],
        "Paste all": ["全部粘贴","すべて貼り付け","모두 붙여넣기","Вставить всё","Pegar todo","Tout coller"],
        "Enable sounds": ["启用声音","サウンドを有効にする","소리 사용","Включить звуки","Activar sonidos","Activer les sons"],
        "Sound theme": ["声音主题","サウンドテーマ","소리 테마","Звуковая тема","Tema de sonido","Thème sonore"],
        "Sound volume": ["音量","音量","볼륨","Громкость","Volumen","Volume"],
        "Copy sound": ["复制声音","コピー音","복사 소리","Звук копирования","Sonido de copia","Son de copie"],
        "Paste shortcut sound": ["粘贴快捷键声音","貼り付けショートカット音","붙여넣기 단축키 소리","Звук вставки","Sonido de atajo de pegado","Son du raccourci de collage"],
        "Direct paste sound": ["直接粘贴声音","直接貼り付け音","직접 붙여넣기 소리","Звук прямой вставки","Sonido de pegado directo","Son de collage direct"],
        "Listen": ["试听","試聴","미리 듣기","Прослушать","Escuchar","Écouter"],
        "Theme": ["主题","テーマ","테마","Тема","Tema","Thème"],
        "Light": ["浅色","ライト","밝게","Светлая","Claro","Clair"],
        "Dark": ["深色","ダーク","어둡게","Тёмная","Oscuro","Sombre"],
        "System": ["系统","システム","시스템","Системная","Sistema","Système"],
        "Custom accent": ["自定义强调色","アクセント色","강조 색상","Акцентный цвет","Color de acento","Couleur d’accent"],
        "Custom color": ["自定义颜色","カスタムカラー","사용자 지정 색상","Свой цвет","Color personalizado","Couleur personnalisée"],
        "Personal wallpaper": ["个性壁纸","個人用壁紙","개인 배경 이미지","Свои обои","Fondo personal","Fond personnalisé"],
        "Choose image…": ["选择图片…","画像を選択…","이미지 선택…","Выбрать изображение…","Elegir imagen…","Choisir une image…"],
        "Remove image": ["移除图片","画像を削除","이미지 제거","Удалить изображение","Quitar imagen","Supprimer l’image"],
        "History limit": ["历史记录上限","履歴の上限","기록 한도","Лимит истории","Límite del historial","Limite de l’historique"],
        "Unlimited": ["无限制","無制限","무제한","Без ограничений","Sin límite","Illimité"],
        "Row height": ["行高","行の高さ","행 높이","Высота строки","Altura de fila","Hauteur de ligne"],
        "Window opacity": ["窗口不透明度","ウィンドウの不透明度","창 불투명도","Непрозрачность окна","Opacidad de ventana","Opacité de la fenêtre"],
        "Keep window on top": ["窗口置顶","常に手前に表示","항상 위에 표시","Поверх других окон","Mantener encima","Toujours au premier plan"],
        "Show menu bar icon": ["显示菜单栏图标","メニューバーアイコンを表示","메뉴 막대 아이콘 표시","Показывать значок меню","Mostrar icono de menú","Afficher l’icône de menu"],
        "Hide tray icon": ["隐藏托盘图标","トレイアイコンを隠す","트레이 아이콘 숨기기","Скрыть значок в трее","Ocultar icono de bandeja","Masquer l’icône de notification"],
        "Show tray icon": ["显示托盘图标","トレイアイコンを表示","트레이 아이콘 표시","Показать значок в трее","Mostrar icono de bandeja","Afficher l’icône de notification"],
        "Pair Wi-Fi / LAN": ["Wi-Fi / 局域网配对","Wi-Fi / LAN ペアリング","Wi-Fi / LAN 페어링","Сопряжение Wi-Fi / LAN","Emparejar Wi-Fi / LAN","Associer Wi-Fi / LAN"],
        "Pair over Wi-Fi / LAN": ["Wi-Fi / 局域网配对","Wi-Fi / LAN ペアリング","Wi-Fi / LAN 페어링","Сопряжение Wi-Fi / LAN","Emparejar Wi-Fi / LAN","Associer Wi-Fi / LAN"],
        "Allow pairing": ["允许配对","ペアリングを許可","페어링 허용","Разрешить сопряжение","Permitir emparejar","Autoriser l’association"],
        "Scan devices": ["扫描设备","デバイスを検索","기기 검색","Поиск устройств","Buscar dispositivos","Rechercher les appareils"],
        "Connect": ["连接","接続","연결","Подключиться","Conectar","Connecter"],
        "6-digit code": ["六位数字代码","6桁のコード","6자리 코드","6-значный код","Código de 6 dígitos","Code à 6 chiffres"],
        "Confirm code": ["确认代码","コードを確認","코드 확인","Подтвердить код","Confirmar código","Confirmer le code"],
        "Forget device": ["忘记设备","デバイスを削除","기기 지우기","Забыть устройство","Olvidar dispositivo","Oublier l’appareil"],
        "Automatic image/file limit": ["图片/文件自动传输上限","画像・ファイルの自動転送上限","이미지/파일 자동 전송 한도","Лимит автопередачи файлов","Límite automático de imagen/archivo","Limite automatique image/fichier"],
        "Connected · Live sync": ["已连接 · 实时同步","接続済み・同期中","연결됨 · 실시간 동기화","Подключено · Синхронизация","Conectado · Sincronización","Connecté · Synchronisation"],
        "Paired · Reconnecting": ["已配对 · 正在重连","ペアリング済み・再接続中","페어링됨 · 재연결 중","Сопряжено · Переподключение","Emparejado · Reconectando","Associé · Reconnexion"],
        "Export backup": ["导出备份","バックアップを書き出す","백업 내보내기","Экспорт копии","Exportar copia","Exporter la sauvegarde"],
        "Import backup": ["导入备份","バックアップを読み込む","백업 가져오기","Импорт копии","Importar copia","Importer la sauvegarde"],
        "Sync now": ["立即同步","今すぐ同期","지금 동기화","Синхронизировать","Sincronizar ahora","Synchroniser maintenant"],
        "Ready": ["就绪","準備完了","준비 완료","Готово","Listo","Prêt"],
        "Copied": ["已复制","コピー済み","복사됨","Скопировано","Copiado","Copié"],
        "Copied to clipboard": ["已复制","コピー済み","복사됨","Скопировано","Copiado","Copié"],
        "Paused": ["已暂停","一時停止中","일시 중지","Приостановлено","En pausa","En pause"],
        "Recording": ["正在记录","記録中","기록 중","Запись","Grabando","Enregistrement"],
        "Paste next": ["粘贴下一项","次を貼り付け","다음 붙여넣기","Вставить следующее","Pegar siguiente","Coller le suivant"],
        "Clear queue": ["清空队列","キューを消去","대기열 지우기","Очистить очередь","Vaciar cola","Vider la file"],
        "Clear history": ["清空历史","履歴を消去","기록 지우기","Очистить историю","Borrar historial","Effacer l’historique"],
        "Open clipboard": ["打开剪贴板","クリップボードを開く","클립보드 열기","Открыть буфер","Abrir portapapeles","Ouvrir le presse-papiers"],
        "Single click to paste directly": ["单击直接粘贴","クリックで直接貼り付け","한 번 클릭해 직접 붙여넣기","Вставка одним щелчком","Pegar con un clic","Coller d’un clic"],
        "Plain text": ["纯文本","プレーンテキスト","일반 텍스트","Простой текст","Texto sin formato","Texte brut"],
        "Paste as plain text": ["粘贴纯文本","プレーンテキストで貼り付け","일반 텍스트로 붙여넣기","Вставить без форматирования","Pegar sin formato","Coller sans mise en forme"],
        "Add to queue": ["添加到队列","キューに追加","대기열에 추가","Добавить в очередь","Añadir a cola","Ajouter à la file"],
        "Clear": ["清除","消去","지우기","Очистить","Limpiar","Effacer"],
        "Open": ["打开","開く","열기","Открыть","Abrir","Ouvrir"],
        "Remove": ["移除","削除","제거","Удалить","Quitar","Retirer"],
        "Move up": ["上移","上へ","위로","Вверх","Subir","Monter"],
        "Move down": ["下移","下へ","아래로","Вниз","Bajar","Descendre"],
        "Always on top": ["始终置顶","常に手前","항상 위에","Поверх окон","Siempre encima","Toujours au premier plan"],
        "Minimal": ["极简","ミニマル","미니멀","Минимализм","Minimalista","Minimaliste"],
        "Mechanical": ["机械","メカニカル","기계식","Механика","Mecánico","Mécanique"],
        "Digital": ["数字","デジタル","디지털","Цифровой","Digital","Numérique"],
        "Water": ["水滴","水滴","물방울","Вода","Agua","Eau"],
        "Bell": ["铃声","ベル","벨","Колокольчик","Campana","Cloche"],
        "Wood": ["木头","木","나무","Дерево","Madera","Bois"],
        "Glass": ["玻璃","ガラス","유리","Стекло","Cristal","Verre"],
        "Bubble": ["气泡","泡","거품","Пузырь","Burbuja","Bulle"],
        "Soft Piano": ["柔和钢琴","ソフトピアノ","부드러운 피아노","Мягкое пианино","Piano suave","Piano doux"],
        "Crystal": ["水晶","クリスタル","크리스털","Кристалл","Cristal","Cristal"],
        "Space": ["太空","宇宙","우주","Космос","Espacio","Espace"],
        "Zen": ["禅","禅","선","Дзен","Zen","Zen"],
        "Typewriter": ["打字机","タイプライター","타자기","Печатная машинка","Máquina de escribir","Machine à écrire"],
        "Camera": ["相机","カメラ","카메라","Камера","Cámara","Appareil photo"],
        "Bamboo": ["竹子","竹","대나무","Бамбук","Bambú","Bambou"],
        "System interface sounds": ["系统界面声音","システム操作音","시스템 효과음","Звуки интерфейса","Sonidos de interfaz","Sons de l’interface"],
        "Disable interface sounds": ["关闭界面声音","操作音を無効化","효과음 끄기","Отключить звуки","Desactivar sonidos","Désactiver les sons"],
        "Enable again": ["重新启用","再度有効化","다시 켜기","Включить снова","Volver a activar","Réactiver"],
        "Open Sound settings": ["打开声音设置","サウンド設定を開く","소리 설정 열기","Открыть настройки звука","Abrir ajustes de sonido","Ouvrir les paramètres audio"],
        "Pin note": ["置顶","先頭に固定","상단 고정","Закрепить сверху","Fijar arriba","Épingler en haut"],
        "Search clipboard...": ["搜索剪贴板…","クリップボードを検索…","클립보드 검색…","Поиск в буфере…","Buscar en el portapapeles…","Rechercher dans le presse-papiers…"],
        "Add to serial queue": ["添加到队列","キューに追加","대기열에 추가","Добавить в очередь","Añadir a cola","Ajouter à la file"],
        "Select multiple to delete": ["选择多项删除…","複数項目を削除…","여러 항목 삭제…","Выбрать для удаления…","Seleccionar varios para eliminar…","Sélectionner plusieurs éléments…"],
        "Files / folders": ["文件","ファイル","파일","Файлы","Archivos","Fichiers"],
        "Rich content": ["富文本","リッチテキスト","서식 있는 텍스트","Форматированный текст","Texto enriquecido","Texte enrichi"],
        "Hide menu bar icon": ["隐藏托盘图标","トレイアイコンを隠す","트레이 아이콘 숨기기","Скрыть значок в трее","Ocultar icono de bandeja","Masquer l’icône de notification"],
        "Paste text without formatting": ["粘贴纯文本","プレーンテキストで貼り付け","일반 텍스트로 붙여넣기","Вставить без форматирования","Pegar sin formato","Coller sans mise en forme"],
        "Choose wallpaper…": ["选择图片…","画像を選択…","이미지 선택…","Выбрать изображение…","Elegir imagen…","Choisir une image…"],
        "Remove wallpaper": ["移除图片","画像を削除","이미지 제거","Удалить изображение","Quitar imagen","Supprimer l’image"]
    ]
    func tr(_ value: String) -> String { if language=="vi"{return Self.vi[value] ?? value};if let i=Self.extraLanguages.firstIndex(of:language),let row=Self.localizedCore[value]{return row[i]};return value }
    func local(_ vi:String,_ en:String)->String{language=="vi" ? vi:tr(en)}
    func copyTransformed(_ value: String) {
        let pb = NSPasteboard.general; pb.clearContents(); let ok = pb.setString(value, forType: .string); lastChange = pb.changeCount; status = ok ? "Copied to clipboard" : "Copy failed"; if ok { playCue(.copy) }
    }
    @Published var customRGB = UserDefaults.standard.array(forKey:"customRGB") as? [Double] ?? [0.737,0.486,1] { didSet { defaults.set(customRGB,forKey:"customRGB") } }
    @Published var wallpaperImage: NSImage?
    @Published var wallpaperOpacity = UserDefaults.standard.object(forKey:"wallpaperOpacity") as? Double ?? 0.22 {didSet{defaults.set(wallpaperOpacity,forKey:"wallpaperOpacity")}}
    var wallpaperURL: URL {dir.appendingPathComponent("wallpaper.jpg")}
    func loadWallpaper(){wallpaperImage=NSImage(contentsOf:wallpaperURL)}
    func chooseWallpaper(){
        let p=NSOpenPanel();p.allowedContentTypes=[.image];p.allowsMultipleSelection=false
        guard p.runModal() == .OK, let url=p.url else{return}
        do {
            let size=(try url.resourceValues(forKeys:[.fileSizeKey])).fileSize ?? 0
            guard size>0,size<=40*1024*1024,let src=CGImageSourceCreateWithURL(url as CFURL,nil),
                  let img=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1800] as CFDictionary),
                  let data=NSBitmapImageRep(cgImage:img).representation(using:.jpeg,properties:[.compressionFactor:0.85]) else{throw CocoaError(.fileReadCorruptFile)}
            try data.write(to:wallpaperURL,options:.atomic);loadWallpaper()
        } catch {self.error=error.localizedDescription}
    }
    func removeWallpaper(){do {if FileManager.default.fileExists(atPath:wallpaperURL.path){try FileManager.default.removeItem(at:wallpaperURL)};wallpaperImage=nil}catch{self.error=error.localizedDescription}}
    @Published var systemEffectsNotice = ""
    @Published var systemEffectsBusy = false
    func changeSystemEffects(_ enabled:Bool){
        guard !systemEffectsBusy else{return}
        systemEffectsBusy=true
        let p=Process();p.executableURL=URL(fileURLWithPath:"/usr/bin/defaults");p.arguments=["write","com.apple.systemsound","com.apple.sound.uiaudio.enabled","-int",enabled ? "1":"0"]
        p.terminationHandler={ [weak self] process in
            let ok=process.terminationStatus==0
            DispatchQueue.main.async {
                guard let self=self else{return}
                self.systemEffectsBusy=false
                self.systemEffectsNotice=ok ? (self.language=="vi" ? "Đã ghi tùy chọn âm giao diện; kiểm tra trong cài đặt hệ thống.":"Interface sound preference saved; check System Settings.") : (self.language=="vi" ? "Không đổi được âm giao diện.":"Could not change system effects")
            }
        }
        do {try p.run()}catch{systemEffectsBusy=false;systemEffectsNotice=error.localizedDescription}
    }
    func applyCustomAccent(_ rgb:[Double]) {
        guard rgb.count==3, rgb.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else{return}
        if customRGB != rgb {customRGB=rgb}
        if accentName != "Custom" {accentName="Custom"}
    }
    var themeAccent: Color { accentColor(for:accentName) }
    func accentColor(for name:String) -> Color {
        if name=="Custom", customRGB.count==3, customRGB.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) {
            return Color(red:customRGB[0],green:customRGB[1],blue:customRGB[2])
        }
        switch name {
        case "Purple": return OCPTheme.color(0xBC7CFF)
        case "Blue": return OCPTheme.color(0x599BF4)
        case "Teal": return OCPTheme.color(0x42B9AE)
        case "Green": return OCPTheme.color(0x69B879)
        case "Orange": return OCPTheme.color(0xE6A15E)
        case "Pink": return OCPTheme.color(0xDD80AC)
        case "Gray": return OCPTheme.color(0x9297A3)
        default: return OCPTheme.palette(theme,light:NSApp.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua).accent
        }
    }
    func accentCheckColor(_ color:Color) -> Color {
        guard let c=NSColor(color).usingColorSpace(.sRGB) else{return .white}
        func linear(_ v:CGFloat) -> CGFloat { v <= 0.04045 ? v/12.92 : pow((v+0.055)/1.055,2.4) }
        let luminance=0.2126*linear(c.redComponent)+0.7152*linear(c.greenComponent)+0.0722*linear(c.blueComponent)
        return luminance > 0.179 ? .black : .white
    }
    private(set) var historyRevision: UInt64 = 0
    @Published var clips: [Clip] = [] { didSet { historyRevision &+= 1 } }
    @Published private(set) var queue: [UUID] = [] { didSet { saveQueues(); if queue.isEmpty { queuePasteMode = false } } }
    @Published private(set) var savedQueues: [SavedPasteQueue] = [] { didSet { saveQueues() } }
    @Published var queuePasteMode = false { didSet { if oldValue != queuePasteMode { controller?.configureQueuePasteTap() } } }
    @Published private(set) var queuePastePending = false
    private var queuesReadable = true
    private var loadingQueues = false
    private var queuesURL: URL { dir.appendingPathComponent("paste-queues.json") }
    private var protectedQueueIDs: Set<UUID> { Set(queue + savedQueues.flatMap(\.items)) }
    func loadQueues() {
        guard FileManager.default.fileExists(atPath: queuesURL.path) else { return }
        loadingQueues = true; defer { loadingQueues = false }
        do {
            let state = try JSONDecoder().decode(PasteQueueState.self, from: Data(contentsOf: queuesURL))
            queue = Self.uniqueQueue(state.pending)
            savedQueues = state.saved.map { SavedPasteQueue(id:$0.id, name:$0.name, items:Self.uniqueQueue($0.items)) }
            if historyReadable { reconcileQueues() }
        } catch { queuesReadable = false; self.error = "Original queue file retained: \(error.localizedDescription)" }
    }
    func saveQueues() {
        guard queuesReadable, !loadingQueues else { return }
        do {
            try JSONEncoder().encode(PasteQueueState(pending:queue,saved:savedQueues)).write(to:queuesURL,options:.atomic)
            try? FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:queuesURL.path)
        } catch { self.error = "Queue save failed: \(error.localizedDescription)" }
    }
    static func uniqueQueue(_ ids:[UUID]) -> [UUID] { var seen = Set<UUID>(); return ids.filter { seen.insert($0).inserted } }
    func reconcileQueues() {
        guard historyReadable else { return }
        let valid = Set(clips.map(\.id))
        let pending = queue.filter { valid.contains($0) }
        if pending != queue { queue = pending }
        let saved = savedQueues.map { SavedPasteQueue(id:$0.id,name:$0.name,items:$0.items.filter{valid.contains($0)}) }
        if saved != savedQueues { savedQueues = saved }
    }
    func removeFromQueue(_ ids:Set<UUID>) { guard !queuePastePending else{return};queue.removeAll{ids.contains($0)} }
    func clearQueue() { guard !queuePastePending else{return};queue = [] }
    func moveQueue(from:IndexSet,to:Int) { guard !queuePastePending else{return};queue.move(fromOffsets:from,toOffset:to) }
    func saveQueueSet(_ name:String) {
        let name = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,!queue.isEmpty,!queuePastePending else{return}
        flush()
        if let i = savedQueues.firstIndex(where:{$0.name == name}) { savedQueues[i].items = queue }
        else { savedQueues.append(SavedPasteQueue(id:UUID(),name:name,items:queue)) }
    }
    func restoreQueueSet(_ id:UUID) {
        guard !queuePastePending,let set = savedQueues.first(where:{$0.id == id}) else{return}
        queuePasteMode = false;queue = set.items;reconcileQueues()
    }
    func renameQueueSet(_ id:UUID,_ name:String) {
        let name = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,let i=savedQueues.firstIndex(where:{$0.id==id}),!savedQueues.contains(where:{$0.id != id && $0.name == name}) else{return}
        savedQueues[i].name = name
    }
    func deleteQueueSet(_ id:UUID) { savedQueues.removeAll{$0.id==id} }
    func prepareQueuePaste() -> UUID? {
        guard !queuePastePending else{return nil}
        reconcileQueues()
        guard let id=queue.first,let clip=clips.first(where:{$0.id==id}),copy(clip,feedback:false) else{return nil}
        return id
    }
    func finishQueuePaste(_ id:UUID) { if queue.first == id { queue.removeFirst() } }

    @Published var paused = false {didSet{ocp_live_pause(paused ? 1:0)}}
    @Published var status = "Ready"
    @Published var error: String? = nil
    @Published var limit = UserDefaults.standard.object(forKey: "limit") as? Int ?? 1000 { didSet { defaults.set(limit, forKey: "limit"); prune(); save() } }
    @Published var singleClickPaste = UserDefaults.standard.bool(forKey: "singleClickPaste") { didSet { defaults.set(singleClickPaste, forKey: "singleClickPaste") } }
    @Published var plain = UserDefaults.standard.bool(forKey: "plain") { didSet { defaults.set(plain, forKey: "plain") } }
    @Published var showMenuBarIcon = UserDefaults.standard.object(forKey:"showMenuBarIcon") as? Bool ?? true { didSet { defaults.set(showMenuBarIcon,forKey:"showMenuBarIcon"); controller?.updateMenuBarVisibility() } }
    @Published var floating = UserDefaults.standard.object(forKey: "floating") as? Bool ?? true { didSet { defaults.set(floating, forKey: "floating"); controller?.updateFloatingLevel() } }
    @Published var skipPrivate = UserDefaults.standard.object(forKey: "skipPrivate") as? Bool ?? true { didSet { defaults.set(skipPrivate, forKey: "skipPrivate") } }
    @Published var ignored = UserDefaults.standard.string(forKey: "ignored") ?? "com.agilebits.onepassword7,com.1password.1password,com.bitwarden.desktop,com.apple.keychainaccess,com.apple.Passwords" { didSet { defaults.set(ignored, forKey: "ignored") } }
    @Published var theme = UserDefaults.standard.string(forKey: "theme") ?? "Dark" { didSet { defaults.set(theme, forKey: "theme") } }
    @Published var rowSize = UserDefaults.standard.object(forKey: "rowSize") as? Double ?? 66 { didSet { defaults.set(rowSize, forKey: "rowSize") } }
    @Published var fontSize = UserDefaults.standard.object(forKey: "fontSize") as? Double ?? 14 { didSet { defaults.set(fontSize, forKey: "fontSize") } }
    @Published var opacity = UserDefaults.standard.object(forKey: "opacity") as? Double ?? 1 { didSet { defaults.set(opacity, forKey: "opacity"); controller?.window.alphaValue = opacity } }
    @Published var quickKeys = UserDefaults.standard.object(forKey: "quickKeys") as? Bool ?? true { didSet { defaults.set(quickKeys, forKey: "quickKeys"); controller?.registerKeys() } }
    @Published var syncPath = UserDefaults.standard.string(forKey: "syncPath") ?? "" { didSet { defaults.set(syncPath, forKey: "syncPath") } }
    @Published var syncAll = UserDefaults.standard.bool(forKey: "syncAll") { didSet { defaults.set(syncAll, forKey: "syncAll") } }
    let defaults = UserDefaults.standard
    @Published private(set) var storageBytes: Int64? = nil
    private var storageTimer: Timer?
    private var storageScanning = false
    func refreshStorageUsage(){
        guard !storageScanning else{return}
        storageScanning=true;let root=dir
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let keys:Set<URLResourceKey>=[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]
            var total:Int64=0
            let walker=FileManager.default.enumerator(at:root,includingPropertiesForKeys:Array(keys),options:[],errorHandler:{_,_ in true})
            if let walker=walker {
                for case let file as URL in walker {
                    guard let v=try? file.resourceValues(forKeys:keys) else{continue}
                    if v.isSymbolicLink==true {walker.skipDescendants();continue}
                    if v.isRegularFile==true {total += Int64(v.fileSize ?? 0)}
                }
            }
            let size=walker == nil ? nil:total as Int64?
            DispatchQueue.main.async { [weak self] in guard let self=self else{return};self.storageScanning=false;if self.storageBytes != size {self.storageBytes=size} }
        }
    }
    var storageLabel:String {
        guard let bytes=storageBytes else{return "—"}
        let f=ByteCountFormatter();f.countStyle = .file;f.allowedUnits=[.useKB,.useMB,.useGB,.useTB];return f.string(fromByteCount:bytes)
    }
    func startStorageUsage(){if controller?.window?.isVisible == true { refreshStorageUsage() };storageTimer?.invalidate();storageTimer=Timer.scheduledTimer(withTimeInterval:15,repeats:true){[weak self]_ in
        guard let self=self,self.controller?.window?.isVisible == true else{return}
        self.refreshStorageUsage()
    };storageTimer?.tolerance=3}
    let dir: URL
    private var historyReadable = true
    var archiveURL: URL { dir.appendingPathComponent("history.json") }
    var tombstones: [UUID: Date] = [:]
    var fingerprints: [String: UUID] = [:]
    var lastChange = NSPasteboard.general.changeCount
    var timer: Timer?
    var syncTimer: Timer?
    var pendingSave: DispatchWorkItem?
    private var saveGeneration: UInt64 = 0
    // Accessed exclusively on the serial disk queue.
    private var persistedGeneration: UInt64?
    private var writeInFlight = false
    private var saveRequested = false
    let disk = DispatchQueue(label: "openclipboard.disk")
    weak var controller: Controller?
    init(directory: URL? = nil) {
        dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Open Clipboard Pro", isDirectory: true)
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); if FileManager.default.fileExists(atPath: archiveURL.path) { let a = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: archiveURL)); clips = a.clips; tombstones = a.deleted } } catch { historyReadable = false; self.error = "Original history retained; could not read local history: \(error.localizedDescription)" }
        loadNotes(); rebuildIndex(); loadQueues(); prune()
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in self?.poll() }
        timer?.tolerance = 0.08
        syncTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.sync() }
        syncTimer?.tolerance = 5
    }
    func rebuildIndex() {
        fingerprints.removeAll(keepingCapacity: true)
        fingerprints.reserveCapacity(clips.count)
        for clip in clips { fingerprints[clip.fingerprint] = clip.id }
    }
    func poll() {
        let pb = NSPasteboard.general; let count = pb.changeCount
        guard count != lastChange else { return }; lastChange = count
        guard !paused, historyReadable else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let bundle = front?.bundleIdentifier ?? ""
        let blocked = ignored.split(whereSeparator: { $0 == "," || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if blocked.contains(where: { !$0.isEmpty && bundle.lowercased().hasPrefix($0) }) { return }
        if skipPrivate && (pb.types ?? []).contains(where: { t in let s = t.rawValue.lowercased(); return s.contains("concealed") || s.contains("transient") || s.contains("autogenerated") || s.contains("password") || s.contains("handoff") || s.contains("remoteclipboard") }) { return }
        let source = pb.pasteboardItems ?? []
        var result: [Payload] = []; var bytes = 0
        for item in source {
            var formats: [String: Data] = [:]
            for t in item.types {
                if t.rawValue.lowercased().contains("promise") { continue }
                if let d = item.data(forType: t), !d.isEmpty {
                    bytes += d.count; if bytes > 50 * 1024 * 1024 { status = "Skipped clipboard larger than 50 MB"; return }; formats[t.rawValue] = d
                }
            }
            if !formats.isEmpty { result.append(Payload(formats: formats)) }
        }
        guard !result.isEmpty else { return }
        var c = Clip(items: result, app: front?.localizedName ?? "Unknown", bundle: bundle)
        let fp = c.fingerprint
        if let id = fingerprints[fp], let i = clips.firstIndex(where: { $0.id == id }) { c = clips.remove(at: i); c.date = Date(); c.updated = Date(); c.app = front?.localizedName ?? c.app; c.bundle = bundle }
        clips.insert(c, at: 0); fingerprints[fp] = c.id; prune(); status = "Captured \(c.kind)"; save(); playCue(.copy); offerLive(c)
    }
    func prune() {
        guard limit > 0, clips.count > limit else { return }
        let queued=protectedQueueIDs
        var n=0, removed=Set<UUID>()
        let kept=clips.filter { c in
            if c.favorite || c.isPinned || queued.contains(c.id) { return true }
            n += 1
            if n > limit { removed.insert(c.id); return false }
            return true
        }
        guard !removed.isEmpty else { return }
        fingerprints = fingerprints.filter { !removed.contains($0.value) }
        clips=kept
    }
    func save() {
        guard historyReadable else { return }
        saveGeneration &+= 1
        pendingSave?.cancel()
        let generation = saveGeneration
        // Debounce on the main queue, so canceled writes do not retain large
        // snapshots of the clipboard while waiting for the disk queue.
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.saveGeneration == generation else { return }
            self.pendingSave = nil
            self.enqueueLatestArchive()
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }
    private func enqueueLatestArchive() {
        guard historyReadable else { return }
        guard !writeInFlight else { saveRequested = true; return }
        writeInFlight = true; saveRequested = false
        let archive = Archive(clips: clips, deleted: tombstones)
        let generation = saveGeneration
        disk.async { [weak self] in
            guard let self else { return }
            var failure: String?
            do {
                if self.persistedGeneration != generation {
                    try HistoryArchiveWriter.write(archive,to:self.archiveURL)
                    self.persistedGeneration = generation
                }
            } catch { failure = error.localizedDescription }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.writeInFlight = false
                if let failure { self.error = "Save failed: \(failure)" }
                if self.saveRequested { self.enqueueLatestArchive() }
            }
        }
    }
    func flush() {
        guard historyReadable else { return }
        saveRequested = false
        pendingSave?.cancel(); pendingSave = nil
        let archive = Archive(clips: clips, deleted: tombstones)
        let generation = saveGeneration
        disk.sync {
            guard persistedGeneration != generation else { return }
            do {
                try HistoryArchiveWriter.write(archive, to: archiveURL)
                persistedGeneration = generation
            } catch { self.error = "Save failed: \(error.localizedDescription)" }
        }
    }
    func favorite(_ ids: Set<UUID>) { let target = !clips.filter { ids.contains($0.id) }.allSatisfy(\.favorite); for i in clips.indices where ids.contains(clips[i].id) { clips[i].favorite = target; clips[i].updated = Date() }; prune(); save() }
    func togglePin(_ id: UUID) {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return }
        let now = Date()
        clips[i].pinnedAt = clips[i].isPinned ? nil : now
        clips[i].updated = now
        status = clips[i].isPinned ? "Pinned to top" : "Unpinned"
        prune(); save()
    }
    func editText(_ id: UUID, _ value: String) -> Bool {
        guard let i = clips.firstIndex(where: { $0.id == id }), clips[i].canEditText, !value.isEmpty else { return false }
        if clips[i].text == value { return true }
        var replacement = clips[i]
        replacement.items = [Payload(formats: [NSPasteboard.PasteboardType.string.rawValue: Data(value.utf8)])]
        let newFingerprint=replacement.fingerprint
        if let existing=fingerprints[newFingerprint],existing != id { return false }
        fingerprints.removeValue(forKey:clips[i].fingerprint)
        replacement.updated = Date()
        clips[i] = replacement
        fingerprints[newFingerprint]=id
        save(); status = "Content saved"; return true
    }
    func rename(_ id: UUID, _ title: String) { if let i = clips.firstIndex(where: { $0.id == id }) { clips[i].title = title; clips[i].updated = Date(); save() } }
    func delete(_ ids: Set<UUID>) { let now=Date(); for c in clips where ids.contains(c.id) { tombstones[c.id] = now }; fingerprints=fingerprints.filter{!ids.contains($0.value)}; clips.removeAll { ids.contains($0.id) }; reconcileQueues(); save() }
    func addQueue(_ ids: [UUID]) {
        guard !queuePastePending,historyReadable else{return}
        let valid = Set(clips.map(\.id))
        flush()
        queue = Self.uniqueQueue(queue + ids.filter{valid.contains($0)})
        status = "Queue: \(queue.count)"
    }
    @discardableResult func copy(_ c: Clip, forcePlain: Bool = false, feedback: Bool = true) -> Bool {
        let pb = NSPasteboard.general; let usePlain = (plain || forcePlain) && !c.text.isEmpty && c.files.isEmpty && c.kind != "Image"
        pb.clearContents(); let ok: Bool
        if usePlain { ok = pb.setString(c.text, forType: .string) } else {
            let objects = c.items.map { p -> NSPasteboardItem in let item = NSPasteboardItem(); for (type, data) in p.formats { item.setData(data, forType: NSPasteboard.PasteboardType(type)) }; return item }
            ok = pb.writeObjects(objects)
        }
        lastChange = pb.changeCount; status = ok ? "Copied to clipboard" : "Copy failed"; if ok && feedback { playCue(.copy); if !usePlain {offerLive(c)} else if let text=pb.string(forType:.string){let item=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.string.rawValue:Data(text.utf8)])],app:"Open Clipboard Pro",bundle:"");offerLive(item)} }; return ok
    }
    @discardableResult func copyBatch(_ items:[Clip],direct:Bool=false)->Bool {
        guard !items.isEmpty else{return false}
        if items.count == 1 {
            guard copy(items[0], feedback: !direct) else { return false }
            if direct { controller?.directPaste() }
            return true
        }
        guard items.count>=2,items.count<=BatchClipboard.maxItems else{error=local("Chọn từ 2–1.000 mục.","Select 2–1,000 items.");return false}
        if items.allSatisfy({ !$0.files.isEmpty }) {
            let files=items.flatMap(\.files)
            guard files.count<=10000,files.allSatisfy({$0.isFileURL && FileManager.default.fileExists(atPath:$0.path)}) else{error=local("Nhóm tệp quá lớn hoặc tệp gốc không còn tồn tại.","Too many files or original files are missing.");return false}
            let pb=NSPasteboard.general;pb.clearContents();let ok=pb.writeObjects(files.map{$0 as NSURL});lastChange=pb.changeCount
            if ok {status=local("Đã sao chép nhóm tệp","File group copied");if direct{controller?.directPaste()}else{playCue(.copy)}}
            else{error=local("Không ghi được nhóm tệp.","Could not write file group.")}
            return ok
        }
        if items.contains(where:{ !$0.files.isEmpty }) {
            let alert=NSAlert();alert.messageText=local("Dán chung tệp và văn bản/ảnh","Paste files with text/images")
            alert.informativeText=local("Nhóm hỗn hợp chèn đường dẫn tệp, không chèn nội dung tệp. Chọn riêng các tệp để sao chép tệp thật.","Mixed batches insert file paths, not file contents. Select only files to copy actual files.")
            alert.addButton(withTitle:local("Tiếp tục","Continue"));alert.addButton(withTitle:local("Hủy","Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else{return false}
        }
        guard let payload=BatchClipboard.compose(items,failure:{vi,en in self.error=self.local(vi,en)}) else{return false}
        let item=NSPasteboardItem()
        let rtfType=NSPasteboard.PasteboardType.rtf.rawValue
        // Publish the whole selection once, with rich formats and a text fallback
        // for destinations that only support text. The clipboard stays reusable.
        let supported=[NSPasteboard.PasteboardType.rtfd.rawValue,rtfType,NSPasteboard.PasteboardType.html.rawValue,NSPasteboard.PasteboardType.string.rawValue]
        let types=supported.filter{payload.formats[$0] != nil}
        for type in types {guard let bytes=payload.formats[type],item.setData(bytes,forType:NSPasteboard.PasteboardType(type)) else{error=local("Không ghi được dữ liệu dán.","Could not write paste data.");return false}}
        let pb=NSPasteboard.general;pb.clearContents()
        let ok=pb.writeObjects([item]);lastChange=pb.changeCount
        status=ok ? (language=="vi" ? "Đã gộp \(items.count) mục":"Combined \(items.count) items") : "Copy failed"
        if ok {if direct{controller?.directPaste()}else{playCue(.copy)}}
        return ok
    }
    func paste(_ c: Clip, forcePlain: Bool = false) { if copy(c, forcePlain: forcePlain, feedback: false) { controller?.directPaste() } }
    func next() {
        guard !queuePastePending,let controller=controller else{return}
        guard let id=prepareQueuePaste() else{if queue.isEmpty {status="Queue is empty"};return}
        queuePastePending = true
        controller.directPaste { [weak self] sent in
            guard let self=self else{return}
            self.queuePastePending=false
            if sent { self.finishQueuePaste(id) }
        }
    }
    func exportArchive() { let panel = NSSavePanel(); panel.nameFieldStringValue = "OpenClipboard-backup.json"; panel.allowedContentTypes = [.json]; if panel.runModal() == .OK, let url = panel.url { do { try JSONEncoder().encode(Archive(clips: clips, deleted: tombstones)).write(to: url, options: .atomic); status = "Backup exported" } catch { self.error = error.localizedDescription } } }
    func merge(_ a: Archive, favoritesOnly: Bool = false) {
        guard historyReadable else { return }
        for (id, date) in a.deleted { if date > (tombstones[id] ?? .distantPast) { tombstones[id] = date } }
        var map = Dictionary(clips.map { ($0.id, $0) }, uniquingKeysWith: { $0.updated > $1.updated ? $0 : $1 })
        for c in a.clips where !favoritesOnly || c.favorite { if c.updated > (map[c.id]?.updated ?? .distantPast) { map[c.id] = c } }
        let valid = map.values.filter { $0.updated > (tombstones[$0.id] ?? .distantPast) }.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs.favorite != rhs.favorite { return lhs.favorite }
            return lhs.date > rhs.date
        }
        var seen = Set<String>(); clips = valid.filter { seen.insert($0.fingerprint).inserted }.sorted { $0.date > $1.date }; rebuildIndex(); reconcileQueues(); prune(); save()
    }
    func importArchive() { let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; if panel.runModal() == .OK, let url = panel.url { do { merge(try JSONDecoder().decode(Archive.self, from: Data(contentsOf: url))); status = "Backup imported" } catch { self.error = error.localizedDescription } } }
    func portableKey() {
        do { try PortableSync.createKey() } catch { self.error = error.localizedDescription }
    }
    @Published private(set) var livePaired=false
    @Published private(set) var liveStatus=0
    @Published var liveNotice=""
    @Published var liveLimitMB=UserDefaults.standard.string(forKey:"liveLimitMBText") ?? String(UserDefaults.standard.object(forKey:"liveLimitMB") as? Int ?? 5) {
        didSet {defaults.set(liveLimitMB,forKey:"liveLimitMBText")}
    }
    static func parseLiveLimit(_ raw:String)->String? {
        let v=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !v.isEmpty,v.utf8.allSatisfy({$0>=48 && $0<=57}) else{return nil}
        let trimmed=String(v.drop(while:{$0=="0"}));return trimmed.isEmpty ? "0":trimmed
    }
    var liveLimitBytes:Int {
        let maxBytes=Int(ocp_live_media_limit())
        guard let value=UInt64(liveLimitMB),value>0 else{return maxBytes}
        return Int(min(value,UInt64(maxBytes/1048576)))*1048576
    }
    private var liveWireLimit:Int {Int(ocp_live_receive_limit())+65536}
    var liveTechnicalLimitMB:Int {Int(ocp_live_media_limit())/1048576}
    private static func validLANName(_ name:String)->Bool {
        guard !name.isEmpty,name != ".",name != "..",name.utf16.count<=120,!name.hasSuffix("."),!name.hasSuffix(" "),!name.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) || "/\\:*?\"<>|".unicodeScalars.contains($0)}) else{return false}
        let base=String(name.split(separator:".",omittingEmptySubsequences:false).first ?? "").uppercased()
        return !["CON","PRN","AUX","NUL","CONIN$","CONOUT$"].contains(base) && !(base.hasPrefix("COM") || base.hasPrefix("LPT") ? base.count==4 && "123456789¹²³".contains(base.last!) : false)
    }
    private static func validLANPNG(_ d:Data)->Bool {
        guard d.count>=33,d.prefix(8)==Data([137,80,78,71,13,10,26,10]),d[12..<16]==Data([73,72,68,82]) else{return false}
        func n(_ i:Int)->Int { Int(d[i])<<24 | Int(d[i+1])<<16 | Int(d[i+2])<<8 | Int(d[i+3]) }
        let w=n(16),h=n(20);return w>0 && h>0 && w<=8192 && h<=8192 && w*h<=16_000_000
    }
    private func sendLivePacket(_ data:Data){
        guard livePaired,!paused,data.count<=liveWireLimit else{return}
        let ok=data.withUnsafeBytes{ocp_live_offer($0.bindMemory(to:UInt8.self).baseAddress,Int32(data.count))}
        if ok==0{liveNotice=language=="vi" ? "Hàng đợi LAN đầy hoặc kết nối chưa sẵn sàng.":"LAN queue full or link unavailable."}
    }
    private func mediaFiles(_ urls:[URL])->Data? {
        guard !urls.isEmpty,urls.count<=32 else{return nil}
        var packet=Data([79,67,80,77,2]),total=0
        func append(_ d:Data){var n=UInt32(d.count).littleEndian;withUnsafeBytes(of:&n){packet.append(contentsOf:$0)};packet.append(d)}
        for url in urls {
            guard url.isFileURL,Self.validLANName(url.lastPathComponent),let name=url.lastPathComponent.data(using:.utf16LittleEndian),
                  let v=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),v.isRegularFile==true,v.isSymbolicLink != true,let size=v.fileSize,size>=0,size<=liveLimitBytes-total,
                  let handle=try? FileHandle(forReadingFrom:url) else{return nil}
            defer{try? handle.close()}
            let data:Data
            do{data=try handle.read(upToCount:size+1) ?? Data()}catch{return nil}
            guard data.count==size else{return nil}
            total+=data.count;append(name);append(data)
        }
        return packet.count<=liveWireLimit ? packet:nil
    }
    private func receiveLiveMedia(_ data:Data)->Clip? {
        guard data.count>5,data.prefix(4)==Data([79,67,80,77]) else{return nil}
        if data[4]==1 {
            let png=Data(data.dropFirst(5));guard Self.validLANPNG(png) else{return nil}
            return Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.png.rawValue:png])],app:"Open Clipboard LAN",bundle:"")
        }
        guard data[4]==2 else{return nil}
        var i=5,items:[(String,Data)]=[]
        func read(_ limit:Int)->Data?{
            guard i+4<=data.count else{return nil}
            let n=Int(data[i])|Int(data[i+1])<<8|Int(data[i+2])<<16|Int(data[i+3])<<24;i+=4
            guard n<=limit,n<=data.count-i else{return nil};let b=data.subdata(in:i..<i+n);i+=n;return b
        }
        while i<data.count {
            guard items.count<32,let nameBytes=read(240),nameBytes.count%2==0,let name=String(data:nameBytes,encoding:.utf16LittleEndian),Self.validLANName(name),let bytes=read(liveWireLimit) else{return nil}
            items.append((name,bytes))
        }
        guard !items.isEmpty else{return nil}
        let folder=dir.appendingPathComponent("LAN Received",isDirectory:true).appendingPathComponent(UUID().uuidString,isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            var payloads:[Payload]=[]
            for (name,bytes) in items {
                let url=folder.appendingPathComponent(name,isDirectory:false)
                try bytes.write(to:url,options:.withoutOverwriting)
                try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
                payloads.append(Payload(formats:[NSPasteboard.PasteboardType.fileURL.rawValue:Data(url.absoluteString.utf8)]))
            }
            return Clip(items:payloads,app:"Open Clipboard LAN",bundle:"")
        }catch{try? FileManager.default.removeItem(at:folder);return nil}
    }
    private var liveTimer:Timer?
    private var trustURL:URL {dir.appendingPathComponent("lan-trust-v2.dat")}
    func startLive(){
        guard let data=try? PortableSync.read(trustURL,max:33),data.count==33 else{return}
        let ok=data.withUnsafeBytes{ocp_live_start($0.bindMemory(to:UInt8.self).baseAddress,Int32(data.count))}
        if ok != 0 {livePaired=true;ocp_live_pause(paused ? 1:0);startLiveTimer()}
    }
    func persistPairing(_ bytes:Data) throws {
        guard bytes.count==33,bytes.first==1||bytes.first==2 else{throw CocoaError(.fileReadCorruptFile)}
        // Create in a private directory, set permissions before atomic rename.
        let temporary=dir.appendingPathComponent(".lan-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:temporary)}
        guard FileManager.default.createFile(atPath:temporary.path,contents:bytes,attributes:[.posixPermissions:0o600]) else{throw CocoaError(.fileWriteUnknown)}
        if FileManager.default.fileExists(atPath:trustURL.path){_ = try FileManager.default.replaceItemAt(trustURL,withItemAt:temporary)}
        else{try FileManager.default.moveItem(at:temporary,to:trustURL)}
        startLive()
    }
    func forgetPairing(){
        do{if FileManager.default.fileExists(atPath:trustURL.path){try FileManager.default.removeItem(at:trustURL)};ocp_live_stop();livePaired=false;liveStatus=0;liveTimer?.invalidate();liveTimer=nil;liveNotice=""}
        catch{liveNotice=error.localizedDescription}
    }
    private func startLiveTimer(){
        liveTimer?.invalidate();liveTimer=Timer.scheduledTimer(withTimeInterval:0.2,repeats:true){[weak self]_ in self?.liveTick()}
    }
    func offerLive(_ c:Clip){
        guard livePaired,!paused else{return}
        if !c.files.isEmpty {
            if let packet=mediaFiles(c.files){sendLivePacket(packet)}
            else{liveNotice=language=="vi" ? "Tệp vượt ngưỡng cài đặt/giới hạn kỹ thuật hoặc không đọc được; chưa truyền.":"File exceeds configured/technical limit or cannot be read; not sent."}
            return
        }
        if c.kind=="Image" {
            var png=c.first(.png)
            if png==nil,let tiff=c.image?.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff){png=bitmap.representation(using:.png,properties:[:])}
            if let png=png,png.count<=liveLimitBytes,Self.validLANPNG(png){sendLivePacket(Data([79,67,80,77,1])+png)}
            else{liveNotice=language=="vi" ? "Ảnh vượt ngưỡng hoặc không đọc được; chưa truyền.":"Image exceeds limit or cannot be decoded; not sent."}
            return
        }
        guard let plain=c.first(.string),let t=String(data:plain,encoding:.utf8),!t.isEmpty,let data=try? PortableSync.encode([t]),data.count<=1024*1024 else{return}
        sendLivePacket(data)
    }
    func liveTick(){
        let nstatus=Int(ocp_live_status());if liveStatus != nstatus {liveStatus=nstatus}
        ocp_live_pause(paused ? 1:0)
        guard livePaired,!paused,historyReadable else{return}
        poll()
        let n=ocp_live_take(nil,0);guard n>0,n<=liveWireLimit else{return}
        var data=[UInt8](repeating:0,count:Int(n))
        guard data.withUnsafeMutableBufferPointer({ocp_live_take($0.baseAddress,Int32($0.count))})==n else{return}
        let pb=NSPasteboard.general,canReplace=pb.changeCount==lastChange
        var c:Clip
        if let media=receiveLiveMedia(Data(data)){c=media}
        else if let texts=try? PortableSync.decode(Data(data)),texts.count==1,let t=texts.first {c=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.string.rawValue:Data(t.utf8)])],app:"Open Clipboard LAN",bundle:"")}
        else{return}
        let fp=c.fingerprint
        if let id=fingerprints[fp],let i=clips.firstIndex(where:{$0.id==id}){c=clips.remove(at:i);c.date=Date();c.updated=Date()}
        clips.insert(c,at:0);fingerprints[fp]=c.id;prune();save()
        guard canReplace,pb.changeCount==lastChange else{status="LAN history received; newer local clipboard kept";return}
        let objects=c.items.map{p -> NSPasteboardItem in let item=NSPasteboardItem();for(type,bytes) in p.formats{item.setData(bytes,forType:NSPasteboard.PasteboardType(type))};return item}
        pb.clearContents();let ok=pb.writeObjects(objects);lastChange=pb.changeCount
        status=ok ? "LAN clipboard received":"LAN history received; clipboard write failed"
    }
    func stopLive(){liveTimer?.invalidate();liveTimer=nil;ocp_live_stop()}
    func mergeLANFavorites(_ texts:[String]) throws {
        guard historyReadable else {throw CocoaError(.fileWriteUnknown)}
        for t in texts {
            if let i=clips.firstIndex(where:{$0.kind=="Text" && $0.text==t}) { if !clips[i].favorite { clips[i].favorite=true;clips[i].updated=Date() } }
            else {var c=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.string.rawValue:Data(t.utf8)])],app:"Open Clipboard LAN",bundle:"");c.favorite=true;clips.append(c)}
        }
        rebuildIndex();prune();save()
    }
    func portableExchange(exporting: Bool) {
        guard historyReadable else { return }
        do {
            guard let key = try PortableSync.chooseKey() else { return }
            if exporting {
                let texts = clips.filter { $0.favorite && $0.kind == "Text" }.map(\.text)
                let data = try PortableSync.seal(PortableSync.encode(texts), key: key)
                let p = NSSavePanel(); p.nameFieldStringValue = "OpenClipboard-favorites.ocpsync"; p.allowedContentTypes = [UTType(filenameExtension: "ocpsync") ?? .data]
                if p.runModal() == .OK, let url = p.url { try data.write(to: url, options: .atomic); status = tr("Backup exported") }
            } else {
                let p = NSOpenPanel(); p.allowedContentTypes = [UTType(filenameExtension: "ocpsync") ?? .data]
                guard p.runModal() == .OK, let url = p.url else { return }
                let texts = try PortableSync.decode(PortableSync.open(PortableSync.read(url, max: PortableSync.maxBytes + 32), key: key))
                for t in texts {
                    if let i = clips.firstIndex(where: { $0.kind == "Text" && $0.text == t }) { if !clips[i].favorite { clips[i].favorite = true; clips[i].updated = Date() } }
                    else { var c = Clip(items: [Payload(formats: [NSPasteboard.PasteboardType.string.rawValue: Data(t.utf8)])], app: "Open Clipboard Sync", bundle: ""); c.favorite = true; clips.append(c) }
                }
                rebuildIndex(); prune(); save(); status = tr("Backup imported")
            }
        } catch { self.error = error.localizedDescription }
    }
    func chooseSync() { let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true; panel.prompt = "Choose sync folder"; if panel.runModal() == .OK, let url = panel.url { syncPath = url.path; sync() } }
    private let syncIO = DispatchQueue(label: "openclipboard.sync", qos: .utility)
    private var syncInFlight = false
    // A completed sync is reusable only for the same local revision, path,
    // mode and exact remote file identity. Missing/failed reads are never cached.
    private struct SyncStamp: Equatable {
        let size: UInt64
        let modified: Date
        let created: Date
        let inode: UInt64
        let device: UInt64
        static func read(_ url: URL) -> SyncStamp? {
            guard let a = try? FileManager.default.attributesOfItem(atPath:url.path),
                  let size = a[.size] as? NSNumber,
                  let modified = a[.modificationDate] as? Date,
                  let created = a[.creationDate] as? Date,
                  let inode = a[.systemFileNumber] as? NSNumber,
                  let device = a[.systemNumber] as? NSNumber else { return nil }
            return SyncStamp(size:size.uint64Value,modified:modified,created:created,inode:inode.uint64Value,device:device.uint64Value)
        }
    }
    private struct CompletedSync {
        let path: String
        let all: Bool
        let revision: UInt64
        let stamp: SyncStamp
    }
    private var completedSync: CompletedSync?
    func sync(force: Bool = false) {
        guard historyReadable, !syncPath.isEmpty, !syncInFlight else { return }
        syncInFlight = true
        let path = syncPath, all = syncAll, revision = historyRevision
        let url = URL(fileURLWithPath: path).appendingPathComponent(all ? "OpenClipboard-history-sync.json" : "OpenClipboard-favorites-sync.json")
        let last = completedSync
        let local = Archive(clips: all ? clips : clips.filter(\.favorite), deleted: tombstones)
        syncIO.async { [weak self] in
            do {
                let before = SyncStamp.read(url)
                if !force, let before, let last,
                   last.path == path, last.all == all, last.revision == revision, last.stamp == before {
                    DispatchQueue.main.async { [weak self] in self?.syncInFlight=false }
                    return
                }
                let existing = FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
                guard before == SyncStamp.read(url) else {
                    DispatchQueue.main.async { [weak self] in self?.syncInFlight=false }
                    return
                }
                let incoming = try existing.map { try JSONDecoder().decode(Archive.self, from: $0) }
                let needsMerge = incoming.map { $0.clips != local.clips || $0.deleted != local.deleted } ?? false
                DispatchQueue.main.async { [weak self] in
                    guard let self=self else{return}
                    guard self.syncPath == path, self.syncAll == all, self.historyRevision == revision else {
                        self.syncInFlight=false;return
                    }
                    if !needsMerge, let before, existing != nil, before == SyncStamp.read(url) {
                        self.completedSync=CompletedSync(path:path,all:all,revision:revision,stamp:before)
                        self.syncInFlight=false
                        return
                    }
                    if needsMerge,let archive=incoming { self.merge(archive,favoritesOnly: !all) }
                    let snapshot=Archive(clips: all ? self.clips : self.clips.filter(\.favorite), deleted:self.tombstones)
                    let snapshotRevision=self.historyRevision
                    self.syncIO.async { [weak self] in
                        let outcome: String
                        var verified: SyncStamp?
                        do {
                            let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
                            let data=try encoder.encode(snapshot)
                            // Keep the existing remote-change guard. Never overwrite
                            // a file that has changed since we read it.
                            let current=FileManager.default.fileExists(atPath:url.path) ? try Data(contentsOf:url) : nil
                            if current != existing || before != SyncStamp.read(url) { outcome="Sync changed remotely; will retry" }
                            else {
                                if current != data {try data.write(to:url,options:.atomic)}
                                // Record a stamp only if the written content is still
                                // the expected content, including a concurrent peer.
                                let after=SyncStamp.read(url)
                                if let after, try Data(contentsOf:url) == data, after == SyncStamp.read(url) {verified=after}
                                outcome="Synced"
                            }
                        } catch {outcome="Sync failed: "+error.localizedDescription}
                        let stamp=verified
                        DispatchQueue.main.async { [weak self] in
                            guard let self=self else{return}
                            self.syncInFlight=false
                            if self.syncPath == path && self.syncAll == all {
                                if let stamp,self.historyRevision==snapshotRevision {
                                    self.completedSync=CompletedSync(path:path,all:all,revision:snapshotRevision,stamp:stamp)
                                }else{self.completedSync=nil}
                                self.status=outcome
                            }
                        }
                    }
                }
            } catch {
                let message=error.localizedDescription
                DispatchQueue.main.async { [weak self] in
                    guard let self=self else{return}
                    self.syncInFlight=false
                    self.completedSync=nil
                    if self.syncPath == path && self.syncAll == all {self.status="Sync failed: "+message}
                }
            }
        }
    }
}

private let handler: EventHandlerUPP = { _, event, userData in
    guard let event = event, let userData = userData else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID(); let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
    guard result == noErr else { return result }
    let controller = Unmanaged<Controller>.fromOpaque(userData).takeUnretainedValue(); let number = id.id
    DispatchQueue.main.async { controller.handleKey(number) }; return noErr
}
final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store: Store = {
        let env = ProcessInfo.processInfo.environment
        if env["GITHUB_ACTIONS"] == "true", let path = env["OCP_CI_DATA_DIR"], !path.isEmpty {
            return Store(directory: URL(fileURLWithPath: path, isDirectory: true))
        }
        return Store()
    }()
    var window: NSWindow!
    private var settingsWindow: NSWindow?
    private var releaseHistoryView: DispatchWorkItem?
    private func ensureHistoryView() {
        releaseHistoryView?.cancel(); releaseHistoryView = nil
        if !(window.contentView is NSHostingView<MainView>) {
            window.contentView = NSHostingView(rootView: MainView(store: store))
        }
    }
    private func scheduleHistoryViewRelease() {
        releaseHistoryView?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let window = self.window,
                  (!window.isVisible || window.isMiniaturized),
                  window.attachedSheet == nil else { return }
            window.contentView = NSView(frame: .zero)
            ClipboardThumbnailCache.shared.clear()
        }
        releaseHistoryView = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }
    private func hideHistoryWindow() {
        window.orderOut(nil)
        scheduleHistoryViewRelease()
    }
    func windowDidMiniaturize(_ notification: Notification) {
        if (notification.object as? NSWindow) === window { scheduleHistoryViewRelease() }
    }
    func windowDidDeminiaturize(_ notification: Notification) {
        if (notification.object as? NSWindow) === window { ensureHistoryView() }
    }
    // Move the utility window to the active Space instead of activating its previous Space.
    static let clipboardSpaceBehavior: NSWindow.CollectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    static func hasUsableScreenArea(_ frame: NSRect, screens: [NSRect]) -> Bool {
        screens.contains { screen in
            let overlap = frame.intersection(screen)
            return !overlap.isNull && overlap.width >= 100 && overlap.height >= 60
        }
    }
    private func revealOnActiveSpace(_ panel: NSWindow, moveToActiveSpace: Bool = true) {
        if moveToActiveSpace && panel.collectionBehavior != Self.clipboardSpaceBehavior {
            panel.collectionBehavior = Self.clipboardSpaceBehavior
        }
        if moveToActiveSpace && panel.isVisible && !panel.isOnActiveSpace { panel.orderOut(nil) }
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        if !Self.hasUsableScreenArea(panel.frame, screens: NSScreen.screens.map(\.visibleFrame)) {
            panel.center()
        }
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if let sheet = panel.attachedSheet {
            sheet.orderFrontRegardless()
            sheet.makeKey()
        }
    }
    @objc func showSettings() {
        if let panel = settingsWindow {
            revealOnActiveSpace(panel); return
        }
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 460), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        panel.title = store.tr("Settings")
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: SettingsView(store: store, onClose: { [weak self] in self?.settingsWindow?.performClose(nil) }))
        panel.contentMinSize = NSSize(width: 440, height: 300)
        panel.level = store.floating ? .modalPanel : .normal
        panel.collectionBehavior = Self.clipboardSpaceBehavior
        panel.setFrameAutosaveName("OpenClipboardResizableSettings")
        if !panel.setFrameUsingName("OpenClipboardResizableSettings") { panel.center() }
        settingsWindow = panel
        revealOnActiveSpace(panel)
    }
    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSWindow, panel === settingsWindow else { return }
        panel.saveFrame(usingName: "OpenClipboardResizableSettings")
        panel.contentView = nil
        settingsWindow = nil
        registerKeys()
    }
    func updateFloatingLevel() {
        window?.level = store.floating ? .floating : .normal
        settingsWindow?.level = store.floating ? .modalPanel : .normal
    }
    var statusItem: NSStatusItem!
    func updateMenuBarVisibility() {
        // Keep a Dock entry whenever the status item is hidden, even if the hotkey is disabled.
        let policy: NSApplication.ActivationPolicy = (!store.showMenuBarIcon || ProcessInfo.processInfo.arguments.contains("--temporary")) ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        statusItem?.isVisible = store.showMenuBarIcon
    }
    @objc func hideMenuBarIcon() {
        // Let the status menu finish tracking before hiding its anchor.
        DispatchQueue.main.async { [weak self] in self?.store.showMenuBarIcon = false }
    }
    var previous: NSRunningApplication?
    var eventHandler: EventHandlerRef?
    var keys: [EventHotKeyRef] = []
    var registeredShortcutFailures = Set<String>()
    var noteWindows: [UUID: NSPanel] = [:]
    func showNote(_ id: UUID, activate: Bool = true) {
        guard let note = store.notes.first(where: { $0.id == id }) else { return }
        let panel: NSPanel
        if let existing = noteWindows[id] { panel = existing } else {
            panel = NSPanel(contentRect: NSRect(x:0,y:0,width:320,height:270), styleMask:[.titled,.closable,.resizable,.utilityWindow], backing:.buffered, defer:false)
            panel.title = store.tr("Notes"); panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false; panel.delegate = self
            panel.minSize = NSSize(width:240,height:190); panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            panel.setFrameAutosaveName("OpenClipboardNote-" + id.uuidString)
            if !panel.setFrameUsingName("OpenClipboardNote-" + id.uuidString) { panel.center(); panel.cascadeTopLeft(from: NSPoint(x: panel.frame.minX + CGFloat(noteWindows.count % 8)*22, y: panel.frame.maxY - CGFloat(noteWindows.count % 8)*22)) }
            panel.contentView = NSHostingView(rootView: PinnedNoteView(store:store,id:id))
            noteWindows[id] = panel
        }
        panel.level = note.floating ? .floating : .normal
        if !note.visible { store.editNote(id) { $0.visible = true } }
        if activate { revealOnActiveSpace(panel, moveToActiveSpace: false) } else { panel.orderFrontRegardless() }
    }
    func hideNote(_ id: UUID) { noteWindows[id]?.orderOut(nil); store.editNote(id) { $0.visible = false } }
    func deleteNote(_ id: UUID) { if let panel = noteWindows.removeValue(forKey:id) { panel.delegate = nil; panel.close() }; store.notes.removeAll { $0.id == id }; store.saveNotes() }
    func setNoteFloating(_ id: UUID, _ value: Bool) { store.editNote(id) { $0.floating = value }; noteWindows[id]?.level = value ? .floating : .normal }
    @objc func newBlankNote() { store.newNote() }
    func suspendKeys() { for key in keys { UnregisterEventHotKey(key) }; keys = [] }
    // Read the launch Apple event in didFinishLaunching, before it becomes unavailable.
    static func startsHidden(arguments: [String], loginEvent: Bool, hasLaunchEvent: Bool, loginEnabled: Bool) -> Bool {
        if arguments.contains("--start-hidden") { return true }
        if arguments.contains("--temporary") { return false }
        // Some launchd/SMAppService launches arrive without an Apple event.
        return loginEvent || (!hasLaunchEvent && loginEnabled)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let loginEvent = event?.eventID == kAEOpenApplication &&
            event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        let hidden = Self.startsHidden(arguments: ProcessInfo.processInfo.arguments, loginEvent: loginEvent, hasLaunchEvent: event != nil, loginEnabled: SMAppService.mainApp.status == .enabled)
        NSApp.setActivationPolicy(ProcessInfo.processInfo.arguments.contains("--temporary") ? .regular : .accessory); store.controller = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 710), styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true; window.isMovableByWindowBackground = true
        window.title = "Open Clipboard Pro — " + BuildInfo.label; window.minSize = NSSize(width: 420, height: 460); window.isReleasedWhenClosed = false; window.delegate = self; window.level = store.floating ? .floating : .normal; window.alphaValue = store.opacity; window.setFrameAutosaveName("OpenClipboardCompactMain")
        window.collectionBehavior = Self.clipboardSpaceBehavior
        if !hidden { ensureHistoryView() }
        if !window.setFrameUsingName("OpenClipboardCompactMain") { window.center() }
        window.isRestorable = false
        if !hidden { window.makeKeyAndOrderFront(nil) }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button { button.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "Open Clipboard Pro"); button.image?.isTemplate = true; button.target = self; button.action = #selector(statusClick); button.sendAction(on: [.leftMouseUp, .rightMouseUp]); button.toolTip = "Open Clipboard Pro" }
        updateMenuBarVisibility()
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)); InstallEventHandler(GetApplicationEventTarget(), handler, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler); registerKeys(); configurePasteMonitor(); store.startLive(); store.startStorageUsage()
        if !hidden {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in guard let self = self else { return }; self.show(); for note in self.store.notes where note.visible { self.showNote(note.id, activate:false) } }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    @objc func statusClick() { if NSApp.currentEvent?.type == .rightMouseUp { let menu = NSMenu(); menu.addItem(withTitle: "Open Clipboard Pro", action: #selector(show), keyEquivalent: "").target = self; menu.addItem(withTitle: store.tr(store.paused ? "Resume recording" : "Pause recording"), action: #selector(togglePause), keyEquivalent: "").target = self; menu.addItem(withTitle: store.tr("New note"), action: #selector(newBlankNote), keyEquivalent: "").target = self; menu.addItem(withTitle: store.tr("Settings"), action: #selector(showSettings), keyEquivalent: "").target = self; menu.addItem(withTitle: store.local("Ẩn icon thanh menu","Hide menu bar icon"), action: #selector(hideMenuBarIcon), keyEquivalent: "").target = self; menu.addItem(.separator()); menu.addItem(withTitle: store.tr("Quit"), action: #selector(quit), keyEquivalent: "q").target = self; statusItem.menu = menu; statusItem.button?.performClick(nil); statusItem.menu = nil } else { toggle() } }
    @objc func togglePause() { store.paused.toggle() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func show() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previous = front }
        ensureHistoryView()
        revealOnActiveSpace(window)
        store.refreshStorageUsage()
        // A sheet must be reachable even when the app was hidden or the display changed.
        if let panel = settingsWindow, panel.isVisible && panel.attachedSheet != nil {
            revealOnActiveSpace(panel)
        }
    }
    func toggle() {
        if window.isVisible && window.isOnActiveSpace && window.isKeyWindow && NSApp.isActive { hideHistoryWindow() }
        else { show() }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { if sender === settingsWindow { return true }; if let id = noteWindows.first(where: { $0.value === sender })?.key { hideNote(id); return false }; if ProcessInfo.processInfo.arguments.contains("--temporary") { NSApp.terminate(nil); return false }; hideHistoryWindow(); return false }
    private var queueTap: CFMachPort?
    private var queueTapSource: CFRunLoopSource?
    private var queuePasteKeyHeld = false
    static let syntheticPasteMarker: Int64 = 0x4F435051
    func configureQueuePasteTap() {
        if let tap=queueTap { CGEvent.tapEnable(tap:tap,enable:false);CFMachPortInvalidate(tap) }
        if let source=queueTapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes) }
        queueTap=nil;queueTapSource=nil;queuePasteKeyHeld=false
        guard store.queuePasteMode else{return}
        guard AXIsProcessTrusted(),!store.queue.isEmpty else{
            store.queuePasteMode=false
            store.status=store.local("Cần quyền Trợ năng và hàng đợi có mục.","Accessibility and a nonempty queue are required.")
            return
        }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap=CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,eventsOfInterest:mask,callback:{_,type,event,info in
            guard let info=info else{return Unmanaged.passUnretained(event)}
            return Unmanaged<Controller>.fromOpaque(info).takeUnretainedValue().queuePasteEvent(type,event)
        },userInfo:Unmanaged.passUnretained(self).toOpaque()) else {
            store.queuePasteMode=false
            store.status=store.local("Không bật được Cmd+V hàng đợi; kiểm tra quyền Giám sát đầu vào.","Could not enable queue Cmd+V; check Input Monitoring.")
            return
        }
        queueTap=tap
        let source=CFMachPortCreateRunLoopSource(kCFAllocatorDefault,tap,0)
        queueTapSource=source
        CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)
        CGEvent.tapEnable(tap:tap,enable:true)
    }
    private func queuePasteEvent(_ type:CGEventType,_ event:CGEvent)->Unmanaged<CGEvent>? {
        let passthrough=Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            DispatchQueue.main.async { [weak self] in self?.store.queuePasteMode=false }
            return passthrough
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.syntheticPasteMarker,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_V) else{return passthrough}
        if type == .keyUp { queuePasteKeyHeld=false;return passthrough }
        guard type == .keyDown,store.queuePasteMode,!store.queuePastePending,
              event.flags.intersection([.maskCommand,.maskControl,.maskAlternate,.maskShift]) == .maskCommand,
              let front=NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else{return passthrough}
        if queuePasteKeyHeld || event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {return nil}
        queuePasteKeyHeld=true
        guard let id=store.prepareQueuePaste() else{return nil}
        // Forward the original Cmd+V once, with the next item already on the clipboard.
        // No synthetic keystroke, no recursive queue advance.
        DispatchQueue.main.async { [weak self] in self?.store.finishQueuePaste(id) }
        return passthrough
    }
    private var pasteMonitor: Any?
    private var localSelectMonitor: Any?
    private var ignoreManualPasteUntil = 0.0
    private static func isSelectAll(_ event: NSEvent) -> Bool {
        !event.isARepeat && event.keyCode == UInt16(kVK_ANSI_A) && event.modifierFlags.intersection([.command,.control,.option,.shift]) == .command
    }
    private static func isCut(_ event: NSEvent) -> Bool {
        !event.isARepeat && event.keyCode == UInt16(kVK_ANSI_X) && event.modifierFlags.intersection([.command,.control,.option,.shift]) == .command
    }
    func configurePasteMonitor() {
        if let monitor = pasteMonitor { NSEvent.removeMonitor(monitor); pasteMonitor = nil }
        if let monitor = localSelectMonitor { NSEvent.removeMonitor(monitor); localSelectMonitor = nil }
        store.pasteMonitorNotice = ""
        guard store.soundEnabled, store.soundPaste || store.soundSelectAll || store.soundCut else { return }
        if store.soundSelectAll || store.soundCut {
            localSelectMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                if Self.isSelectAll(event) { self?.store.playCue(.selectAll) }
                else if Self.isCut(event) { self?.store.playCue(.cut) }
                return event
            }
        }
        // Passive shortcut observation while enabled; never retain keys, text or event contents.
        guard AXIsProcessTrusted() else { store.pasteMonitorNotice = store.local("Cần cấp lại quyền Trợ năng để phát âm phím tắt.", "Grant Accessibility again to hear shortcut sounds."); return }
        pasteMonitor = NSEvent.addGlobalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self = self, !event.isARepeat else { return }
            if Self.isSelectAll(event) { self.store.playCue(.selectAll); return }
            if Self.isCut(event) { self.store.playCue(.cut); return }
            guard event.keyCode == UInt16(kVK_ANSI_V) else { return }
            let flags = event.modifierFlags.intersection([.command,.control,.option,.shift])
            guard flags == .command || flags == [.command,.shift],
                  ProcessInfo.processInfo.systemUptime > self.ignoreManualPasteUntil else { return }
            self.store.playCue(.paste)
        }
        if pasteMonitor == nil || !CGPreflightListenEventAccess() {
            store.pasteMonitorNotice = store.local("Nếu chưa có âm phím tắt, hãy cấp quyền Giám sát đầu vào và kiểm tra lại.", "If shortcut sounds are silent, allow Input Monitoring and retry.")
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) { configurePasteMonitor() }
    func pasteDestination()->NSRunningApplication? {
        let front=NSWorkspace.shared.frontmostApplication
        return front?.processIdentifier==ProcessInfo.processInfo.processIdentifier ? previous : front
    }
    func directPaste(completion: ((Bool)->Void)? = nil) {
        guard AXIsProcessTrusted() else { let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary; _ = AXIsProcessTrustedWithOptions(opts); store.status = "Copied. Enable Accessibility for direct paste, or press ⌘V manually."; store.playCue(.copy); completion?(false); return }
        let own = ProcessInfo.processInfo.processIdentifier; let target = pasteDestination()
        guard let target = target, target.processIdentifier != own, !target.isTerminated else { store.status = "Copied. Select a destination and press ⌘V."; store.playCue(.copy); completion?(false); return }
        let expectedClipboard = NSPasteboard.general.changeCount
        hideHistoryWindow(); target.activate(options: [.activateIgnoringOtherApps])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
            guard NSPasteboard.general.changeCount == expectedClipboard, NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else { self?.store.status = "Copied. Destination did not activate."; self?.store.playCue(.copy); completion?(false); return }
            let source = CGEventSource(stateID: .hidSystemState); let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true); let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false); guard let down = down, let up = up else { self?.store.playCue(.copy); completion?(false); return }; self?.ignoreManualPasteUntil = ProcessInfo.processInfo.systemUptime + 0.45; down.flags = .maskCommand; up.flags = .maskCommand; down.setIntegerValueField(.eventSourceUserData,value:Self.syntheticPasteMarker); up.setIntegerValueField(.eventSourceUserData,value:Self.syntheticPasteMarker); down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap); self?.store.status = "Paste sent"; self?.store.playCue(.direct); completion?(true)
        }
    }
    func registerKeys() {
        suspendKeys(); registeredShortcutFailures = []
        func add(_ code: UInt32, _ modifiers: UInt32, _ id: UInt32, _ name: String) {
            var ref: EventHotKeyRef?
            let result = RegisterEventHotKey(code, modifiers, EventHotKeyID(signature: 0x4F434C50, id:id), GetApplicationEventTarget(), 0, &ref)
            if result == noErr, let ref = ref { keys.append(ref) }
            else { registeredShortcutFailures.insert(name) }
        }
        for (name,id) in [("window",UInt32(1)),("plain",UInt32(2)),("next",UInt32(3))] {
            if !store.disabledShortcuts.contains(name), let shortcut = store.globalShortcuts[name] { add(shortcut.code,shortcut.modifiers,id,name) }
        }
        if store.quickKeys {
            for i in 0..<10 {
                for (name,id) in [("recent\(i)",UInt32(10+i)),("favorite\(i)",UInt32(20+i))] {
                    if !store.disabledShortcuts.contains(name), let shortcut = store.globalShortcuts[name] { add(shortcut.code,shortcut.modifiers,id,name) }
                }
            }
        }
        if !registeredShortcutFailures.isEmpty { store.status = store.language == "vi" ? "Một số phím tắt đang bị trùng hoặc không khả dụng" : "Some shortcuts are conflicting or unavailable" }
    }
    func setShortcut(_ name:String, _ value:GlobalShortcut) -> Bool {
        guard value.isValidGlobal else { registerKeys(); return false }
        let old = store.globalShortcuts
        let oldDisabled = store.disabledShortcuts
        if old.contains(where: { $0.key != name && !oldDisabled.contains($0.key) && $0.value.conflicts(with:value) }) { registerKeys(); return false }
        store.globalShortcuts[name] = value
        store.disabledShortcuts.remove(name)
        registerKeys()
        if registeredShortcutFailures.contains(name) {
            store.globalShortcuts = old
            store.disabledShortcuts = oldDisabled
            registerKeys()
            return false
        }
        return true
    }
    func handleKey(_ id: UInt32) { if id == 1 { toggle() } else if id == 2 { store.plain.toggle() } else if id == 3 { store.next() } else if (10...29).contains(id) { let all = id >= 20 ? store.clips.filter(\.favorite) : store.clips; let i = Int(id % 10); if all.indices.contains(i) { store.paste(all[i]) } } }
    func applicationWillTerminate(_ notification: Notification) { store.queuePasteMode=false;store.stopLive(); ocp_lan_stop(); if let monitor = pasteMonitor { NSEvent.removeMonitor(monitor); pasteMonitor = nil }; if let monitor = localSelectMonitor { NSEvent.removeMonitor(monitor); localSelectMonitor = nil }; store.flush(); store.flushNotes(); for key in keys { UnregisterEventHotKey(key) }; if let h = eventHandler { RemoveEventHandler(h) } }
}


enum SmartFind {
    static func normalize(_ s:String)->String {
        if s.utf8.allSatisfy({ $0 < 128 }) { return s.lowercased() }
        let folded = s.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale(identifier:"vi")).lowercased()
        return folded.contains("đ") ? folded.replacingOccurrences(of:"đ",with:"d") : folded
    }
    static func words(_ s:String)->[String] { s.split(whereSeparator:{ !$0.isLetter && !$0.isNumber }).map(String.init) }
    static func near(_ a:String,_ b:String)->Bool {
        let x=Array(a), y=Array(b), limit=x.count>=7 ? 2:1
        guard x.count>=3, x.count<=40, abs(x.count-y.count)<=limit else{return false}
        var prev=Array(0...y.count)
        var older=Array(repeating:0,count:y.count+1)
        var row=older
        for i in 1...x.count {
            row[0]=i
            if !y.isEmpty { for j in 1...y.count {
                row[j]=min(prev[j]+1,row[j-1]+1,prev[j-1]+(x[i-1]==y[j-1] ? 0:1))
                if i>1 && j>1 && x[i-1]==y[j-2] && x[i-2]==y[j-1] {row[j]=min(row[j],older[j-2]+1)}
            }}
            swap(&older, &prev)
            swap(&prev, &row)
        }
        return prev[y.count]<=limit
    }
    struct Query {
        // Reuse comparisons for words shared across clips during this search.
        private final class WordMatches {
            var values: [String: [Substring: Bool]] = [:]
            var count = 0

            func matches(_ token: String, _ word: Substring) -> Bool {
                if let match = values[token]?[word] { return match }
                let match = SmartFind.near(token, String(word))
                if count < 512 {
                    // Own the word's bytes so the cache cannot retain an entire clip.
                    values[token, default: [:]][Substring(String(word))] = match
                    count += 1
                }
                return match
            }
        }
        private let wordMatches = WordMatches()
        let normalized:String
        let tokens:[String]
        init(_ input:String) {
            normalized=SmartFind.normalize(input.trimmingCharacters(in:.whitespacesAndNewlines))
            tokens=SmartFind.words(normalized)
        }
        func score(_ fields:[String])->Int? {
            if normalized.isEmpty {return 0}
            var folded:[String]=[]; folded.reserveCapacity(fields.count)
            for field in fields {
                let f=SmartFind.normalize(field)
                if f.contains(normalized) {return 0}
                folded.append(f)
            }
            guard !tokens.isEmpty,tokens.count<=12 else{return nil}
            let hay=folded.joined(separator:" ")
            let missing=tokens.filter{!hay.contains($0)}
            if missing.isEmpty {return 1}
            var pending = missing.map { (token: $0, length: $0.count) }
            guard pending.allSatisfy({ (3...40).contains($0.length) }) else { return nil }
            let prefix = hay.prefix(24000)
            var cursor = prefix.startIndex
            var wordCount = 0
            while cursor < prefix.endIndex && wordCount < 1500 {
                let start = cursor
                var length = 0
                while cursor < prefix.endIndex {
                    let character = prefix[cursor]
                    guard character.isLetter || character.isNumber else { break }
                    length += 1
                    prefix.formIndex(after: &cursor)
                }
                if length > 0 {
                    wordCount += 1
                    let word = prefix[start..<cursor]
                    pending.removeAll {
                        abs($0.length - length) <= ($0.length >= 7 ? 2 : 1)
                            && wordMatches.matches($0.token, word)
                    }
                    if pending.isEmpty { return 1 + 2 * missing.count }
                }
                if cursor < prefix.endIndex { prefix.formIndex(after: &cursor) }
            }
            return nil
        }
    }
    static func score(_ query:String,_ fields:[String])->Int? { Query(query).score(fields) }
}

// A reference cache does not publish or mutate SwiftUI state during rendering.
private final class VisibleHistoryCache {
    struct Key: Equatable {
        let revision: UInt64
        let query,tab,filter,sort,source,date: String
        let queue:[UUID]
        let minute:Int
    }
    private var key:Key?
    private var value:[Clip]=[]
    func read(_ k:Key, compute:()->[Clip])->[Clip] {
        if key==k {return value}
        let next=compute(); key=k; value=next; return next
    }
}
struct OCPAdaptiveToolbar: Layout {
    static let spacing: CGFloat = 6
    static let cellHeight: CGFloat = 40
    static let minimumCellWidth: CGFloat = 92
    static func columns(_ available: CGFloat) -> Int {
        available >= 7 * minimumCellWidth + 6 * spacing ? 7 : 4
    }
    static func cellWidth(_ available: CGFloat) -> CGFloat {
        let count = columns(available)
        return max(1, min(112, floor((available - CGFloat(count - 1) * spacing) / CGFloat(count))))
    }
    static func height(_ available: CGFloat, count: Int = 7) -> CGFloat {
        let c = columns(available)
        let rows = (count + c - 1) / c
        return CGFloat(rows) * cellHeight + CGFloat(max(0, rows - 1)) * spacing
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 496
        return CGSize(width: width, height: Self.height(width, count: subviews.count))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let c = Self.columns(bounds.width)
        let width = Self.cellWidth(bounds.width)
        for (offset, subview) in subviews.enumerated() {
            let row = offset / c
            let column = offset % c
            let count = min(c, subviews.count - row * c)
            let rowWidth = CGFloat(count) * width + CGFloat(count - 1) * Self.spacing
            let x = bounds.minX + (bounds.width - rowWidth) / 2 + CGFloat(column) * (width + Self.spacing)
            let y = bounds.minY + CGFloat(row) * (Self.cellHeight + Self.spacing)
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: Self.cellHeight))
        }
    }
}
struct MainView: View {
    @ClipboardViewState private var visibleCache=VisibleHistoryCache()
    @ObservedObject var store: Store
    @ClipboardViewState private var search = ""
    @ClipboardViewState private var tab = "All"
    @ClipboardViewState private var filter = "All types"
    @ClipboardViewState private var sortOrder = "Newest"
    @ClipboardViewState private var sourceFilter = ""
    @ClipboardViewState private var dateFilter = "Any time"
    @Environment(\.colorScheme) private var systemScheme
    @ClipboardViewState private var selection = Set<UUID>()
    @ClipboardViewState private var selectionAnchor: UUID? = nil
    @ClipboardViewState private var explicitlyDeselected = false
    @ClipboardViewState private var preview: Clip? = nil
    @ClipboardViewState private var showNotes = false
    @ClipboardViewState private var editingClip: Clip? = nil
    @ClipboardViewState private var rename = false
    @ClipboardViewState private var renameID: UUID? = nil
    @ClipboardViewState private var label = ""
    @ClipboardViewState private var confirm = false
    @ClipboardViewState private var deleteIDs=Set<UUID>()
    @ClipboardViewState private var bulkDelete=false
    @ClipboardViewState private var bulkItems:[Clip]=[]
    @ClipboardViewState private var clearHistory = false
    @FocusState private var searchFocused: Bool
    var results: [Clip] {
        let key=VisibleHistoryCache.Key(revision:store.historyRevision,query:search,tab:tab,filter:filter,sort:sortOrder,source:sourceFilter,date:dateFilter,queue:tab=="Queue" ? store.queue:[],minute:dateFilter=="Any time" ? 0:Int(Date().timeIntervalSince1970/60))
        return visibleCache.read(key){ computeResults() }
    }
    private func computeResults() -> [Clip] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let queueIDs = tab == "Queue" ? Set(store.queue) : []
        let query=SmartFind.Query(q)
        let cutoff=Date().addingTimeInterval(-7 * 86400)
        let unfiltered = tab == "All" && filter == "All types" && sourceFilter.isEmpty && dateFilter == "Any time"
        let candidates = unfiltered ? store.clips : store.clips.filter { c in
            (sourceFilter.isEmpty || c.app == sourceFilter) && (dateFilter == "Any time" || (dateFilter == "Today" && Calendar.current.isDateInToday(c.date)) || (dateFilter == "Last 7 days" && c.date >= cutoff)) && (tab == "All" || (tab == "Favorites" && c.favorite) || (tab == "Queue" && queueIDs.contains(c.id))) && (filter == "All types" || c.kind == filter)
        }
        let scored: [(Clip,Int)] = q.isEmpty ? [] : candidates.compactMap { c -> (Clip,Int)? in guard let score = query.score([c.title,c.text,c.app,c.summary,c.kind]+c.files.map(\.path)) else{return nil};return(c,score) }
        let matching = q.isEmpty ? candidates : scored.map{$0.0}
        if tab == "Queue" {
            let queueOrder = Dictionary(uniqueKeysWithValues: store.queue.enumerated().map { ($0.element, $0.offset) })
            return matching.sorted { (queueOrder[$0.id] ?? Int.max) < (queueOrder[$1.id] ?? Int.max) }
        }
        let pinned = matching.filter(\.isPinned).sorted { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
        if q.isEmpty && sortOrder == "Newest" && pinned.isEmpty { return matching }
        let normal = pinned.isEmpty ? matching : matching.filter { !$0.isPinned }
        if !q.isEmpty && sortOrder == "Newest" { return pinned + scored.filter{!$0.0.isPinned}.enumerated().sorted{ $0.element.1 == $1.element.1 ? $0.offset < $1.offset : $0.element.1 < $1.element.1 }.map{$0.element.0} }
        if sortOrder == "Oldest" { return pinned + normal.sorted { $0.date < $1.date } }
        if sortOrder == "A–Z" {
            return pinned + normal.map { ($0, $0.summary) }
                .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map { $0.0 }
        }
        return pinned + normal
    }
    var selected: [Clip] { let visible=results; if selection.isEmpty {return explicitlyDeselected ? [] : Array(visible.prefix(1))}; let s=visible.filter{selection.contains($0.id)}; return s.isEmpty && !explicitlyDeselected ? Array(visible.prefix(1)) : s }
    var current: Clip? { selected.first }
    private func deselectAll() {
        selection.removeAll(); selectionAnchor=nil; explicitlyDeselected=true
    }
    private func rowClick(_ clip: Clip, modifiers: NSEvent.ModifierFlags, clicks: Int) {
        explicitlyDeselected=false
        let flags = modifiers.intersection([.command,.shift,.control])
        if flags.contains(.shift) {
            let ids = results.map(\.id)
            if let index = ids.firstIndex(of: clip.id) {
                let anchor = selectionAnchor.flatMap { ids.firstIndex(of: $0) } ?? index
                let range = Set(ids[min(anchor,index)...max(anchor,index)])
                if flags.contains(.command) || flags.contains(.control) { selection.formUnion(range) }
                else { selection = range }
                if selectionAnchor == nil { selectionAnchor = ids[anchor] }
            }
            return
        }
        if flags.contains(.command) || flags.contains(.control) {
            if selection.contains(clip.id) { selection.remove(clip.id) } else { selection.insert(clip.id) }
            selectionAnchor = clip.id
            if selection.isEmpty { deselectAll() }
            return
        }
        if clicks >= 2 {
            if selection.contains(clip.id) && selection.count > 1 { _ = store.copyBatch(selected,direct:true) }
            else if !store.singleClickPaste { selection = [clip.id]; selectionAnchor = clip.id; store.paste(clip) }
            return
        }
        // Keep an existing multi-selection until the user explicitly selects another row or deselects.
        if selection.contains(clip.id) && selection.count > 1 { return }
        selection = [clip.id]; selectionAnchor = clip.id
        if store.singleClickPaste { store.paste(clip) } else { store.copy(clip) }
    }
    private func requestDelete(_ ids:Set<UUID>){
        guard !ids.isEmpty else{return};deleteIDs=ids;confirm=true
    }
    private func openBulkDelete(){
        bulkItems=results;bulkDelete=true
    }
    var accent: Color { store.themeAccent }
    var scheme: ColorScheme? { OCPTheme.scheme(store.theme) }
    var isLight: Bool { (scheme ?? systemScheme) == .light }
    var palette: OCPTheme { OCPTheme.palette(store.theme, light: isLight) }
    var backgroundColor: Color { palette.canvas }
    var panelColor: Color { palette.surface }
    func nav(_ key: String, _ symbol: String, _ count: Int) -> some View {
        Button { tab = key } label: {
            HStack(spacing: 5) { Image(systemName: symbol); Text(store.tr(key)).lineLimit(1); Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(tab == key ? accent.opacity(0.20) : panelColor.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
                .foregroundStyle(tab == key ? accent : Color.primary)
        }.buttonStyle(.plain).help(store.tr(key))
    }
    // Equal cells, independent of translated text length.
    func action(_ icon: String, _ title: String, short: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(accent).frame(width: 17, height: 17)
                Text(short).font(.system(size: 11, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }.buttonStyle(OCPToolbarButton(accent: accent, surface: panelColor))
            .help(title).accessibilityLabel(title)
    }
    var body: some View {
        let visible=results
        let activeSelection = selected
        let active = activeSelection.first
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "clipboard.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(accent).frame(width: 42, height: 42).background(panelColor, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 2) { Text("Open Clipboard").font(.system(size: 19, weight: .bold)); Text(BuildInfo.label).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary) }
                Spacer()
                Button { store.paused.toggle() } label: { Image(systemName: store.paused ? "play.circle" : "pause.circle").font(.system(size: 20)) }.buttonStyle(OCPSoftButton(accent: accent, surface: panelColor)).help(store.tr(store.paused ? "Resume capture" : "Pause capture"))
                Button { showNotes = true } label: { Image(systemName: "note.text").font(.system(size: 19)) }.buttonStyle(OCPSoftButton(accent: accent, surface: panelColor)).help(store.tr("Notes"))
                Button { store.controller?.showSettings() } label: { Image(systemName: "gearshape").font(.system(size: 19)) }.buttonStyle(OCPSoftButton(accent: accent, surface: panelColor)).help(store.tr("Settings")).keyboardShortcut(",", modifiers: .command)
            }.padding(.horizontal, 15).padding(.top, 30).padding(.bottom, 10)
            OCPAdaptiveToolbar {
                    action("doc.on.doc", store.tr("Copy"), short: store.local("Sao chép","Copy")) { _=store.copyBatch(selected) }.disabled(active == nil)
                    action("clipboard", store.tr("Paste"), short: store.local("Dán","Paste")) { _=store.copyBatch(selected,direct:true) }.disabled(active == nil)
                    action("eye", store.tr("Preview"), short: store.local("Xem trước","Preview")) { preview = current }.disabled(active == nil)
                    action("star", store.tr("Favorite"), short: store.local("Yêu thích","Favorite")) { store.favorite(Set(selected.map(\.id))) }.disabled(active == nil)
                    action("text.badge.plus", store.local("Thêm vào hàng đợi","Add to queue"), short: store.local("Hàng đợi","Queue")) { store.addQueue(selected.reversed().map(\.id)) }.disabled(active == nil || tab == "Queue")
                    action(active?.isPinned == true ? "pin.slash" : "pin", store.tr(active?.isPinned == true ? "Unpin" : "Pin note"), short: active?.isPinned == true ? store.local("Bỏ ghim","Unpin") : store.local("Ghim","Pin")) { if let c = current { store.togglePin(c.id) } }.disabled(active == nil)
                    action("macwindow", store.tr("Open floating window"), short: store.local("Cửa sổ nổi","Float")) { if let c = current { store.newNote(c) } }.disabled(active == nil)
            }.padding(.horizontal, 12).padding(.bottom, 4)
            HStack(spacing: 4) { nav("All","tray.full",store.clips.count); nav("Favorites","star",store.clips.filter(\.favorite).count); nav("Queue","list.number",store.queue.count) }.padding(.horizontal, 12).padding(.top, 10)
            if tab == "Queue" { PasteQueueView(store:store) } else {
            HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField(store.tr("Search clipboard…"), text: $search).textFieldStyle(.plain).focused($searchFocused).onSubmit { _ = store.copyBatch(selected,direct:true) }; if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless) }; Picker("", selection: $filter) { ForEach(["All types","Text","Rich text","Image","Files","Other"], id: \.self) { Text(store.tr($0)).tag($0) } }.labelsHidden().pickerStyle(.menu).frame(width: 125) }.padding(10).background(panelColor, in: RoundedRectangle(cornerRadius: 13)).padding(14)
            HStack(spacing: 8) {
                Picker("", selection: $sortOrder) { ForEach(["Newest","Oldest","A–Z"], id: \.self) { Text(store.tr($0)).tag($0) } }.labelsHidden().pickerStyle(.menu)
                Picker("", selection: $sourceFilter) { Text(store.tr("Any application")).tag(""); ForEach(Array(Set(store.clips.map(\.app))).sorted(), id: \.self) { Text($0).tag($0) } }.labelsHidden().pickerStyle(.menu)
                Picker("", selection: $dateFilter) { ForEach(["Any time","Today","Last 7 days"], id: \.self) { Text(store.tr($0)).tag($0) } }.labelsHidden().pickerStyle(.menu)
            }.padding(8).background(panelColor.opacity(0.85), in: RoundedRectangle(cornerRadius: 11)).padding(.horizontal, 14).padding(.bottom, 8)
            if activeSelection.count>1 { HStack {Text(store.language=="vi" ? "Đã chọn \(activeSelection.count) mục" : "\(activeSelection.count) selected").font(.caption);Spacer();Button(store.local("Dán tất cả","Paste all")){_=store.copyBatch(selected,direct:true)};Button(store.language=="vi" ? "Bỏ chọn (⌘D)":"Deselect (⌘D)"){deselectAll()} }.padding(.horizontal,14).padding(.bottom,6) }
            if visible.isEmpty { VStack(spacing: 10) { Spacer(); Image(systemName: search.isEmpty ? "clipboard" : "magnifyingglass").font(.system(size: 38, weight: .light)).foregroundStyle(.secondary); Text(store.tr(search.isEmpty ? "No clippings yet" : "No matching clippings")).font(.headline); Text(store.tr(search.isEmpty ? "Copy text, an image or files to get started." : "Try another search or filter.")).font(.caption).foregroundStyle(.secondary); Spacer() }.frame(maxWidth: .infinity) }
            else { List(visible) { c in
                ClipInteractiveRow(clip: c, store: store, onClick: { flags, clicks in rowClick(c,modifiers:flags,clicks:clicks) }).listRowSeparator(.hidden).listRowBackground(RoundedRectangle(cornerRadius: 12).fill(selection.contains(c.id) ? accent.opacity(0.22) : panelColor.opacity(0.68)).padding(.vertical, 3)).contextMenu {
                    Button(store.tr("Copy")) { _=store.copyBatch(selection.contains(c.id) ? selected:[c]) }; Button(store.tr("Direct paste")) { _=store.copyBatch(selection.contains(c.id) ? selected:[c],direct:true) }; Button(store.tr("Paste as plain text")) { store.paste(c, forcePlain: true) }.disabled(c.text.isEmpty); Button(store.tr("Copy trimmed text")) { store.copyTransformed(c.text.trimmingCharacters(in: .whitespacesAndNewlines)) }.disabled(c.text.isEmpty); Button(store.tr("Copy uppercase")) { store.copyTransformed(c.text.uppercased()) }.disabled(c.text.isEmpty); Button(store.tr("Copy lowercase")) { store.copyTransformed(c.text.lowercased()) }.disabled(c.text.isEmpty); Button(store.tr("Preview")) { preview = c }; Button(store.tr("Edit content")) { editingClip = c }.disabled(!c.canEditText); Button(store.tr(c.isPinned ? "Unpin" : "Pin note")) { store.togglePin(c.id) }; Button(store.tr("Open floating window")) { store.newNote(c) }; Divider(); Button(store.tr(c.favorite ? "Remove favorite" : "Add favorite")) { store.favorite([c.id]) }; Button(store.local("Đổi tên gợi nhớ","Rename clipping")) { renameID = c.id; label = c.title; rename = true }; Button(store.tr("Add to serial queue")) { store.addQueue([c.id]) }; Divider(); Button(store.local("Chọn nhiều mục để xóa…","Select multiple to delete…")){openBulkDelete()}; Button(store.tr("Delete"), role: .destructive) { requestDelete(selection.contains(c.id) ? Set(selected.map(\.id)) : [c.id]) }
                }
            }.listStyle(.inset).scrollContentBackground(.hidden).onDeleteCommand { requestDelete(Set(selected.map(\.id))) } }
            }
            HStack(spacing: 10) { Circle().fill(store.paused ? Color.orange : Color.green).frame(width: 7, height: 7); Text(store.tr(store.paused ? "Paused" : store.status)).lineLimit(1).font(.caption).foregroundStyle(.secondary); Spacer(minLength:4); HStack(spacing:4) { Image(systemName:store.liveStatus==2 ? "checkmark.icloud" : "icloud.slash").foregroundStyle(store.liveStatus==2 ? Color.green:Color.secondary);Text("Sync").foregroundStyle(.secondary) }.font(.caption).help(store.livePaired ? (store.liveStatus==2 ? "LAN connected":"LAN reconnecting") : "LAN not paired"); Divider().frame(height:12); HStack(spacing:4){Image(systemName:"internaldrive");Text(store.storageLabel).monospacedDigit()}.font(.caption).foregroundStyle(.secondary).fixedSize().help(store.language=="vi" ? "Dung lượng tệp dữ liệu cục bộ của ứng dụng, gồm lịch sử, ghi chú, ảnh nền và tệp LAN; không phải RAM." : "Local app data file sizes, including history, notes, wallpaper and LAN files; not RAM."); Menu { Button(store.language == "vi" ? (store.showMenuBarIcon ? "Ẩn icon thanh menu" : "Hiện icon thanh menu") : (store.showMenuBarIcon ? "Hide menu bar icon" : "Show menu bar icon")) { store.showMenuBarIcon.toggle() }; Button(store.tr("Focus search")) { searchFocused = true }.keyboardShortcut("f", modifiers: .command); Button(store.tr("Rename selected")) { if let c = current { renameID=c.id;label = c.title; rename = true } }; Button(store.local("Chọn nhiều mục để xóa…","Select multiple to delete…")){openBulkDelete()}; Button(store.tr("Delete selected"), role: .destructive) { requestDelete(Set(selected.map(\.id))) }; Button(store.tr("Clear non-favorites"), role: .destructive) { clearHistory = true }; Divider(); Button(store.tr("Quit Open Clipboard Pro")) { NSApp.terminate(nil) } } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize(); Text(store.windowShortcutLabel).font(.caption.monospaced()).foregroundStyle(.secondary) }.padding(12)
        }.frame(minWidth: 420, minHeight: 460).background { GeometryReader { geo in ZStack { backgroundColor; if store.theme != "AMOLED" { LinearGradient(colors: [panelColor.opacity(0.48), backgroundColor], startPoint: .topLeading, endPoint: .bottomTrailing) }; if let image=store.wallpaperImage { Image(nsImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped().opacity(store.wallpaperOpacity) } } }.clipped() }.onAppear{store.loadWallpaper()}.tint(accent).preferredColorScheme(scheme).environment(\.locale, Locale(identifier: store.language))
        .background(Button("") { _=store.copyBatch(selected,direct:true) }.keyboardShortcut(.return, modifiers: []).opacity(0).frame(width: 0,height: 0))
        .background(Button("") { if !searchFocused { explicitlyDeselected=false;selection=Set(results.map(\.id));selectionAnchor=results.first?.id } }.keyboardShortcut("a",modifiers:.command).disabled(searchFocused).opacity(0).frame(width:0,height:0))

        .background(Button("") { deselectAll() }.keyboardShortcut("d",modifiers:.command).disabled(searchFocused).opacity(0).frame(width:0,height:0))
        .sheet(item: $preview) { c in PreviewView(clip: c, store: store) }
        .sheet(item: $editingClip) { c in ClipEditView(clip: c, store: store) }
        .sheet(isPresented: $showNotes) { NoteListView(store: store) }
        .sheet(isPresented: $rename) { VStack(alignment: .leading, spacing: 14) { Text(store.tr("Rename clipping")).font(.headline); TextField(store.tr("Label"), text: $label); HStack { Spacer(); Button(store.tr("Cancel")) { rename = false }; Button(store.tr("Save")) { if let id = renameID { store.rename(id, label.trimmingCharacters(in:.whitespacesAndNewlines)) }; renameID=nil;rename = false }.keyboardShortcut(.defaultAction) } }.padding(24).frame(width: 340) }
        .sheet(isPresented:$bulkDelete){BulkDeleteView(store:store,items:bulkItems,initial:selection)}
        .alert(store.tr("Delete selected clippings?"), isPresented: $confirm) { Button(store.tr("Cancel"), role: .cancel) {deleteIDs=[]}; Button(store.tr("Delete"), role: .destructive) { store.delete(deleteIDs);selection.subtract(deleteIDs);deleteIDs=[] } } message: { Text(store.language=="vi" ? "Xóa \(deleteIDs.count) mục khỏi lịch sử cục bộ. Mục đã ghim hoặc yêu thích cũng bị xóa nếu được chọn." : "Remove \(deleteIDs.count) items from local history, including selected pinned or favorite items.") }
        .alert(store.tr("Clear non-favorite history?"), isPresented: $clearHistory) { Button(store.tr("Cancel"), role: .cancel) {}; Button(store.tr("Clear"), role: .destructive) { store.delete(Set(store.clips.filter { !$0.favorite && !$0.isPinned }.map(\.id))) } }
        .alert("Open Clipboard Pro", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        .onChange(of: tab) { _ in selection = []; selectionAnchor=nil;explicitlyDeselected=false }.onChange(of: search) { _ in selection = []; selectionAnchor=nil;explicitlyDeselected=false }.onChange(of: filter) { _ in selection = []; selectionAnchor=nil;explicitlyDeselected=false }
    }
}
struct PasteQueueView: View {
    @ObservedObject var store: Store
    @ClipboardViewState private var name = ""
    @ClipboardViewState private var naming = false
    @ClipboardViewState private var renameClip: UUID? = nil
    @ClipboardViewState private var renameSet: UUID? = nil
    @ClipboardViewState private var selectedSet: UUID? = nil
    @ClipboardViewState private var confirmLoad = false
    @ClipboardViewState private var confirmClear = false
    @ClipboardViewState private var confirmDeleteSet = false
    private var items: [Clip] {
        let map=Dictionary(store.clips.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        return store.queue.compactMap{map[$0]}
    }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(store.local("Dán tuần tự","Sequential paste")).font(.headline)
                Spacer()
                Button(store.tr("Paste next")){store.next()}.disabled(store.queue.isEmpty || store.queuePastePending)
                Button(store.tr("Clear")){confirmClear=true}.disabled(store.queue.isEmpty || store.queuePastePending)
            }
            Toggle(store.local("Cmd+V dán mục tiếp theo","Cmd+V pastes next item"),isOn:$store.queuePasteMode).disabled(store.queue.isEmpty)
            Text(store.local("Chỉ bật khi cần; hết hàng đợi sẽ tự tắt. Kéo hàng để đổi thứ tự.","Enable only when needed; turns off when empty. Drag rows to reorder.")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Picker(store.local("Bộ đã lưu","Saved sets"),selection:$selectedSet) {
                    Text(store.local("Chọn bộ…","Choose set…")).tag(nil as UUID?)
                    ForEach(store.savedQueues){set in Text(set.name+" ("+String(set.items.count)+")").tag(Optional(set.id))}
                }.labelsHidden()
                Button(store.local("Lưu bộ","Save set")){renameClip=nil;renameSet=nil;name="";naming=true}.disabled(store.queue.isEmpty || store.queuePastePending)
                Menu {
                    Button(store.local("Nạp bộ","Load set")){if store.queue.isEmpty {if let id=selectedSet{store.restoreQueueSet(id)}} else{confirmLoad=true}}
                    Button(store.local("Đổi tên bộ","Rename set")){if let set=store.savedQueues.first(where:{$0.id==selectedSet}){renameClip=nil;renameSet=set.id;name=set.name;naming=true}}
                    Button(store.local("Xóa bộ","Delete set"),role:.destructive){confirmDeleteSet=true}
                } label:{Image(systemName:"ellipsis.circle")}.disabled(selectedSet==nil || store.queuePastePending)
            }
            if items.isEmpty {
                VStack(spacing:8) { Spacer();Image(systemName:"list.number").font(.largeTitle).foregroundStyle(.secondary);Text(store.tr("Queue is empty"));Text(store.local("Chọn mục trong lịch sử rồi bấm Thêm vào hàng đợi.","Select history items and add them to the queue.")).font(.caption).foregroundStyle(.secondary);Spacer() }.frame(maxWidth:.infinity)
            } else {
                List {
                    ForEach(items){clip in
                        HStack(spacing:6){
                            Image(systemName:"line.3.horizontal").foregroundStyle(.secondary)
                            Text(String((store.queue.firstIndex(of:clip.id) ?? 0)+1)).monospacedDigit().foregroundStyle(.secondary)
                            ClipRow(clip:clip,size:store.rowSize,fontSize:store.fontSize,translate:store.tr,language:store.language)
                            Button{renameClip=clip.id;renameSet=nil;name=clip.title;naming=true}label:{Image(systemName:"pencil")}.buttonStyle(.borderless).help(store.local("Đổi tên gợi nhớ","Rename clipping"))
                            Button{store.removeFromQueue([clip.id])}label:{Image(systemName:"minus.circle")}.buttonStyle(.borderless).help(store.local("Chỉ bỏ khỏi hàng đợi","Remove from queue only"))
                        }.disabled(store.queuePastePending)
                    }.onMove{store.moveQueue(from:$0,to:$1)}
                }.listStyle(.inset).scrollContentBackground(.hidden)
            }
        }.padding(.horizontal,14).padding(.vertical,8)
        .sheet(isPresented:$naming){
            VStack(alignment:.leading,spacing:12){
                Text(renameClip != nil ? store.local("Tên gợi nhớ của mục","Clipping label") : store.local("Tên bộ hàng đợi","Queue set name")).font(.headline)
                TextField(store.tr("Label"),text:$name)
                HStack{Spacer();Button(store.tr("Cancel")){naming=false};Button(store.tr("Save")){
                    if let id=renameClip {store.rename(id,name.trimmingCharacters(in:.whitespacesAndNewlines))}
                    else if let id=renameSet{store.renameQueueSet(id,name)}
                    else{store.saveQueueSet(name);selectedSet=store.savedQueues.first(where:{$0.name==name.trimmingCharacters(in:.whitespacesAndNewlines)})?.id}
                    naming=false
                }.keyboardShortcut(.defaultAction).disabled(renameClip==nil && name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
            }.padding(24).frame(width:340)
        }
        .alert(store.local("Thay hàng đợi hiện tại?","Replace the current queue?"),isPresented:$confirmLoad){Button(store.tr("Cancel"),role:.cancel){};Button(store.local("Nạp bộ","Load set")){if let id=selectedSet{store.restoreQueueSet(id)}}}
        .alert(store.local("Xóa hàng đợi hiện tại?","Clear current queue?"),isPresented:$confirmClear){Button(store.tr("Cancel"),role:.cancel){};Button(store.tr("Clear"),role:.destructive){store.clearQueue()}}
        .alert(store.local("Xóa bộ đã lưu?","Delete saved set?"),isPresented:$confirmDeleteSet){Button(store.tr("Cancel"),role:.cancel){};Button(store.tr("Delete"),role:.destructive){if let id=selectedSet{store.deleteQueueSet(id);selectedSet=nil}}}
    }
}
struct BulkDeleteView:View {
    @ObservedObject var store:Store
    let items:[Clip]
    @Environment(\.dismiss) private var dismiss
    @ClipboardViewState private var chosen:Set<UUID> = []
    @ClipboardViewState private var confirmation=false
    init(store:Store,items:[Clip],initial:Set<UUID>){
        self.store=store;self.items=items
        _chosen=ClipboardViewState(initialValue:initial.intersection(Set(items.map(\.id))))
    }
    var vi:Bool{store.language=="vi"}
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Text(vi ? "Chọn nhiều mục để xóa":"Select multiple to delete").font(.title2.bold())
            Text(vi ? "Chỉ hiển thị các mục theo bộ lọc hiện tại. Chọn không làm thay đổi clipboard." : "Shows items from the current filter. Selecting does not change the clipboard.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(vi ? "Chọn tất cả":"Select all"){chosen=Set(items.map(\.id))}
                Button(vi ? "Bỏ chọn":"Deselect all"){chosen=[]}
                Spacer();Text(vi ? "Đã chọn \(chosen.count)":"\(chosen.count) selected").monospacedDigit()
            }
            List(items){c in
                Button {
                    if chosen.contains(c.id){chosen.remove(c.id)}else{chosen.insert(c.id)}
                } label:{
                    HStack {
                        Image(systemName:chosen.contains(c.id) ? "checkmark.square.fill":"square").foregroundStyle(chosen.contains(c.id) ? store.themeAccent:Color.secondary)
                        VStack(alignment:.leading){Text(c.summary).lineLimit(2);Text(c.app).font(.caption).foregroundStyle(.secondary)}
                        Spacer()
                        if c.favorite{Image(systemName:"star.fill").foregroundStyle(.yellow)}
                        if c.isPinned{Image(systemName:"pin.fill").foregroundStyle(store.themeAccent)}
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.frame(minHeight:220)
            HStack{Spacer();Button(store.tr("Cancel")){dismiss()};Button(vi ? "Xóa \(chosen.count) mục":"Delete \(chosen.count) items",role:.destructive){confirmation=true}.disabled(chosen.isEmpty)}
        }.padding(18).frame(minWidth:420,minHeight:400).tint(store.themeAccent)
        .alert(vi ? "Xác nhận xóa":"Confirm deletion",isPresented:$confirmation){
            Button(store.tr("Cancel"),role:.cancel){}
            Button(store.tr("Delete"),role:.destructive){store.delete(chosen);dismiss()}
        } message:{Text(vi ? "Xóa \(chosen.count) mục đã chọn khỏi lịch sử cục bộ, kể cả mục ghim hoặc yêu thích đã chọn." : "Delete \(chosen.count) selected local history items, including selected pinned and favorite items.")}
    }
}
struct NoteListView: View {
    @ObservedObject var store: Store
    @Environment(\.dismiss) var dismiss
    @ClipboardViewState private var deleteID: UUID? = nil
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Text(store.tr("Notes")).font(.title2.bold()); Spacer(); Button(store.tr("New note")) { store.newNote() }; Button(store.tr("Done")) { dismiss() } }
            if store.notes.isEmpty { Spacer(); Text(store.tr("No notes yet")).foregroundStyle(.secondary).frame(maxWidth:.infinity); Spacer() }
            else {
                List(store.notes) { note in
                    HStack {
                        Image(systemName: note.floating ? "pin.fill" : "note.text").foregroundStyle(store.themeAccent)
                        VStack(alignment:.leading) {
                            Text(note.title.isEmpty ? (note.text.isEmpty ? store.tr("Notes") : String(note.text.prefix(80))) : note.title).lineLimit(1)
                            Text(note.text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Button(store.tr("Show note")) { store.controller?.showNote(note.id) }
                        Button { deleteID = note.id } label: { Image(systemName:"trash") }.buttonStyle(.borderless).help(store.tr("Delete note"))
                    }
                }
            }
        }.padding(16).frame(width:470,height:360).tint(store.themeAccent)
        .alert(store.tr("Delete this note?"),isPresented:Binding(get:{deleteID != nil},set:{if !$0 { deleteID = nil }})) {
            Button(store.tr("Cancel"),role:.cancel) { deleteID = nil }
            Button(store.tr("Delete"),role:.destructive) { if let id = deleteID { store.controller?.deleteNote(id) }; deleteID = nil }
        }
    }
}
struct PinnedNoteView: View {
    @ObservedObject var store: Store
    let id: UUID
    @ClipboardViewState private var confirmDelete = false
    var note: PinnedNote? { store.notes.first(where: { $0.id == id }) }
    var paper: Color {
        switch note?.color {
        case "Mint": return Color(red:0.77,green:0.94,blue:0.84)
        case "Blue note": return Color(red:0.78,green:0.88,blue:1)
        case "Pink note": return Color(red:1,green:0.81,blue:0.87)
        case "Purple note": return Color(red:0.88,green:0.81,blue:0.99)
        case "White": return Color(white:0.97)
        default: return Color(red:1,green:0.94,blue:0.70)
        }
    }
    var titleBinding: Binding<String> { Binding(get:{note?.title ?? ""},set:{ value in store.editNote(id) { $0.title = value } }) }
    var textBinding: Binding<String> { Binding(get:{note?.text ?? ""},set:{ value in store.editNote(id) { $0.text = value } }) }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                TextField(store.tr("Note title"),text:titleBinding).textFieldStyle(.plain).font(.headline)
                Button { store.controller?.setNoteFloating(id, !(note?.floating ?? true)) } label: { Image(systemName: (note?.floating ?? true) ? "pin.fill" : "pin") }.buttonStyle(.borderless).help(store.tr("Keep on top"))
                Menu { ForEach(["Yellow","Mint","Blue note","Pink note","Purple note","White"],id:\.self) { color in Button(store.tr(color)) { store.editNote(id) { $0.color = color } } } } label: { Image(systemName:"paintpalette") }.menuStyle(.borderlessButton).fixedSize().help(store.tr("Note color"))
            }
            Divider()
            if let data = note?.imageData, let image = NSImage(data:data) {
                Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:150).frame(maxWidth:.infinity)
            }
            TextEditor(text:textBinding).font(.system(size:14)).scrollContentBackground(.hidden).frame(minHeight:65)
            HStack {
                Button { store.copyNote(id) } label: { Image(systemName:"doc.on.doc") }.help(store.tr("Copy"))
                Spacer()
                Button { store.controller?.hideNote(id) } label: { Image(systemName:"eye.slash") }.help(store.tr("Hide note"))
                Button { confirmDelete = true } label: { Image(systemName:"trash") }.help(store.tr("Delete note"))
            }.buttonStyle(.borderless)
        }.padding(12).frame(maxWidth:.infinity,maxHeight:.infinity).background(paper).foregroundStyle(Color.black.opacity(0.88)).environment(\.colorScheme,.light)
        .alert(store.tr("Delete this note?"),isPresented:$confirmDelete) {
            Button(store.tr("Cancel"),role:.cancel) {}
            Button(store.tr("Delete"),role:.destructive) { store.controller?.deleteNote(id) }
        }
    }
}
// Read modifiers from the mouse event itself, not from a delayed SwiftUI tap callback.
struct ClipRowClickTarget: NSViewRepresentable {
    let action: (NSEvent.ModifierFlags, Int) -> Void
    final class ClickView: NSView {
        var action: ((NSEvent.ModifierFlags, Int) -> Void)?
        private var downFlags: NSEvent.ModifierFlags = []
        private var downClicks = 1
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { downFlags=event.modifierFlags; downClicks=event.clickCount }
        override func mouseUp(with event: NSEvent) {
            guard bounds.contains(convert(event.locationInWindow,from:nil)) else { return }
            action?(downFlags,downClicks)
        }
    }
    func makeNSView(context: Context) -> ClickView { let v=ClickView();v.action=action;return v }
    func updateNSView(_ nsView: ClickView, context: Context) { nsView.action=action }
}
struct ClipInteractiveRow: View {
    let clip: Clip
    @ObservedObject var store: Store
    let onClick: (NSEvent.ModifierFlags, Int) -> Void
    @ClipboardViewState private var hovering = false
    var body: some View {
        let row = ClipRow(clip: clip, size: store.rowSize, fontSize: store.fontSize, translate: store.tr, language: store.language)
        HStack(spacing: 5) {
            row
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .overlay { ClipRowClickTarget(action:onClick) }
            VStack(alignment:.trailing,spacing:2) {
                TimelineView(.periodic(from: Date(), by: 60)) { context in
                    Text(row.age(context.date)).font(.system(size:10)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
                HStack(spacing:5) {
            Button { store.favorite([clip.id]) } label: {
                Image(systemName: clip.favorite ? "star.fill" : "star")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(clip.favorite ? Color.yellow : Color.secondary)
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }.buttonStyle(.borderless)
                .opacity(hovering || clip.favorite ? 1 : 0)
                .allowsHitTesting(hovering || clip.favorite)
                .help(store.tr(clip.favorite ? "Remove favorite" : "Add favorite"))
                .accessibilityLabel(store.tr(clip.favorite ? "Remove favorite" : "Add favorite"))
            Button { store.togglePin(clip.id) } label: {
                Image(systemName: clip.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(clip.isPinned ? store.themeAccent : Color.secondary)
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }.buttonStyle(.borderless)
                .opacity(hovering || clip.isPinned ? 1 : 0)
                .allowsHitTesting(hovering || clip.isPinned)
                .help(store.tr(clip.isPinned ? "Unpin" : "Pin note"))
                .accessibilityLabel(store.tr(clip.isPinned ? "Unpin" : "Pin note"))
                }
            }.frame(minWidth:61,alignment:.trailing)
        }.contentShape(Rectangle()).onHover { hovering = $0 }
    }
}
struct ClipEditView: View {
    let clip: Clip
    @ObservedObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ClipboardViewState private var content: String = ""
    @ClipboardViewState private var failed = false
    init(clip: Clip, store: Store) {
        self.clip = clip; self.store = store
        _content = ClipboardViewState(initialValue: clip.text)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.tr("Edit clipping")).font(.headline)
            TextEditor(text: $content).font(.system(size: store.fontSize)).frame(minHeight: 180).border(Color.secondary.opacity(0.3))
            if clip.kind == "Rich text" { Text(store.tr("Editing saves plain text; original formatting will be removed.")).font(.caption).foregroundStyle(.secondary) }
            if failed { Text(store.tr("Unable to save edited content; it may duplicate another item.")).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(store.tr("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(store.tr("Save")) { if store.editText(clip.id, content) { dismiss() } else { failed = true } }.disabled(content.isEmpty)
            }
        }.padding(20).frame(minWidth: 400, minHeight: 300).tint(store.themeAccent)
    }
}
struct ClipRow: View {
    let clip: Clip; let size: Double; let fontSize: Double; let translate: (String) -> String; let language: String
    func age(_ now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(clip.date) / 60))
        if minutes == 0 { return language == "vi" ? "Vừa xong" : "Just now" }
        if minutes < 60 { return language == "vi" ? "\(minutes) phút" : "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return language == "vi" ? "\(hours) giờ" : "\(hours)h" }
        return language == "vi" ? "\(hours / 24) ngày" : "\(hours / 24)d"
    }
    private static let iconCache: NSCache<NSString,NSImage> = {let c=NSCache<NSString,NSImage>();c.countLimit=128;return c}()
    var sourceIcon: NSImage? {
        guard !clip.bundle.isEmpty else{return nil}
        let key=clip.bundle as NSString
        if let image=Self.iconCache.object(forKey:key){return image}
        guard let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:clip.bundle) else{return nil}
        let image=NSWorkspace.shared.icon(forFile:url.path)
        Self.iconCache.setObject(image,forKey:key)
        return image
    }
    var body: some View {
        let kind = clip.kind
        let kindLabel = translate(kind)
        return HStack(spacing: 11) {
            Group { if kind == "Image" { if let image = ClipboardThumbnailCache.shared.thumbnail(clip) { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) } else { Image(systemName: "photo").font(.system(size:24)).foregroundStyle(.secondary) } } else if let file = clip.files.first { Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().aspectRatio(contentMode: .fit) } else if let icon = sourceIcon { Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit) } else { Image(systemName: kind == "Text" ? "doc.text" : "clipboard").font(.system(size: 24)).foregroundStyle(.secondary) } }.frame(width: 43, height: 43).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) { HStack { Text(kindLabel.uppercased()).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary); if clip.favorite { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.yellow) }; Spacer(minLength: 0) }; Text(String(clip.summary.prefix(512))).font(.system(size: fontSize)).lineLimit(2).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading); Text(clip.app + (kind == "Text" ? "  •  \(clip.first(.string)?.count ?? clip.text.utf8.count) B" : "")).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
        }.padding(.vertical, 4).frame(minHeight: size).accessibilityElement(children: .combine)
    }
}
struct PreviewView: View {
    let clip: Clip; @ObservedObject var store: Store; @Environment(\.dismiss) var dismiss
    var body: some View { VStack(alignment: .leading, spacing: 14) { HStack { VStack(alignment: .leading) { Text(clip.title.isEmpty ? store.tr(clip.kind) : clip.title).font(.title2.bold()); Text(clip.app + "  •  " + clip.date.formatted()).font(.caption).foregroundStyle(.secondary) }; Spacer(); Button(store.tr("Done")) { dismiss() }.keyboardShortcut(.cancelAction) }; Divider(); if let image = clip.image { Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity) } else if !clip.files.isEmpty { List(clip.files, id: \.self) { file in HStack { Text(file.path).textSelection(.enabled); Spacer(); Button(store.tr("Reveal")) { NSWorkspace.shared.activateFileViewerSelecting([file]) }; Button(store.tr("Open")) { NSWorkspace.shared.open(file) } } } } else if !clip.text.isEmpty { ScrollView { Text(clip.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) } } else { Text("Stored formats: " + clip.items.flatMap { $0.formats.keys }.joined(separator: ", ")).textSelection(.enabled) }; Spacer(); HStack { Button(store.tr("Copy")) { store.copy(clip); dismiss() }; Button(store.tr("Paste")) { dismiss(); store.paste(clip) }; Spacer() } }.padding(20).frame(width: 560, height: 420) }
}
struct ShortcutSettings: View {
    @ObservedObject var store: Store
    @ClipboardViewState private var recording: String? = nil
    @ClipboardViewState private var monitor: Any? = nil
    @ClipboardViewState private var message = ""
    @ClipboardViewState private var choosing: String? = nil
    @ClipboardViewState private var chosenCode: UInt32 = 9
    @ClipboardViewState private var command = false
    @ClipboardViewState private var control = false
    @ClipboardViewState private var option = false
    @ClipboardViewState private var shift = false
    var keyChoices: [GlobalShortcut] {
        let choices = GlobalShortcut.selectableKeys
        if let name = choosing, let current = store.globalShortcuts[name], !choices.contains(where: { $0.code == current.code }) {
            return choices + [current]
        }
        return choices
    }
    var chosenShortcut: GlobalShortcut {
        var mods: UInt32 = 0
        if command { mods |= UInt32(cmdKey) }
        if control { mods |= UInt32(controlKey) }
        if option { mods |= UInt32(optionKey) }
        if shift { mods |= UInt32(shiftKey) }
        return GlobalShortcut(code: chosenCode, modifiers: mods, key: keyChoices.first(where: { $0.code == chosenCode })?.key ?? "?")
    }
    func choose(_ name:String) {
        finish()
        let value = store.globalShortcuts[name] ?? GlobalShortcut(code: 9, modifiers: UInt32(controlKey | optionKey), key: "V")
        chosenCode = value.code
        command = value.modifiers & UInt32(cmdKey) != 0
        control = value.modifiers & UInt32(controlKey) != 0
        option = value.modifiers & UInt32(optionKey) != 0
        shift = value.modifiers & UInt32(shiftKey) != 0
        choosing = name; message = ""
    }
    func saveChoice() {
        guard let name = choosing else { return }
        let value = chosenShortcut
        guard value.isValidGlobal else { return }
        let accepted = store.controller?.setShortcut(name, value) ?? false
        if accepted { choosing = nil }
        message = accepted ? (store.language == "vi" ? "Đã lưu phím tắt." : "Shortcut saved.") : (store.language == "vi" ? "Phím tắt bị trùng hoặc không khả dụng; giữ phím cũ." : "Shortcut conflicts or is unavailable; old shortcut kept.")
    }
    var choiceEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(store.language == "vi" ? "Chọn phím" : "Choose key").font(.headline)
                Spacer()
                Picker("", selection: $chosenCode) { ForEach(keyChoices, id: \.code) { Text($0.key).tag($0.code) } }.labelsHidden().frame(width: 145)
            }
            HStack(spacing: 12) {
                Toggle("⌘ Cmd", isOn: $command)
                Toggle("⌃ Ctrl", isOn: $control)
                Toggle("⌥ Opt", isOn: $option)
                Toggle("⇧ Shift", isOn: $shift)
            }.toggleStyle(.checkbox)
            HStack {
                Text(chosenShortcut.label).font(.headline.monospaced())
                Spacer()
                Button(store.tr("Cancel")) { choosing = nil }
                Button(store.tr("Save")) { saveChoice() }.disabled(!chosenShortcut.isValidGlobal)
            }
            if !chosenShortcut.isValidGlobal { Text(store.language == "vi" ? "Chọn ⌘, ⌃ hoặc ⌥, hoặc một phím F1–F20." : "Choose Command, Control or Option, or F1–F20.").font(.caption).foregroundStyle(.secondary) }
        }.padding(10).background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }
    func finish() {
        let wasRecording=monitor != nil || recording != nil
        if let monitor = monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        recording = nil; choosing = nil
        if wasRecording {store.controller?.registerKeys()}
    }
    func record(_ name: String) {
        finish()
        store.controller?.suspendKeys()
        recording = name; message = ""
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 && event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty { finish(); return nil }
            guard let value = GlobalShortcut.capture(event) else {
                message = store.language == "vi" ? "Dùng ⌘, ⌃ hoặc ⌥ cùng phím khác, hoặc F1–F20 độc lập." : "Use Command, Control or Option with a key, or F1–F20 alone."
                return nil
            }
            let accepted = store.controller?.setShortcut(name, value) ?? false
            finish()
            message = accepted ? (store.language == "vi" ? "Đã lưu phím tắt." : "Shortcut saved.") : (store.language == "vi" ? "Phím tắt bị trùng hoặc không khả dụng; giữ phím cũ." : "Shortcut conflicts or is unavailable; old shortcut kept.")
            return nil
        }
    }
    func row(_ name: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).lineLimit(2)
                Spacer(minLength: 4)
                Button(recording == name ? (store.language == "vi" ? "Nhấn phím…" : "Press keys…") : (store.disabledShortcuts.contains(name) ? "—" : (store.globalShortcuts[name]?.label ?? "—"))) {
                    if recording == name { finish() } else { record(name) }
                }.monospaced().frame(minWidth: 80).help(store.language == "vi" ? "Gõ trực tiếp từ bàn phím" : "Record from keyboard")
                Button { choose(name) } label: { Image(systemName: "slider.horizontal.3") }
                    .help(store.language == "vi" ? "Chọn phím và phím bổ trợ" : "Choose key and modifiers")
                Button {
                    finish()
                    store.disabledShortcuts.insert(name)
                    store.controller?.registerKeys()
                } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless).disabled(store.disabledShortcuts.contains(name)).help(store.language == "vi" ? "Bỏ phím tắt" : "Remove shortcut")
            }
            if choosing == name { choiceEditor }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(store.language == "vi" ? "Khôi phục mặc định" : "Reset defaults") { finish(); store.globalShortcuts = GlobalShortcut.defaultsFor("V"); store.disabledShortcuts = []; store.controller?.registerKeys(); message = "" }
                if recording != nil { Button(store.tr("Cancel")) { finish() } }
                Spacer()
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
            Text(store.language == "vi" ? "Nhấn ô phím tắt để gõ từ bàn phím, hoặc nút tùy chỉnh để chọn từng phím. Esc để hủy ghi." : "Click the shortcut to record from keyboard, or the sliders button to choose individual keys. Esc cancels recording.").font(.caption)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    row("window", store.language == "vi" ? "Mở / ẩn clipboard" : "Show / hide clipboard")
                    row("plain", store.language == "vi" ? "Bật / tắt văn bản thuần" : "Toggle plain text")
                    row("next", store.language == "vi" ? "Dán mục tiếp theo" : "Paste next item")
                    Divider()
                    Toggle(store.tr("Enable 20 quick-paste shortcuts"), isOn: $store.quickKeys).disabled(recording != nil)
                    if store.quickKeys {
                        Text(store.language == "vi" ? "Mục gần đây" : "Recent items").font(.headline)
                        ForEach(0..<10, id: \.self) { i in row("recent\(i)", store.language == "vi" ? "Dán mục gần đây \(i+1)" : "Paste recent \(i+1)") }
                        Divider()
                        Text(store.local("Mục yêu thích","Favorites")).font(.headline)
                        ForEach(0..<10, id: \.self) { i in row("favorite\(i)", store.language == "vi" ? "Dán mục yêu thích \(i+1)" : "Paste favorite \(i+1)") }
                    }
                    Divider()
                    Button(store.tr("Open Accessibility settings")) { if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) } }
                    Text(store.tr("Accessibility is only required for direct paste.")).font(.caption).foregroundStyle(.secondary)
                }.padding(.trailing, 6)
            }
        }.onDisappear { finish() }
    }
}
// A compact native color well: the entire + opens the macOS color wheel.
private final class OCPPlusColorWell: NSColorWell {
    var customSelected = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect:NSRect) {
        let side=min(bounds.width,bounds.height)-3
        let rect=NSRect(x:bounds.midX-side/2,y:bounds.midY-side/2,width:side,height:side)
        let circle=NSBezierPath(ovalIn:rect)
        if customSelected {
            color.setStroke()
            circle.lineWidth=1.5
            circle.stroke()
            color.setFill()
            NSBezierPath(ovalIn:rect.insetBy(dx:4,dy:4)).fill()
        } else {
            NSColor.secondaryLabelColor.setStroke()
            circle.lineWidth=1
            let dash:[CGFloat]=[3,3]
            dash.withUnsafeBufferPointer { circle.setLineDash($0.baseAddress,count:$0.count,phase:0) }
            circle.stroke()
        }
        let ink:NSColor
        if customSelected, let c=color.usingColorSpace(.sRGB) {
            ink=(0.299*c.redComponent+0.587*c.greenComponent+0.114*c.blueComponent)>0.55 ? .black : .white
        } else { ink = .labelColor }
        ink.setStroke()
        let plus=NSBezierPath()
        plus.lineWidth=1.5
        plus.lineCapStyle = .round
        plus.move(to:NSPoint(x:bounds.midX-5,y:bounds.midY))
        plus.line(to:NSPoint(x:bounds.midX+5,y:bounds.midY))
        plus.move(to:NSPoint(x:bounds.midX,y:bounds.midY-5))
        plus.line(to:NSPoint(x:bounds.midX,y:bounds.midY+5))
        plus.stroke()
    }
    override func mouseDown(with event:NSEvent) {
        guard isEnabled else{return}
        openWheel()
    }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else{return false}
        openWheel()
        return true
    }
    private func openWheel() {
        activate(true)
        let panel=NSColorPanel.shared
        panel.showsAlpha=false
        panel.mode = .wheel
        panel.orderFrontRegardless()
    }
}
private struct OCPAccentColorWell: NSViewRepresentable {
    @ObservedObject var store:Store
    final class Coordinator:NSObject {
        let store:Store
        var pending:DispatchWorkItem?
        var sourceName:String?
        var sourceRGB:[Double]?
        var draft:[Double]?
        init(_ store:Store){self.store=store}
        var selectionUnchanged:Bool {
            sourceName==store.accentName && sourceRGB==store.customRGB
        }
        func cancel() {
            pending?.cancel();pending=nil;draft=nil;sourceName=nil;sourceRGB=nil
        }
        func commit() {
            guard let rgb=draft, selectionUnchanged else{cancel();return}
            cancel()
            store.applyCustomAccent(rgb)
        }
        @objc func changed(_ sender:NSColorWell) {
            guard let c=sender.color.usingColorSpace(.sRGB) else{return}
            let rgb=[Double(c.redComponent),Double(c.greenComponent),Double(c.blueComponent)].map{min(1,max(0,$0))}
            if draft==nil || !selectionUnchanged {
                cancel()
                sourceName=store.accentName;sourceRGB=store.customRGB
            }
            draft=rgb
            pending?.cancel()
            let work=DispatchWorkItem{[weak self] in self?.commit()}
            pending=work
            DispatchQueue.main.asyncAfter(deadline:.now()+0.15,execute:work)
        }
    }
    func makeCoordinator()->Coordinator{Coordinator(store)}
    func makeNSView(context:Context)->OCPPlusColorWell {
        let well=OCPPlusColorWell(frame:NSRect(x:0,y:0,width:32,height:32))
        well.isBordered=false
        well.target=context.coordinator
        well.action=#selector(Coordinator.changed(_:))
        well.setAccessibilityLabel(store.local("Chọn màu tùy chỉnh","Choose custom color"))
        well.toolTip=store.local("Mở vòng màu","Open color wheel")
        return well
    }
    func updateNSView(_ well:OCPPlusColorWell,context:Context) {
        let coordinator=context.coordinator
        if coordinator.draft != nil && !coordinator.selectionUnchanged {
            coordinator.cancel()
            well.deactivate()
        }
        well.customSelected=store.accentName=="Custom"
        if coordinator.draft==nil {
            let current=NSColor(store.themeAccent)
            if well.color != current {well.color=current;well.needsDisplay=true}
        }
        well.setAccessibilityLabel(store.local("Chọn màu tùy chỉnh","Choose custom color"))
        well.toolTip=store.local("Mở vòng màu","Open color wheel")
    }
    static func dismantleNSView(_ well:OCPPlusColorWell,coordinator:Coordinator) {
        well.deactivate()
        DispatchQueue.main.async { coordinator.commit() }
    }
}
// Keep slider tracking local; save the final position on release (or keyboard
// adjustment after a short idle interval). The app remains responsive while dragging.
private struct ResponsiveSettingSlider: View {
    @Binding var value:Double
    let range:ClosedRange<Double>
    let step:Double
    let title:(Double)->String
    @ClipboardViewState private var draft:Double = 0
    @ClipboardViewState private var dragging=false
    @ClipboardViewState private var pending=false
    @ClipboardViewState private var task:Task<Void,Never>? = nil
    init(value:Binding<Double>,in range:ClosedRange<Double>,step:Double,title:@escaping(Double)->String){
        _value=value; self.range=range; self.step=step; self.title=title
        _draft=ClipboardViewState(initialValue:value.wrappedValue)
    }
    private func commit(){
        task?.cancel();task=nil
        guard pending else{return};pending=false
        if value != draft {value=draft}
    }
    var body:some View {
        Slider(value:Binding(get:{draft},set:{v in
            draft=v;pending=true
            task?.cancel()
            if !dragging {
                task=Task { @MainActor in
                    try? await Task.sleep(nanoseconds:120_000_000)
                    guard !Task.isCancelled else{return}
                    commit()
                }
            }
        }),in:range,step:step,label:{Text(title(draft))},onEditingChanged:{editing in
            dragging=editing
            if editing {task?.cancel()}else{commit()}
        })
        .onChange(of:value){v in if !pending && !dragging {draft=v}}
        .onDisappear{commit()}
    }
}

struct OCPUpdateChoice: Identifiable, Hashable {
    let id: String
    let label: String
    let version: String
    let build: String
    let commit: String
    let digest: String
    let url: URL
}
enum OCPUpdater {
    static let repo = "trisanghy/open-clipboard-pro"
    static let asset = "OpenClipboardPro-universal.dmg"
    static func validHash(_ s:String,_ length:Int=64)->Bool {
        s.count == length && s.allSatisfy{"0123456789abcdef".contains($0)}
    }
    static func fail(_ message:String)->NSError {
        NSError(domain:"OpenClipboardUpdater",code:1,userInfo:[NSLocalizedDescriptionKey:message])
    }
    static func json<T:Decodable>(_ url:URL, as type:T.Type) async throws -> T {
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:30)
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        let (data,response)=try await URLSession.shared.data(for:request)
        guard let http=response as? HTTPURLResponse,http.statusCode==200 else{throw fail("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0): \(url.host ?? "")")}
        return try JSONDecoder().decode(type,from:data)
    }
    struct Release:Decodable {
        struct Asset:Decodable {let name:String;let digest:String?;let browser_download_url:String}
        let tag_name:String;let draft:Bool;let prerelease:Bool;let assets:[Asset]
    }
    struct Revision:Decodable {let sha:String}
    struct Preview:Decodable {let version:String;let sha256:String;let source_sha:String;let build:Int}
    static func releaseChoice(_ r:Release)->OCPUpdateChoice? {
        guard !r.draft,r.tag_name.range(of:"^v[0-9]+\\.[0-9]+\\.[0-9]+(?:-[A-Za-z0-9.\\-]+)?$",options:.regularExpression) != nil,
              let a=r.assets.first(where:{$0.name==asset}),let digest=a.digest,digest.hasPrefix("sha256:"),
              validHash(String(digest.dropFirst(7))),a.browser_download_url=="https://github.com/\(repo)/releases/download/\(r.tag_name)/\(asset)",let url=URL(string:a.browser_download_url) else{return nil}
        let v=String(r.tag_name.dropFirst().split(separator:"-")[0])
        return OCPUpdateChoice(id:r.tag_name,label:r.tag_name+(r.prerelease ? " • Pre-release":" • Stable"),version:v,build:"",commit:"",digest:String(digest.dropFirst(7)),url:url)
    }
    static func previewChoice(_ p:Preview,revision:String)->OCPUpdateChoice? {
        guard validHash(revision,40),validHash(p.source_sha,40),validHash(p.sha256),p.build>0,
              p.version.range(of:"^[0-9]+\\.[0-9]+\\.[0-9]+$",options:.regularExpression) != nil,
              let url=URL(string:"https://raw.githubusercontent.com/\(repo)/\(revision)/macos/\(asset)") else{return nil}
        return OCPUpdateChoice(id:revision,label:"v\(p.version) • Preview \(p.build) • \(p.source_sha.prefix(7))",version:p.version,build:String(p.build),commit:String(p.source_sha.prefix(7)),digest:p.sha256,url:url)
    }
    static func catalog() async -> ([OCPUpdateChoice],[String]) {
        var result:[OCPUpdateChoice]=[],errors:[String]=[]
        do {
            let releases=try await json(URL(string:"https://api.github.com/repos/\(repo)/releases?per_page=30")!,as:[Release].self)
            result += releases.compactMap{releaseChoice($0)}
        } catch {errors.append("Releases: "+error.localizedDescription)}
        do {
            let revisions=try await json(URL(string:"https://api.github.com/repos/\(repo)/commits?sha=preview-builds&path=macos%2Flatest.json&per_page=5")!,as:[Revision].self)
            for revision in revisions where validHash(revision.sha,40) {
                do {
                    let p=try await json(URL(string:"https://raw.githubusercontent.com/\(repo)/\(revision.sha)/macos/latest.json")!,as:Preview.self)
                    if let choice=previewChoice(p,revision:revision.sha),!result.contains(where:{$0.digest==choice.digest}){result.append(choice)}
                } catch {errors.append("Preview "+String(revision.sha.prefix(7))+": "+error.localizedDescription)}
            }
        } catch {errors.append("Preview: "+error.localizedDescription)}
        return (result,errors)
    }
    static func installDestination()->URL? {
        let running=Bundle.main.bundleURL.standardizedFileURL
        let name="Open Clipboard Pro.app"
        let system=URL(fileURLWithPath:"/Applications/\(name)")
        let user=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").appendingPathComponent(name)
        let fm=FileManager.default
        guard !(fm.fileExists(atPath:system.path) && fm.fileExists(atPath:user.path)),
              running.path==system.path || running.path==user.path,
              running.resolvingSymlinksInPath().path==running.path,
              fm.isWritableFile(atPath:running.deletingLastPathComponent().path) else{return nil}
        return running
    }
    // The downloaded image is never executed. Stage and verify a replacement while
    // this process is still running, then hand off to the local installer.
    static let helper = #"""
#!/bin/bash
set -euo pipefail
mode="$1"; stage="$2"; dest="$3"; pid="$4"
id=com.openclipboardpro.mac
plist=/usr/libexec/PlistBuddy
check_app() {
  local app="$1" info="$1/Contents/Info.plist"
  [[ -d "$app" && ! -L "$app" && -f "$info" ]]
  [[ "$("$plist" -c 'Print :CFBundleIdentifier' "$info")" == "$id" ]]
  /usr/bin/codesign --verify --deep --strict "$app"
}
# Keep macOS privacy identity across updates without modifying TCC or Keychain.
# All incoming artifacts must be independently verified before calling this.
ocp_preserve_signing() {
  local old="$1" new="$2" scratch="$3"
  local identity="${OCP_SIGN_IDENTITY:-}" prior="" prior_dr="" new_dr="" info="" identities=""
  local plist=/usr/libexec/PlistBuddy
  local bundle=com.openclipboardpro.mac
  [[ -d "$new" && ! -L "$new" ]] || return 1
  [[ "$("$plist" -c 'Print :CFBundleIdentifier' "$new/Contents/Info.plist")" == "$bundle" ]] || return 1
  /usr/bin/codesign --verify --deep --strict "$new" || return 1
  if [[ -e "$old" || -L "$old" ]]; then
    [[ -d "$old" && ! -L "$old" ]] || return 1
    [[ "$("$plist" -c 'Print :CFBundleIdentifier' "$old/Contents/Info.plist")" == "$bundle" ]] || return 1
    /usr/bin/codesign --verify --deep --strict "$old" || return 1
    info=$(/usr/bin/codesign -dv --verbose=4 "$old" 2>&1) || return 1
    if ! printf '%s\n' "$info" | grep -q '^Signature=adhoc$'; then
      prior_dr=$(/usr/bin/codesign -d -r- "$old" 2>&1 | sed -n 's/^designated => //p')
      [[ -n "$prior_dr" ]] || { echo 'Cannot read previous designated requirement.' >&2; return 1; }
      # A distribution-signed replacement may already share the old identity.
      if [[ -z "$identity" ]] && /usr/bin/codesign --verify --strict -R="$prior_dr" "$new" 2>/dev/null; then
        new_dr=$(/usr/bin/codesign -d -r- "$new" 2>&1 | sed -n 's/^designated => //p')
        if [[ -n "$new_dr" ]] && /usr/bin/codesign --verify --strict -R="$new_dr" "$old" 2>/dev/null; then
          echo 'OCP_SIGNING_IDENTITY_PRESERVED (compatible existing signature)'
          return 0
        fi
      fi
      /usr/bin/codesign -d --extract-certificates="$scratch/ocp-prior-cert-" "$old" >/dev/null 2>&1 || return 1
      [[ -s "$scratch/ocp-prior-cert-0" ]] || { echo 'Cannot read previous signing certificate.' >&2; return 1; }
      prior=$(/usr/bin/shasum -a 1 "$scratch/ocp-prior-cert-0" | awk '{print toupper($1)}')
      [[ "$prior" =~ ^[0-9A-F]{40}$ ]] || return 1
      if [[ -n "$identity" && "$(printf '%s' "$identity" | tr '[:lower:]' '[:upper:]')" != "$prior" ]]; then
        echo 'Refusing to change an existing persistent signing identity.' >&2; return 1
      fi
      identity="$prior"
      # Never replace an unrelated certificate-signed app with a locally
      # re-signed foreign package. Our current CI artifacts are ad-hoc.
      info=$(/usr/bin/codesign -dv --verbose=4 "$new" 2>&1) || return 1
      if ! printf '%s\n' "$info" | grep -q '^Signature=adhoc$'; then
        echo 'Incoming certificate-signed package does not match the existing identity.' >&2; return 1
      fi
    fi
  fi
  if [[ -z "$identity" ]]; then
    if [[ "${OCP_REQUIRE_PERSISTENT_SIGNING:-0}" == 1 ]]; then
      echo 'Persistent signing requires a valid local code-signing identity (OCP_SIGN_IDENTITY); existing app retained.' >&2
      /usr/bin/security find-identity -v -p codesigning >&2 || true
      return 1
    fi
    echo 'No persistent local identity requested. Ad-hoc builds may require privacy permissions again.'
    echo 'For first migration, set OCP_SIGN_IDENTITY to your own valid code-signing certificate SHA-1.'
    return 0
  fi
  [[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo 'OCP_SIGN_IDENTITY must be a 40-character certificate SHA-1.' >&2; return 1; }
  identity=$(printf '%s' "$identity" | tr '[:lower:]' '[:upper:]')
  identities=$(/usr/bin/security find-identity -v -p codesigning) || return 1
  printf '%s\n' "$identities" | awk -v wanted="$identity" '$2==wanted{found=1} END{exit !found}' || {
    echo 'Signing identity unavailable; existing application retained. No ad-hoc downgrade.' >&2; return 1;
  }
  # OCP is a single executable bundle; no nested executable frameworks.
  /usr/bin/codesign --force --sign "$identity" "$new" || return 1
  /usr/bin/codesign --verify --deep --strict "$new" || return 1
  new_dr=$(/usr/bin/codesign -d -r- "$new" 2>&1 | sed -n 's/^designated => //p')
  [[ -n "$new_dr" ]] || return 1
  if [[ -n "$prior_dr" ]]; then
    /usr/bin/codesign --verify --strict -R="$prior_dr" "$new" || return 1
    /usr/bin/codesign --verify --strict -R="$new_dr" "$old" || return 1
    echo 'OCP_SIGNING_IDENTITY_PRESERVED (mutually compatible designated requirements)'
  else
    echo 'OCP_PERSISTENT_SIGNING_ENABLED; macOS may request consent once for the new identity.'
  fi
}
if [[ "$mode" == prepare ]]; then
  dmg="$5"; hash="$6"; version="$7"; build="$8"; commit="$9"
  mounted=0
  trap 'if [[ "$mounted" == 1 ]]; then /usr/bin/hdiutil detach "$stage/mount" >/dev/null 2>&1 || true; fi' EXIT
  [[ "$(/usr/bin/shasum -a 256 "$dmg" | /usr/bin/awk '{print $1}')" == "$hash" ]]
  /usr/bin/hdiutil verify "$dmg"
  /bin/mkdir "$stage/mount"
  /usr/bin/hdiutil attach "$dmg" -readonly -nobrowse -mountpoint "$stage/mount"
  mounted=1
  app="$stage/mount/Open Clipboard Pro.app"
  check_app "$app"
  info="$app/Contents/Info.plist"
  [[ "$("$plist" -c 'Print :CFBundleShortVersionString' "$info")" == "$version" ]]
  [[ -z "$build" || "$("$plist" -c 'Print :CFBundleVersion' "$info")" == "$build" ]]
  [[ -z "$commit" || "$("$plist" -c 'Print :OpenClipboardCommit' "$info")" == "$commit" ]]
  /usr/bin/ditto "$app" "$stage/new.app"
  check_app "$stage/new.app"
  ocp_preserve_signing "$dest" "$stage/new.app" "$stage"
  /usr/bin/hdiutil detach "$stage/mount"
  mounted=0
  /bin/rm -f "$dmg"
  exit 0
fi
[[ "$mode" == install ]]
ok=0
cleanup() {
  if [[ "$ok" == 1 ]]; then /bin/rm -rf "$stage"; return; fi
  if [[ -d "$stage/previous.app" ]]; then
    if [[ -e "$dest" ]]; then /bin/mv "$dest" "$stage/failed.app" || true; fi
    if [[ ! -e "$dest" ]]; then /bin/mv "$stage/previous.app" "$dest" || true; fi
  fi
  if [[ -d "$dest" ]]; then /usr/bin/open "$dest" || true; fi
  /usr/bin/osascript -e 'display alert "Open Clipboard Pro" message "Update failed. The previous application was retained where possible. See the update log in the application folder."' >/dev/null 2>&1 || true
}
trap cleanup EXIT
for ((i=0;i<150;i++)); do
  if ! /bin/kill -0 "$pid" 2>/dev/null; then break; fi
  /bin/sleep 0.2
done
! /bin/kill -0 "$pid" 2>/dev/null
# Do not replace another instance if the user has reopened it during handoff.
! /usr/bin/pgrep -x OpenClipboardPro >/dev/null
check_app "$dest"
check_app "$stage/new.app"
# Recheck identity at handoff, in case the installation changed during staging.
old_info=$(/usr/bin/codesign -dv --verbose=4 "$dest" 2>&1)
if ! printf '%s\n' "$old_info" | grep -q '^Signature=adhoc$'; then
  old_dr=$(/usr/bin/codesign -d -r- "$dest" 2>&1 | sed -n 's/^designated => //p')
  new_dr=$(/usr/bin/codesign -d -r- "$stage/new.app" 2>&1 | sed -n 's/^designated => //p')
  [[ -n "$old_dr" && -n "$new_dr" ]]
  /usr/bin/codesign --verify --strict -R="$old_dr" "$stage/new.app"
  /usr/bin/codesign --verify --strict -R="$new_dr" "$dest"
fi
/bin/mv "$dest" "$stage/previous.app"
/bin/mv "$stage/new.app" "$dest"
check_app "$dest"
/usr/bin/open "$dest"
# Confirm the replacement remains running before discarding the old app.
for ((i=0;i<30;i++)); do
  if /usr/bin/pgrep -x OpenClipboardPro >/dev/null; then
    /bin/sleep 2
    if /usr/bin/pgrep -x OpenClipboardPro >/dev/null; then ok=1; exit 0; fi
  fi
  /bin/sleep 0.5
done
exit 1
"""#
    static func prepare(_ choice:OCPUpdateChoice, local:URL?, destination:URL) async throws -> URL {
        let fm=FileManager.default
        let stage=destination.deletingLastPathComponent().appendingPathComponent(".ocp-update-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:stage,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        do {
            let dmg=stage.appendingPathComponent("update.dmg")
            if let local=local {try fm.copyItem(at:local,to:dmg)}
            else {
                let (temp,response)=try await URLSession.shared.download(from:choice.url)
                defer{try? fm.removeItem(at:temp)}
                guard let http=response as? HTTPURLResponse,http.statusCode==200 else{throw fail("DMG download failed")}
                try fm.moveItem(at:temp,to:dmg)
            }
            try helper.write(to:stage.appendingPathComponent("install.sh"),atomically:true,encoding:.utf8)
            let log=stage.appendingPathComponent("update.log")
            try Data().write(to:log)
            let handle=try FileHandle(forWritingTo:log);defer{try? handle.close()}
            let process=Process();process.executableURL=URL(fileURLWithPath:"/bin/bash")
            process.arguments=[stage.appendingPathComponent("install.sh").path,"prepare",stage.path,destination.path,String(ProcessInfo.processInfo.processIdentifier),dmg.path,choice.digest,choice.version,choice.build,choice.commit]
            process.standardOutput=handle;process.standardError=handle
            try process.run();process.waitUntilExit()
            guard process.terminationStatus==0 else{
                let detail=(try? String(contentsOf:log,encoding:.utf8)) ?? ""
                throw fail("DMG verification/staging failed: "+String(detail.suffix(1400)))
            }
            return stage
        } catch {
            // If a mounted image cannot be detached, keep the staging directory.
            let mount=stage.appendingPathComponent("mount")
            let volumes=fm.mountedVolumeURLs(includingResourceValuesForKeys:nil,options:[]) ?? []
            if !volumes.contains(where:{$0.standardizedFileURL.path==mount.standardizedFileURL.path}){try? fm.removeItem(at:stage)}
            throw error
        }
    }
    static func handoff(_ stage:URL,destination:URL) throws {
        let handle=try FileHandle(forWritingTo:stage.appendingPathComponent("update.log"))
        try handle.seekToEnd()
        defer{try? handle.close()}
        let process=Process();process.executableURL=URL(fileURLWithPath:"/bin/bash")
        process.arguments=[stage.appendingPathComponent("install.sh").path,"install",stage.path,destination.path,String(ProcessInfo.processInfo.processIdentifier)]
        process.standardOutput=handle;process.standardError=handle
        try process.run()
    }
}
struct OCPUpdateView: View {
    @ObservedObject var store:Store
    @ClipboardViewState private var choices:[OCPUpdateChoice]=[]
    @ClipboardViewState private var selected:String=""
    @ClipboardViewState private var busy=false
    @ClipboardViewState private var notice=""
    @ClipboardViewState private var confirm=false
    @ClipboardViewState private var localDMG:URL? = nil
    private var choice:OCPUpdateChoice?{choices.first{$0.id==selected}}
    private func check(){
        busy=true;notice=store.local("Đang kiểm tra phiên bản…","Checking versions…")
        Task { @MainActor in
            let (items,errors)=await OCPUpdater.catalog()
            choices=items
            if !items.contains(where:{$0.id==selected}){selected=items.first?.id ?? ""}
            notice=errors.isEmpty ? store.local("Tìm thấy \(items.count) phiên bản có checksum.","Found \(items.count) verified-checksum versions.") : errors.joined(separator:"\n")
            busy=false
        }
    }
    private func update(){
        guard let c=choice,let destination=OCPUpdater.installDestination() else{
            notice=store.local("Hãy chạy ứng dụng từ Applications hoặc ~/Applications, chỉ giữ một bản cài có quyền ghi.","Run the app from Applications or ~/Applications, with one writable installation.");return
        }
        let local=localDMG
        busy=true;notice=store.local("Đang tải, kiểm tra SHA-256 và mở DMG…","Downloading, verifying SHA-256 and mounting DMG…")
        Task { @MainActor in
            do {
                let stage=try await Task.detached(priority:.userInitiated){try await OCPUpdater.prepare(c,local:local,destination:destination)}.value
                notice=store.local("Đã xác minh. Đang thoát để cập nhật…","Verified. Quitting to install…")
                store.queuePasteMode=false;store.flush();store.flushNotes();store.saveQueues()
                try OCPUpdater.handoff(stage,destination:destination)
                NSApp.terminate(nil)
            } catch {notice=error.localizedDescription;busy=false}
        }
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14){
                Label(store.local("Cập nhật ứng dụng","App updates"),systemImage:"arrow.triangle.2.circlepath").font(.title2.bold())
                Text(store.local("Đang sử dụng: ","Installed: ")+BuildInfo.label).font(.system(.caption,design:.monospaced))
                Button(store.local("Kiểm tra phiên bản","Check for versions")){check()}.disabled(busy)
                if !choices.isEmpty {
                    Picker(store.local("Chọn phiên bản","Choose version"),selection:$selected){
                        ForEach(choices){c in Text(c.label).tag(c.id)}
                    }.disabled(busy)
                    if let c=choice{
                        Text("SHA-256: "+c.digest).font(.system(.caption2,design:.monospaced)).textSelection(.enabled)
                        HStack{
                            Button(store.local("Tải và cập nhật","Download & install")){localDMG=nil;confirm=true}.buttonStyle(.borderedProminent)
                            Button(store.local("Chọn DMG đã tải…","Choose downloaded DMG…")){
                                let panel=NSOpenPanel();panel.allowedContentTypes=[UTType(filenameExtension:"dmg") ?? .data];panel.allowsMultipleSelection=false
                                if panel.runModal() == .OK {localDMG=panel.url;confirm=true}
                            }
                        }.disabled(busy)
                    }
                }
                if busy{ProgressView().controlSize(.small)}
                if !notice.isEmpty{Text(notice).font(.caption).textSelection(.enabled)}
                Text(store.local("Ứng dụng chỉ thoát sau khi xác minh và chuẩn bị bản thay thế. Không xóa lịch sử, hàng đợi hoặc cài đặt. Có thể phải cấp lại quyền Trợ năng sau khi cập nhật. Bản cũ có thể không đọc được dữ liệu do bản mới tạo; nên sao lưu trước khi hạ phiên bản.","The app quits only after verification and staging. History, queues and preferences are not removed. Accessibility may need to be granted again. Older versions may not read newer data; back up before downgrading.")).font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(16)
        }.alert(store.local("Cài phiên bản đã chọn?","Install selected version?"),isPresented:$confirm){
            Button(store.tr("Cancel"),role:.cancel){}
            Button(store.local("Cập nhật và mở lại","Install and relaunch")){update()}
        }message:{Text((choice?.label ?? "")+"\n"+store.local("Ứng dụng sẽ tự thoát khi DMG đã được kiểm tra. Bạn có thể đang hạ phiên bản.","The app will quit after DMG verification. This may be a downgrade."))}
    }
}

struct SettingsView: View {
    @ObservedObject var store: Store
    var onClose: () -> Void
    @ClipboardViewState private var login = false
    private var loginBinding: Binding<Bool> {
        Binding(get: { login }, set: { enabled in
            let service = SMAppService.mainApp
            do {
                if enabled { try service.register() } else { try service.unregister() }
            } catch {
                store.status = "Login item: \(error.localizedDescription)"
            }
            login = service.status == .enabled
        })
    }
    private func refreshLoginStatus() {
        let enabled = SMAppService.mainApp.status == .enabled
        if login != enabled { login = enabled }
    }
    @Environment(\.colorScheme) private var settingsScheme
    @ClipboardViewState private var selectedTab = "General"
    private let tabs=["General","Appearance","Sounds","Shortcuts","Privacy","Data","Updates","About"]
    var body: some View { VStack(alignment: .leading, spacing: 12) {
        HStack { Text(store.tr("Settings")).font(.title2.bold()); Spacer(); Button(store.tr("Done")) { onClose() }.keyboardShortcut(.cancelAction) }
        Picker("",selection:$selectedTab){ForEach(tabs,id:\.self){Text($0=="About" ? store.local("Giới thiệu","About") : $0=="Updates" ? store.local("Cập nhật","Updates"):store.tr($0)).tag($0)}}.pickerStyle(.segmented).labelsHidden()
        Group {
          switch selectedTab {
          case "General":
            ScrollView { Form { Picker(store.tr("Language"), selection: $store.language) { ForEach(Store.localeNames, id: \.0) { locale in Text(locale.1).tag(locale.0) } }; Picker(store.tr("History limit"), selection: $store.limit) { Text("100").tag(100); Text("1,000").tag(1000); Text("5,000").tag(5000); Text("10,000").tag(10000); Text(store.tr("Unlimited")).tag(0) }; Toggle(store.tr("Paste text without formatting"), isOn: $store.plain); Toggle(store.local("Bấm một lần để dán trực tiếp","Single click to paste directly"), isOn: $store.singleClickPaste); Text(store.singleClickPaste ? (store.language == "vi" ? "Bấm một lần hoặc bấm đúp: dán trực tiếp. Giữ Command hoặc Shift để chọn nhiều mục." : "Single or double click: paste directly. Hold Command or Shift to select multiple items.") : (store.language == "vi" ? "Bấm một lần: sao chép. Bấm đúp: dán trực tiếp." : "Click once to copy. Double-click to paste.")).font(.caption).foregroundStyle(.secondary); Toggle(store.tr("Launch at login"), isOn: loginBinding).onAppear(perform: refreshLoginStatus).onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshLoginStatus() }; Text(store.local("Khi đăng nhập macOS, ứng dụng chạy nền và không mở cửa sổ. Mở bằng icon hoặc phím tắt.", "At macOS login, the app runs in the background without opening a window. Reopen from the icon or shortcut.")).font(.caption).foregroundStyle(.secondary); Toggle(store.tr("Keep window on top"), isOn: $store.floating); Toggle(store.local("Hiện icon trên thanh menu","Show menu bar icon"), isOn:$store.showMenuBarIcon); Text(store.language == "vi" ? "Khi ẩn icon, ứng dụng vẫn chạy; mở lại bằng phím tắt hoặc icon Dock." : "When hidden, the app keeps running; reopen with the shortcut or Dock icon.").font(.caption).foregroundStyle(.secondary); Text(store.tr("Favorites do not count against the history limit.")).font(.caption).foregroundStyle(.secondary) }.padding(16).frame(maxWidth:.infinity,alignment:.leading) }
          case "Appearance":
            ScrollView { VStack(alignment:.leading,spacing:12) {
                OCPThemeGrid(store: store)
                Divider()
                Text(store.local("Hình nền cá nhân","Personal wallpaper")).font(.headline)
                HStack {Button(store.local("Chọn ảnh…","Choose image…")){store.chooseWallpaper()};Button(store.local("Xóa ảnh","Remove image")){store.removeWallpaper()}.disabled(store.wallpaperImage==nil)}
                ResponsiveSettingSlider(value:$store.wallpaperOpacity,in:0...0.65,step:0.05){v in (store.language=="vi" ? "Độ hiện hình nền: ":"Wallpaper visibility: ")+String(Int((v*100).rounded()))+"%"}
                if let image=store.wallpaperImage{Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:100)}
                Divider()
                ResponsiveSettingSlider(value:$store.fontSize,in:11...20,step:1){v in (store.language=="vi" ? "Cỡ chữ: ":"Text size: ")+String(Int(v))}
                ResponsiveSettingSlider(value:$store.rowSize,in:52...110,step:2){v in store.tr("Row height")+": "+String(Int(v))}
                ResponsiveSettingSlider(value:$store.opacity,in:0.6...1,step:0.05){v in store.tr("Window opacity")+": "+String(Int((v*100).rounded()))+"%"}
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading) }
          case "Sounds":

            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Toggle(store.tr("Enable sounds"),isOn:$store.soundEnabled)
                    Picker(store.tr("Sound theme"),selection:$store.soundTheme) { ForEach(ClipboardSound.themes,id:\.self) { Text(store.tr($0)).tag($0) } }
                    ResponsiveSettingSlider(value:$store.soundVolume,in:0...1,step:0.05){v in store.tr("Sound volume")+" "+String(Int((v*100).rounded()))+"%"}
                    Divider()
                    HStack { Toggle(store.tr("Copy sound"),isOn:$store.soundCopy); Spacer(); Button(store.tr("Listen")) { store.playCue(.copy,preview:true) } }
                    HStack { Toggle(store.tr("Paste shortcut sound"),isOn:$store.soundPaste); Spacer(); Button(store.tr("Listen")) { store.playCue(.paste,preview:true) } }
                    HStack { Toggle(store.tr("Direct paste sound"),isOn:$store.soundDirect); Spacer(); Button(store.tr("Listen")) { store.playCue(.direct,preview:true) } }
                    HStack { Toggle(store.local("Âm chọn tất cả (⌘A)","Select all sound (⌘A)"),isOn:$store.soundSelectAll); Spacer(); Button(store.tr("Listen")) { store.playCue(.selectAll,preview:true) } }
                    HStack { Toggle(store.local("Âm cắt (⌘X)","Cut sound (⌘X)"),isOn:$store.soundCut); Spacer(); Button(store.tr("Listen")) { store.playCue(.cut,preview:true) } }
                    Text(store.language == "vi" ? "Âm phím tắt nhận biết ⌘X, ⌘A, ⌘V và ⌘⇧V; không xác nhận thao tác thành công. Cần quyền Trợ năng và có thể cần Giám sát đầu vào khi dùng ngoài app; không lưu phím hay văn bản. Âm tự tổng hợp, không tải mạng." : "Shortcut cues observe ⌘X, ⌘A, ⌘V and ⌘⇧V, not action completion. Outside the app, Accessibility and possibly Input Monitoring are required; no keys or text are stored. Original offline synthesized sounds.").font(.caption).foregroundStyle(.secondary)
                    Divider()
                    Text(store.local("Âm thanh hệ thống","System interface sounds")).font(.headline)
                    Text(store.language=="vi" ? "Tắt hiệu ứng giao diện macOS nói chung, không riêng copy/paste. Âm do ứng dụng khác phát có thể vẫn còn.":"Changes general macOS interface effects, not only copy/paste. Other apps may still play sounds.").font(.caption).foregroundStyle(.secondary)
                    HStack {Button(store.local("Tắt âm giao diện","Disable interface sounds")){store.changeSystemEffects(false)};Button(store.local("Bật lại","Enable again")){store.changeSystemEffects(true)}}.disabled(store.systemEffectsBusy)
                    Button(store.local("Mở cài đặt âm thanh","Open Sound settings")){if let u=URL(string:"x-apple.systempreferences:com.apple.Sound-Settings.extension"){NSWorkspace.shared.open(u)}}
                    if !store.systemEffectsNotice.isEmpty {Text(store.systemEffectsNotice).font(.caption).foregroundStyle(.secondary)}
                    Button(store.tr("Open Accessibility settings")) { if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) } }
                    Button(store.local("Mở Giám sát đầu vào","Open Input Monitoring")) { if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") { NSWorkspace.shared.open(url) } }
                    Button(store.language == "vi" ? "Kiểm tra lại quyền" : "Retry permissions") { store.controller?.configurePasteMonitor() }
                    if !store.pasteMonitorNotice.isEmpty { Text(store.pasteMonitorNotice).font(.caption).foregroundStyle(.orange) }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(16)
            }
          case "Shortcuts":
            ShortcutSettings(store: store).padding(16)
          case "Privacy":
            ScrollView { VStack(alignment: .leading, spacing: 10) { Toggle(store.tr("Ignore concealed, transient and Handoff data"), isOn: $store.skipPrivate); Text(store.tr("Ignored application bundle IDs (comma separated)")).font(.caption); TextEditor(text: $store.ignored).font(.system(.caption, design: .monospaced)).frame(height: 90).border(.secondary.opacity(0.3)); Text(store.tr("Clipboard history is saved locally in your user account. Sensitive data may not be marked by its source application; pause recording before copying secrets. Backups and sync files are not encrypted by this app.")).font(.caption).foregroundStyle(.secondary); }.frame(maxWidth: .infinity, alignment: .leading).padding(16) }
          case "Updates":
            OCPUpdateView(store:store)
          case "About":
            ScrollView { VStack(alignment:.leading,spacing:12) { Text("Open Clipboard Pro · "+BuildInfo.label).font(.headline); TrisanghyEcosystemCredits(vietnamese:store.language=="vi") }.padding(16) }
          default:
            ScrollView { VStack(alignment: .leading, spacing: 12) { LANPairView(store:store); Divider(); Text(store.tr("Backup & optional folder sync")).font(.headline); HStack { Button(store.tr("Export backup")) { store.exportArchive() }; Button(store.tr("Import backup")) { store.importArchive() } }; Divider(); Text(store.tr("Select a folder in iCloud Drive or another trusted file-sync service on each Mac. Favorites only by default. No automatic upload without choosing a folder.")).font(.caption); Text(store.syncPath.isEmpty ? store.tr("Sync disabled") : store.syncPath).font(.caption).textSelection(.enabled); Toggle(store.tr("Sync entire history (including potentially sensitive contents)"), isOn: $store.syncAll); HStack { Button(store.tr("Choose folder…")) { store.chooseSync() }; Button(store.tr("Sync now")) { store.sync(force:true) }.disabled(store.syncPath.isEmpty); Button(store.tr("Disable")) { store.syncPath = "" }.disabled(store.syncPath.isEmpty) }; }.frame(maxWidth: .infinity, alignment: .leading).padding(16) }
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        Text("Open Clipboard Pro " + BuildInfo.label + " • Native macOS").font(.caption).foregroundStyle(.secondary)
    }.padding(16).frame(minWidth: 440, minHeight: 300, maxHeight: .infinity, alignment: .topLeading)
        .background(OCPTheme.palette(store.theme,light:settingsScheme == .light).canvas)
        .tint(store.themeAccent).preferredColorScheme(OCPTheme.scheme(store.theme))
        .environment(\.locale,Locale(identifier:store.language)) }
}

// Platform crypto bridge for shared LAN transport. No private key or code is persisted.
private final class LANKey { let key = P256.KeyAgreement.PrivateKey() }
@_cdecl("ocp_crypto_generate") func lanCryptoGenerate(_ out: UnsafeMutablePointer<UInt8>) -> UnsafeMutableRawPointer? {
    let k = LANKey(); let pub = k.key.publicKey.x963Representation
    pub.copyBytes(to: out,count:65); return Unmanaged.passRetained(k).toOpaque()
}
@_cdecl("ocp_crypto_derive") func lanCryptoDerive(_ ctx: UnsafeMutableRawPointer,_ pub: UnsafePointer<UInt8>,_ out: UnsafeMutablePointer<UInt8>) -> Int32 {
    do { let k = Unmanaged<LANKey>.fromOpaque(ctx).takeUnretainedValue(); let peer = try P256.KeyAgreement.PublicKey(x963Representation:Data(bytes:pub,count:65)); let secret = try k.key.sharedSecretFromKeyAgreement(with:peer); secret.withUnsafeBytes { out.update(from:$0.bindMemory(to:UInt8.self).baseAddress!,count:32) }; return 1 } catch { return 0 }
}
@_cdecl("ocp_crypto_free") func lanCryptoFree(_ ctx: UnsafeMutableRawPointer) { Unmanaged<LANKey>.fromOpaque(ctx).release() }
@_cdecl("ocp_crypto_hash") func lanCryptoHash(_ p:UnsafePointer<UInt8>,_ n:Int32,_ out:UnsafeMutablePointer<UInt8>) -> Int32 {
    guard n>0 else { return 0 }; Data(SHA256.hash(data:Data(bytes:p,count:Int(n)))).copyBytes(to:out,count:32); return 1
}
@_cdecl("ocp_crypto_random") func lanCryptoRandom(_ out:UnsafeMutablePointer<UInt8>,_ n:Int32) -> Int32 { SecRandomCopyBytes(kSecRandomDefault,Int(n),out) == errSecSuccess ? 1:0 }
@_cdecl("ocp_crypto_box") func lanCryptoBox(_ enc:Int32,_ key:UnsafePointer<UInt8>,_ p:UnsafePointer<UInt8>,_ n:Int32,_ out:UnsafeMutablePointer<UInt8>,_ cap:Int32) -> Int32 {
    do { let k=Data(bytes:key,count:32), d=Data(bytes:p,count:Int(n)); let result = try enc != 0 ? PortableSync.seal(d,key:k,limit:1024*1024*1024+131072) : PortableSync.open(d,key:k,limit:1024*1024*1024+131072); guard result.count <= Int(cap) else { return 0 }; result.copyBytes(to:out,count:result.count); return Int32(result.count) } catch { return 0 }
}
struct LANPairView: View {
    @ObservedObject var store: Store
    @ClipboardViewState private var limitText=""
    @ClipboardViewState private var limitError=false
    @ClipboardViewState private var state = 0
    @ClipboardViewState private var remaining = 0
    @ClipboardViewState private var info = ""
    @ClipboardViewState private var code = ""
    @ClipboardViewState private var ip = ""
    @ClipboardViewState private var entered = ""
    @ClipboardViewState private var result = ""
    let clock = Timer.publish(every:0.25,on:.main,in:.common).autoconnect()
    func tr(_ vi:String,_ en:String)->String { store.local(vi,en) }
    func read(_ f:(UnsafeMutablePointer<CChar>?,Int32)->Int32)->String {
        var b=[CChar](repeating:0,count:1024); _=b.withUnsafeMutableBufferPointer { f($0.baseAddress,Int32($0.count)) }; return String(cString:b)
    }
    private func saveLimit(){
        guard let value=Store.parseLiveLimit(limitText) else{limitError=true;return}
        store.liveLimitMB=value;limitText=value;limitError=false
    }
    func payload()->Data? {
        do { let texts=store.clips.filter{$0.favorite && $0.kind=="Text"}.map(\.text); return texts.isEmpty ? Data():try PortableSync.encode(texts) }
        catch { result=tr("Văn bản vượt giới hạn trao đổi.","Text exceeds exchange limit."); return nil }
    }
    func start(_ host:Bool) {
        guard let p=payload() else{return}; result=""; entered=""
        let ok=p.withUnsafeBytes { b in host ? ocp_lan_host(b.bindMemory(to:UInt8.self).baseAddress,Int32(p.count)) : ip.withCString { ocp_lan_connect($0,b.bindMemory(to:UInt8.self).baseAddress,Int32(p.count)) } }
        if ok==0 {result=tr("Không thể bắt đầu.","Could not start.")}
    }
    func tick() {
        let next=Int(ocp_lan_state())
        if next==0 && state==0 {return}
        let seconds=Int(ocp_lan_remaining()), message=read(ocp_lan_text), token=read(ocp_lan_code)
        if state != next {state=next};if remaining != seconds {remaining=seconds};if info != message {info=message};if code != token {code=token}
        if state==9 {
            var trust=[UInt8](repeating:0,count:33)
            let trusted=trust.withUnsafeMutableBufferPointer{ocp_lan_trust($0.baseAddress,Int32($0.count))}
            let n=ocp_lan_take(nil,0)
            guard n>=0 && n<=PortableSync.maxBytes else{return}
            var b=[UInt8](repeating:0,count:max(1,Int(n)))
            let got=b.withUnsafeMutableBufferPointer { ocp_lan_take($0.baseAddress,Int32($0.count)) }
            guard got==n else{return}
            do { let texts = n==0 ? []:try PortableSync.decode(Data(b.prefix(Int(n)))); try store.mergeLANFavorites(texts); guard trusted==33 else{throw CocoaError(.fileReadCorruptFile)};try store.persistPairing(Data(trust)); result=tr("Đã ghép đôi. Tự kết nối và đồng bộ văn bản mới.","Paired. Auto reconnect and sync new text.") }
            catch {result=tr("Không nhập được dữ liệu.","Could not import data.")}
            state=0
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(tr("Ghép đôi qua Wi-Fi / LAN","Pair over Wi-Fi / LAN")).font(.headline)
            Text(tr("Ghép đôi một lần; hai máy tự kết nối lại. Đồng bộ văn bản, ảnh PNG và tệp nhỏ. Tạm dừng ghi nhận cũng tạm dừng chia sẻ.","Pair once; both devices reconnect. Sync text, PNG images and small files. Pausing capture also pauses sharing.")).font(.caption)
            HStack {
                Text(tr("Ngưỡng tự gửi ảnh/tệp","Automatic image/file limit"))
                Spacer()
                TextField("5",text:$limitText).frame(width:110).onSubmit{saveLimit()}
                Text("MiB")
                Button(tr("Lưu","Save")){saveLimit()}
            }.onAppear{limitText=store.liveLimitMB}
            if limitError {Text(tr("Nhập số nguyên không âm; 0 = không đặt ngưỡng.","Enter a nonnegative whole number; 0 = no configured threshold.")).font(.caption).foregroundStyle(.red)}
            Text(tr("Mặc định 5 MiB; nhập số bất kỳ hoặc 0 để bỏ ngưỡng tự gửi. Giới hạn kỹ thuật hiện tại: \(store.liveTechnicalLimitMB) MiB/gói, tùy RAM và máy đối diện. Tải theo nhu cầu chưa hỗ trợ.","Default 5 MiB; enter any nonnegative integer or 0 for no configured threshold. Current technical limit: \(store.liveTechnicalLimitMB) MiB/packet, based on RAM and peer. On-demand delivery is not implemented.")).font(.caption).foregroundStyle(.secondary)
            if store.livePaired {Text(store.liveStatus==2 ? tr("Đã kết nối · Đồng bộ trực tiếp","Connected · Live sync") : store.liveStatus==3 ? tr("Không mở được cổng LAN","LAN port unavailable") : tr("Đã ghép đôi · Đang tự kết nối","Paired · Reconnecting")).foregroundStyle(store.liveStatus==2 ? Color.green:Color.secondary);Button(tr("Quên thiết bị","Forget device")){store.forgetPairing()};if !store.liveNotice.isEmpty{Text(store.liveNotice).font(.caption)}}
            HStack {
                Button(tr("Cho phép ghép đôi","Allow pairing")) {start(true)}.disabled(store.livePaired || ![0,3,10].contains(state))
                Button(tr("Quét thiết bị","Scan devices")) {result=""; _=ocp_lan_scan()}.disabled(store.livePaired || ![0,3,10].contains(state))
                Button(tr("Hủy","Cancel")) {ocp_lan_stop(); state=0; result=""}
            }
            if [1,4,5,6,7,8].contains(state) { Text(tr("Thời gian còn lại: ","Time remaining: ")+String(format:"%02d:%02d",remaining/60,remaining%60)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            if state==3 {
                ForEach(info.split(separator:"\n").map(String.init),id:\.self) { peer in Button(peer) {ip=peer;start(false)} }
                if info.isEmpty {Text(tr("Không thấy thiết bị. Có thể nhập IP nội bộ bên dưới.","No devices found. Enter local IP below.")).font(.caption)}
            }
            if !store.livePaired && [0,3,10].contains(state) { HStack { TextField(tr("IP nội bộ của máy kia","Peer local IP"),text:$ip);Button(tr("Kết nối","Connect")){start(false)}.disabled(ip.isEmpty) } }
            if state==1 {Text(tr("Đang chờ máy kia quét và chọn thiết bị. Còn \(info) lượt kết nối.","Waiting for peer to scan and connect. \(info) connection attempts left."))}
            if state==2 {ProgressView(tr("Đang quét…","Scanning…"))}
            if state==4 || state==8 {ProgressView(tr("Đang kết nối / trao đổi…","Connecting / exchanging…"))}
            if state==5 || state==7 {Text(code).font(.system(size:32,weight:.semibold,design:.monospaced)).textSelection(.disabled);Text(tr("Nhập mã này trên máy kia. Chỉ chấp nhận thiết bị bạn đang thao tác.","Enter this code on the other device. Only approve the device you are operating."))}
            if state==6 {HStack {TextField(tr("Mã 6 số","6-digit code"),text:$entered).onChange(of:entered){entered=String($0.filter{$0.isASCII && $0.isNumber}.prefix(6))};Button(tr("Xác nhận mã","Confirm code")){_ = entered.withCString { ocp_lan_submit($0) };entered=""}.disabled(entered.count != 6)};if !info.isEmpty {Text(tr("Sai mã. Còn \(info) lần.","Wrong code. \(info) attempts left.")).foregroundStyle(.orange)}}
            if state==7 {Button(tr("Đồng ý trao đổi mục yêu thích","Approve favorite exchange")){_=ocp_lan_approve()}.buttonStyle(.borderedProminent)}
            if state==10 {Text(tr("Kết nối thất bại hoặc hết hạn: ","Connection failed or expired: ")+info).foregroundStyle(.orange)}
            if !result.isEmpty {Text(result).font(.caption)}
        }.onReceive(clock){_ in tick()}.onDisappear {ocp_lan_stop()}
    }
}

func runStorageSelfTest() throws {
    guard SmartFind.score("dien thoai",["Điện thoại"])==0, SmartFind.score("clibpoard",["clipboard"]) != nil, SmartFind.score("zzzzz",["clipboard"]) == nil else{throw CocoaError(.fileReadCorruptFile)}
    guard ocp_lan_selftest() == 0, ocp_live_selftest() == 0 else { throw CocoaError(.fileReadCorruptFile) }
    print("PASS LAN native ECDH, directional keys, AES-GCM and tamper rejection")
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ocp-test-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func verify(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw NSError(domain: "OpenClipboardSelfTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }
    let testKey = Data(repeating: 0, count: 32)
    let testPacket = Data([79,67,80,49,0,0,0,0,0,0,0,0,0,0,0,0,150,167,41,61,35,96,75,110,100,78,173,211,90,243,242,24,182,107,31,91,253,244,158,143,1,177,68,33,137,67,192,71])
    let testPlain = try PortableSync.open(testPacket, key:testKey)
    try verify(OCPAdaptiveToolbar.columns(396) == 4 && OCPAdaptiveToolbar.columns(679) == 4 && OCPAdaptiveToolbar.columns(680) == 7 && OCPAdaptiveToolbar.columns(700) == 7, "adaptive toolbar column breakpoints")
    try verify(OCPAdaptiveToolbar.cellWidth(396) == 94 && OCPAdaptiveToolbar.cellWidth(496) == 112 && OCPAdaptiveToolbar.height(396) == 86 && OCPAdaptiveToolbar.height(680) == 40, "adaptive toolbar equal widths and row heights")
    try verify(String(data:testPlain, encoding:.utf16LittleEndian) == "Xin chào", "portable AES known answer")
    let encoded = try PortableSync.encode(["Xin chào","hello"])
    let decoded = try PortableSync.decode(PortableSync.open(PortableSync.seal(encoded,key:testKey),key:testKey))
    try verify(decoded == ["Xin chào","hello"], "portable round trip")
    var tampered = testPacket; tampered[tampered.count-1] ^= 1
    try verify((try? PortableSync.open(tampered,key:testKey)) == nil, "portable tamper rejection")
    let store = Store(directory: root)
    defer { store.timer?.invalidate(); store.syncTimer?.invalidate() }
    try verify(Store.initialLanguage(nil) == "vi" && Store.initialLanguage("invalid") == "vi" && Store.initialLanguage("en") == "en", "Vietnamese default and saved language")
    let prefsName = "ocp-test-prefs-" + UUID().uuidString
    guard let prefs = UserDefaults(suiteName:prefsName) else { throw CocoaError(.fileReadCorruptFile) }
    defer { prefs.removePersistentDomain(forName:prefsName) }
    prefs.set("en",forKey:"language")
    Store.migrateLanguageDefault(prefs)
    try verify(prefs.string(forKey:"language") == "vi", "migrate legacy English")
    prefs.set("en",forKey:"language")
    Store.migrateLanguageDefault(prefs)
    try verify(prefs.string(forKey:"language") == "en", "preserve later language choice")
    prefs.set(false,forKey:"soundPaste")
    Store.migratePasteSoundDefaults(prefs)
    try verify(prefs.bool(forKey:"soundPaste"), "paste sound migration")
    prefs.set(false,forKey:"soundPaste")
    Store.migratePasteSoundDefaults(prefs)
    try verify(!prefs.bool(forKey:"soundPaste"), "paste mute preserved after migration")
    let originalLanguage=store.language
    for (code,_) in Store.localeNames {store.language=code;try verify(!store.tr("Copy").isEmpty && (code=="en" || store.tr("Copy") != "Copy"),"localized core copy "+code)}
    store.language=originalLanguage
    let a = Clip(items: [Payload(formats: [NSPasteboard.PasteboardType.string.rawValue: Data("hello tiếng Việt".utf8)])], app: "CI", bundle: "test")
    let b = Clip(items: [Payload(formats: [NSPasteboard.PasteboardType.string.rawValue: Data("second".utf8)])], app: "CI", bundle: "test")
    try verify(BatchClipboard.compose([a,b])?.formats[NSPasteboard.PasteboardType.string.rawValue] == Data("hello tiếng Việt\nsecond".utf8),"batch text order")
    try verify(Store.parseLiveLimit("1024")=="1024" && Store.parseLiveLimit("0")=="0" && Store.parseLiveLimit("999999999999999999999999")=="999999999999999999999999" && Store.parseLiveLimit("-1")==nil,"unbounded input setting")
    try verify(BatchClipboard.maxBytes == 1_073_741_824,"1 GiB batch input limit")
    let big=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.string.rawValue:Data(repeating:65,count:350_000)])],app:"CI",bundle:"test")
    try verify((BatchClipboard.compose(Array(repeating:big,count:53))?.formats[NSPasteboard.PasteboardType.string.rawValue]?.count ?? 0)>16*1024*1024,"53 item batch above old limit")
    var batchError=""
    try verify(BatchClipboard.compose([a,Clip(items:[],app:"CI",bundle:"test")],failure:{_,en in batchError=en})==nil && batchError.lowercased().contains("item 2"),"batch identifies unreadable item")
    if let fixture=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jF2sAAAAASUVORK5CYII=") { let image=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.png.rawValue:fixture])],app:"CI",bundle:"test");let mixed=BatchClipboard.compose([a,image]);try verify(mixed?.formats[NSPasteboard.PasteboardType.rtfd.rawValue] != nil && mixed?.formats[NSPasteboard.PasteboardType.html.rawValue] != nil,"batch mixed formats") }
    // Regression: Select All with 64 mixed items must retain every embedded picture.
    let batchImage=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    for x in 0..<2 {for y in 0..<2 {batchImage.setColor(NSColor.red,atX:x,y:y)}}
    let batchPNG=batchImage.representation(using:NSBitmapImageRep.FileType.png,properties:[:])!
    let batchPhoto=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.png.rawValue:batchPNG])],app:"CI",bundle:"test")
    let mixed64=(0..<64).map { i in i%2==0 ? a : batchPhoto }
    let mixedPayload=BatchClipboard.compose(mixed64)
    let wordRTF=String(data:mixedPayload?.formats[NSPasteboard.PasteboardType.rtf.rawValue] ?? Data(),encoding:.ascii) ?? ""
    try verify(wordRTF.components(separatedBy:"\\pngblip").count==33,"64 mixed items retain 32 inline RTF images")
    try verify(wordRTF.components(separatedBy:"hello ti").count==33 && wordRTF.contains("\\u"),"64 mixed items retain all Unicode text")
    try verify(wordRTF.hasPrefix("{\\rtf1") && wordRTF.hasSuffix("}"),"Word compatible RTF document")
    let mixed70=(0..<70).map { i in i%2==0 ? a : batchPhoto }
    let largeBatch=BatchClipboard.compose(mixed70)
    let largeRTF=String(data:largeBatch?.formats[NSPasteboard.PasteboardType.rtf.rawValue] ?? Data(),encoding:.ascii) ?? ""
    try verify(largeRTF.components(separatedBy:"\\pngblip").count==36,"one 70-item batch retains all 35 inline pictures")
    try verify(largeRTF.components(separatedBy:"hello ti").count==36 && largeBatch?.formats[NSPasteboard.PasteboardType.rtfd.rawValue] != nil && largeBatch?.formats[NSPasteboard.PasteboardType.html.rawValue] != nil && largeBatch?.formats[NSPasteboard.PasteboardType.string.rawValue] != nil,"one mixed batch exposes all rich and text representations")
    // Streaming output must be readable by the existing archive decoder,
    // including original image bytes, tombstones, ordering and Unicode.
    let streamURL = root.appendingPathComponent("stream-test.json")
    let streamArchive = Archive(clips:[a,batchPhoto,b],deleted:[UUID():Date(timeIntervalSinceReferenceDate:123)])
    try HistoryArchiveWriter.write(streamArchive,to:streamURL)
    let streamReload = try JSONDecoder().decode(Archive.self,from:Data(contentsOf:streamURL))
    try verify(streamReload.clips == streamArchive.clips && streamReload.deleted == streamArchive.deleted,"stream archive round trip including original image and tombstones")
    try verify(ClipboardThumbnailCache.shared.dimensionLabel(batchPhoto) == "2 × 2","image dimensions without full decode")
    let smallImage = ClipboardThumbnailCache.shared.thumbnail(batchPhoto)
    try verify(smallImage != nil && (smallImage?.size.width ?? 0) <= 96 && (smallImage?.size.height ?? 0) <= 96,"bounded thumbnail")
    ClipboardThumbnailCache.shared.clear()
    try HistoryArchiveWriter.write(Archive(clips:[],deleted:[:]),to:streamURL)
    let emptyReload = try JSONDecoder().decode(Archive.self,from:Data(contentsOf:streamURL))
    try verify(emptyReload.clips.isEmpty && emptyReload.deleted.isEmpty,"atomic replacement with empty archive")
    store.clips = [a,b]; store.rebuildIndex()
    store.addQueue([a.id,b.id,a.id])
    try verify(store.queue == [a.id,b.id], "queue unique ordered IDs")
    store.moveQueue(from:IndexSet(integer:0),to:2)
    try verify(store.queue == [b.id,a.id], "queue reorder")
    store.saveQueueSet("Customer form")
    let setID=store.savedQueues[0].id
    store.finishQueuePaste(b.id)
    try verify(store.queue == [a.id] && store.savedQueues[0].items == [b.id,a.id], "saved set unchanged by consumption")
    store.removeFromQueue([a.id])
    try verify(store.queue.isEmpty && store.clips.count==2, "remove queue only")
    store.restoreQueueSet(setID)
    store.renameQueueSet(setID,"Renamed form")
    store.rename(a.id,"Customer name")
    store.flush()
    let queueReload=Store(directory:root)
    defer {queueReload.timer?.invalidate();queueReload.syncTimer?.invalidate()}
    try verify(queueReload.queue == [b.id,a.id] && queueReload.savedQueues.first?.name=="Renamed form" && !queueReload.queuePasteMode, "queue/set restore, mode safely off")
    try verify(queueReload.clips.first(where:{$0.id==a.id})?.title=="Customer name", "clipping label persists")
    queueReload.delete([b.id])
    try verify(queueReload.queue == [a.id] && queueReload.savedQueues.first?.items == [a.id], "delete removes stale queue references")
    store.togglePin(a.id); try verify(store.clips.first(where: { $0.id == a.id })?.isPinned == true, "pin")
    try verify(!store.editText(a.id,"second"), "duplicate edit rejected")
    try verify(store.editText(a.id,"edited"), "edit")
    try verify(store.clips.first(where: { $0.id == a.id })?.text == "edited", "edited payload")
    store.newNote(store.clips.first(where: { $0.id == a.id })); try verify(store.notes.count == 1, "note create")
    store.flush(); store.flushNotes()
    let loaded = Store(directory: root)
    defer { loaded.timer?.invalidate(); loaded.syncTimer?.invalidate() }
    try verify(loaded.clips.contains(where: { $0.id == a.id && $0.isPinned && $0.text == "edited" }), "pin and edited history persistence")
    try verify(loaded.notes.first?.text == "edited", "note persistence")
    let corrupt = root.appendingPathComponent("history.json")
    let bytes = Data("not json".utf8); try bytes.write(to: corrupt)
    let broken = Store(directory: root)
    defer { broken.timer?.invalidate(); broken.syncTimer?.invalidate() }
    broken.flush()
    let remaining = try Data(contentsOf: corrupt)
    try verify(remaining == bytes, "corrupt history preserved")
    try verify(OCPUpdater.validHash(String(repeating:"a",count:64)) && !OCPUpdater.validHash(String(repeating:"z",count:64)), "updater checksum validation")
    let updatePreview=OCPUpdater.Preview(version:"0.2.7",sha256:String(repeating:"a",count:64),source_sha:String(repeating:"b",count:40),build:60)
    let pinned=OCPUpdater.previewChoice(updatePreview,revision:String(repeating:"c",count:40))
    try verify(pinned?.build=="60" && pinned?.url.absoluteString.contains(String(repeating:"c",count:40))==true, "updater immutable preview selection")
    try verify(OCPUpdater.previewChoice(updatePreview,revision:"preview-builds")==nil, "updater refuses mutable preview reference")
    let screen=NSRect(x:0,y:0,width:1440,height:900)
    try verify(Controller.hasUsableScreenArea(NSRect(x:50,y:50,width:560,height:460),screens:[screen]), "visible utility window")
    try verify(!Controller.hasUsableScreenArea(NSRect(x:2000,y:50,width:560,height:460),screens:[screen]), "recover offscreen utility window")
    try verify(!Controller.hasUsableScreenArea(NSRect(x:1420,y:50,width:560,height:460),screens:[screen]), "recover barely visible utility window")
    try verify(Controller.startsHidden(arguments: [], loginEvent: true, hasLaunchEvent: true, loginEnabled: true), "login starts hidden")
    try verify(Controller.startsHidden(arguments: [], loginEvent: false, hasLaunchEvent: false, loginEnabled: true), "eventless login starts hidden")
    try verify(!Controller.startsHidden(arguments: [], loginEvent: false, hasLaunchEvent: true, loginEnabled: true), "manual launch with login enabled shows window")
    try verify(!Controller.startsHidden(arguments: [], loginEvent: false, hasLaunchEvent: false, loginEnabled: false), "ordinary launch shows window")
    try verify(!Controller.startsHidden(arguments: ["--temporary"], loginEvent: false, hasLaunchEvent: false, loginEnabled: true), "temporary launch shows window")
    try verify(Controller.startsHidden(arguments: ["--start-hidden"], loginEvent: false, hasLaunchEvent: false, loginEnabled: false), "explicit background launch")
    try verify(Controller.clipboardSpaceBehavior.contains(.moveToActiveSpace) && !Controller.clipboardSpaceBehavior.contains(.canJoinAllSpaces), "clipboard follows active Space")
    try verify(ClipboardSound.themes.count == 50, "50 sound themes")
    var uniqueWaves = Set<Data>()
    for theme in ClipboardSound.themes.indices {
        for cue in ClipboardCue.allCases {
            let wav = ClipboardSound.wave(theme:theme,cue:cue,volume:0.35)
            try verify(wav.count > 44 && String(data:wav.prefix(4),encoding:.ascii) == "RIFF", "sound wave header")
            try verify(NSSound(data:wav) != nil, "sound decode")
            try verify(uniqueWaves.insert(wav).inserted, "distinct sound waveform")
            let silent = ClipboardSound.wave(theme:theme,cue:cue,volume:0)
            try verify(silent.dropFirst(44).allSatisfy { $0 == 0 }, "sound mute")
        }
    }
    print("PASS macOS: pin, duplicate edit, text edit, note persistence, corrupt history protection, 250 synthesized sound cues")
}

func runOptimizationBenchmark() throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent("ocp-benchmark-"+UUID().uuidString,isDirectory:true)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:root)}
    let app=NSApplication.shared
    app.setActivationPolicy(.accessory)
    let store=Store(directory:root)
    store.timer?.invalidate();store.syncTimer?.invalidate()
    let textType=NSPasteboard.PasteboardType.string.rawValue
    func verify(_ condition:Bool,_ message:String) throws {
        if !condition {throw NSError(domain:"OCPBenchmark",code:1,userInfo:[NSLocalizedDescriptionKey:message])}
    }
    func spin(_ seconds:Double) {RunLoop.current.run(until:Date().addingTimeInterval(seconds))}
    func measure(_ name:String, repeats:Int=7,_ body:() throws -> Void) rethrows {
        print("STEP \(name)"); fflush(stdout)
        try body()
        var samples:[Double]=[],cpu:[Double]=[]
        for _ in 0..<repeats {
            let start=ProcessInfo.processInfo.systemUptime, before=clock()
            try autoreleasepool {try body()}
            samples.append((ProcessInfo.processInfo.systemUptime-start)*1000)
            cpu.append(Double(clock()-before)*1000/Double(CLOCKS_PER_SEC))
        }
        samples.sort();cpu.sort()
        print("METRIC \(name) \(samples[samples.count/2]) \(samples.last!)")
        print("CPU \(name) \(cpu[cpu.count/2])")
        print("SAMPLES \(name) \(samples.map{String($0)}.joined(separator:","))"); fflush(stdout)
    }
    let fixtures=(0..<10000).map {i in
        Clip(items:[Payload(formats:[textType:Data("Điện thoại Clipboard fixture \(i) — dữ liệu thử nghiệm".utf8)])],app:"Benchmark",bundle:"test.fixture")
    }
    let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:64,pixelsHigh:64,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    for x in 0..<64 {for y in 0..<64 {image.setColor(NSColor(red:CGFloat(x)/64,green:CGFloat(y)/64,blue:0.5,alpha:1),atX:x,y:y)}}
    let png=image.representation(using:.png,properties:[:])!
    let mixed=(0..<70).map {i in i%2==0 ? fixtures[i] : Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.png.rawValue:png])],app:"Benchmark",bundle:"test.fixture")}
    let heavy=(0..<64).map {i -> Clip in
        var bytes=Data(repeating:65,count:1024*1024)
        bytes[0]=UInt8(65+i%26);bytes[1]=UInt8(65+i/26)
        return Clip(items:[Payload(formats:[textType:bytes])],app:"Benchmark",bundle:"test.fixture")
    }
    print("FIXTURE text=10000 mixed=70 heavy_bytes=67108864")
    store.clips=Array(fixtures.prefix(1000))
    measure("index_1000"){store.rebuildIndex()}
    let exact=SmartFind.Query("dien thoai"), fuzzy=SmartFind.Query("clibpoard"), absent=SmartFind.Query("zzzzz")
    try measure("search_1000"){try verify(store.clips.filter{exact.score([$0.text,$0.app]) != nil}.count==1000,"exact 1k")}
    store.clips=fixtures
    measure("index_10000"){store.rebuildIndex()}
    try measure("search_exact_10000"){try verify(fixtures.filter{exact.score([$0.text,$0.app]) != nil}.count==10000,"exact 10k")}
    try measure("search_fuzzy_10000",repeats:5){try verify(fixtures.filter{fuzzy.score([$0.text,$0.app]) != nil}.count==10000,"fuzzy 10k")}
    try measure("search_absent_10000",repeats:5){try verify(fixtures.filter{absent.score([$0.text,$0.app]) != nil}.isEmpty,"absent 10k")}
    try measure("batch_text_1000"){let p=BatchClipboard.compose(Array(fixtures.prefix(1000)));try verify(p?.formats[textType] != nil,"text batch")}
    try measure("batch_mixed_70",repeats:5){
        let p=BatchClipboard.compose(mixed)
        let rtf=String(data:p?.formats[NSPasteboard.PasteboardType.rtf.rawValue] ?? Data(),encoding:.ascii) ?? ""
        try verify(rtf.components(separatedBy:"\\pngblip").count==36 && p?.formats[textType] != nil,"mixed 70 retains pictures")
    }
    try measure("batch_text_64m",repeats:3){let p=BatchClipboard.compose(heavy);try verify((p?.formats[textType]?.count ?? 0)==64*1024*1024+63,"64MiB text batch")}
    let archive=root.appendingPathComponent("benchmark.json")
    try measure("archive_10000",repeats:5){try HistoryArchiveWriter.write(Archive(clips:fixtures),to:archive)}
    try measure("reload_10000",repeats:5){let a=try JSONDecoder().decode(Archive.self,from:Data(contentsOf:archive));try verify(a.clips.count==10000,"reload 10k")}
    try measure("archive_64m",repeats:3){try HistoryArchiveWriter.write(Archive(clips:heavy),to:archive)}
    try measure("reload_64m",repeats:3){let a=try JSONDecoder().decode(Archive.self,from:Data(contentsOf:archive));try verify(a.clips==heavy,"reload heavy exact")}
    store.clips=fixtures
    store.rebuildIndex()
    let target=fixtures[0].id
    try measure("edit_10000"){try verify(store.editText(target,"edited fixture \(UUID().uuidString)"),"edit")}
    store.clips=fixtures;store.rebuildIndex()
    // Exercise real AppKit-hosted SwiftUI windows. No CGEvent posting or clipboard writes.
    let rect=NSRect(x:0,y:0,width:900,height:650)
    let window=NSWindow(contentRect:rect,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
    window.isReleasedWhenClosed=false
    defer {window.orderOut(nil);window.contentView=nil}
    func hostHistory(){let view=NSHostingView(rootView:MainView(store:store));window.contentView=view;view.frame=rect;window.orderFront(nil);view.layoutSubtreeIfNeeded();window.displayIfNeeded()}
    measure("ui_history_open",repeats:5){hostHistory();spin(0.02)}
    var lastTick=ProcessInfo.processInfo.systemUptime,gaps:[Double]=[]
    let timer=Timer(timeInterval:0.016,repeats:true){_ in
        let now=ProcessInfo.processInfo.systemUptime
        gaps.append((now-lastTick)*1000);lastTick=now
    }
    RunLoop.main.add(timer,forMode:.common)
    defer {timer.invalidate()}
    func scrollView(_ view:NSView)->NSScrollView? {
        if let sv=view as? NSScrollView,let document=sv.documentView,document.bounds.height>sv.contentView.bounds.height+5{return sv}
        for child in view.subviews {if let found=scrollView(child){return found}}
        return nil
    }
    spin(0.1)
    if let rootView=window.contentView,let sv=scrollView(rootView),let document=sv.documentView {
        var i=0
        try measure("ui_scroll",repeats:15){
            i+=1
            let clip=sv.contentView
            let old=clip.bounds.origin
            let maximum=max(0,document.bounds.height-clip.bounds.height)
            let y=i%2==0 ? maximum*0.2 : maximum*0.8
            clip.scroll(to:NSPoint(x:old.x,y:y));sv.reflectScrolledClipView(clip)
            window.displayIfNeeded();spin(0.02)
            try verify(abs(clip.bounds.origin.y-old.y)>0.5,"scroll position did not change")
        }
    } else {print("SKIP ui_scroll no_scrollable_native_view")}
    if let path=ProcessInfo.processInfo.environment["OCP_BENCH_SCREENSHOT"],let view=window.contentView,
       let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
        view.cacheDisplay(in:view.bounds,to:bitmap)
        if let data=bitmap.representation(using:.png,properties:[:]){try data.write(to:URL(fileURLWithPath:path))}
    }
    measure("ui_settings_open",repeats:5){
        let view=NSHostingView(rootView:SettingsView(store:store,onClose:{}))
        window.contentView=view;view.frame=rect;view.layoutSubtreeIfNeeded();window.displayIfNeeded();spin(0.02)
    }
    measure("ui_hide_reopen",repeats:7){window.orderOut(nil);hostHistory();spin(0.02)}
    print("STEP ui_burst_loop_gap"); fflush(stdout)
    gaps.removeAll();lastTick=ProcessInfo.processInfo.systemUptime
    store.clips=heavy;store.rebuildIndex()
    for i in 0..<12 {
        store.rename(heavy[i].id,"burst \(i)")
        spin(0.12)
    }
    spin(1.5)
    store.flush()
    spin(0.15)
    let restored=try JSONDecoder().decode(Archive.self,from:Data(contentsOf:store.archiveURL))
    try verify(restored.clips.count==64 && restored.clips[11].title=="burst 11","latest burst archive durable")
    if !gaps.isEmpty {gaps.sort();print("METRIC ui_burst_loop_gap \(gaps[gaps.count/2]) \(gaps.last!)")}
    else {print("SKIP ui_burst_loop_gap no_timer_samples")}
    gaps.removeAll();lastTick=ProcessInfo.processInfo.systemUptime
    window.orderOut(nil);window.contentView=nil
    print("STEP idle_cpu_percent"); fflush(stdout)
    let idleStart=clock(),idleWall=ProcessInfo.processInfo.systemUptime
    spin(3)
    let idleCPU=Double(clock()-idleStart)/Double(CLOCKS_PER_SEC)
    let wall=ProcessInfo.processInfo.systemUptime-idleWall
    let idlePercent=100*idleCPU/max(wall,0.001)
    print("METRIC idle_cpu_percent \(idlePercent) \(idlePercent)")
    print("PASS full synthetic load, durability and hosted UI benchmark")
}
if CommandLine.arguments.contains("--optimization-benchmark") {
    do { try runOptimizationBenchmark(); exit(0) }
    catch { fputs("FAIL optimization benchmark: \(error)\n",stderr); exit(1) }
}

if CommandLine.arguments.contains("--self-test") {
    do { try runStorageSelfTest(); exit(0) }
    catch { fputs("FAIL macOS self-test: \(error)\n", stderr); exit(1) }
}
Store.migratePasteSoundDefaults(UserDefaults.standard)
Store.migrateLanguageDefault(UserDefaults.standard)
let application = NSApplication.shared
let controller = Controller()
application.delegate = controller
application.run()

private struct TrisanghyEcosystemCredits: View {
    let vietnamese: Bool
    @ClipboardViewState private var expanded = false
    @ClipboardViewState private var selectedApp = -1
    @ClipboardViewState private var copied = ""
    private let apps: [(name:String, repo:String, icon:String, vi:String, en:String, mac:String?, win:String?, macArch:String, winArch:String?)] = [
        (#"Open Media Player"#, #"open-media-player"#, #"music.note"#, #"Trình phát nhạc và quản lý thư viện"#, #"Media player and library"#, #"/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-media-player/main/open-media-player/install-mac-stable.sh -o "$p"; /bin/bash "$p"'"#, #"powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-media-player/main/open-media-player/install-windows-stable.ps1').Content))""#, #"Apple Silicon"#, #"x64"#),
        (#"Open IPTV Pro"#, #"open-iptv-pro"#, #"tv"#, #"Xem truyền hình trực tuyến"#, #"Online television"#, #"/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-mac-stable.sh -o "$p"; /bin/bash "$p" electron'"#, #"powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-windows-stable.ps1').Content)) -Edition electron""#, #"Apple Silicon / Intel"#, #"x64"#),
        (#"Keep Screen On"#, #"keep-screen-on-apps-schedule"#, #"display"#, #"Quản lý màn hình và lịch trình"#, #"Screen and schedule management"#, #"/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/keep-screen-on-apps-schedule/main/scripts/INSTALL_MAC_STABLE.sh -o "$p"; /bin/bash "$p"'"#, #"powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/keep-screen-on-apps-schedule/main/scripts/INSTALL_WINDOWS_STABLE.ps1').Content))""#, #"Apple Silicon / Intel"#, #"x64 / ARM64"#),
        (#"UE BOOM Control"#, #"ue-boom-control"#, #"speaker.wave.2"#, #"Quản lý và điều khiển loa"#, #"Speaker control"#, #"/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/ue-boom-control/main/ue-boom-control/scripts/install-mac-stable.sh -o "$p"; /bin/bash "$p"'"#, nil, #"Apple Silicon"#, nil),
        (#"Open Clipboard Pro"#, #"open-clipboard-pro"#, #"clipboard"#, #"Lịch sử và đồng bộ clipboard"#, #"Clipboard history and sync"#, #"/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p" --stable'"#, #"powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))""#, #"Apple Silicon / Intel"#, #"x64 / x86"#)
    ]
    private func t(_ vi:String,_ en:String)->String { vietnamese ? vi : en }
    private func homepage(_ repo:String) -> URL {
        let paths = ["open-media-player":"/#du-an", "open-iptv-pro":"/projects/open-iptv-pro/", "keep-screen-on-apps-schedule":"/projects/open-awake/", "ue-boom-control":"/ue/", "open-clipboard-pro":"/projects/open-clipboard-pro/"]
        return URL(string:"https://trisanghy.github.io" + (paths[repo] ?? "/"))!
    }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Button {
                expanded.toggle()
                if !expanded { selectedApp = -1 }
            } label: {
                HStack(spacing:8) {
                    Image(systemName:"info.circle")
                    Text(t("Credits & Khám phá ứng dụng","Credits & Discover apps")).fontWeight(.medium)
                    Spacer(minLength:4)
                    Image(systemName:expanded ? "chevron.down" : "chevron.right").font(.caption)
                }.padding(.horizontal,12).padding(.vertical,11).frame(maxWidth:.infinity,alignment:.leading)
                    .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.primary.opacity(0.09),lineWidth:1))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).frame(maxWidth:.infinity)
            if expanded {
                Text("Developed by Trisanghy").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Link("GitHub",destination:URL(string:"https://github.com/trisanghy")!)
                    Link(t("Trang chủ","Homepage"),destination:URL(string:"https://trisanghy.github.io/")!)
                }.font(.caption)
                ForEach(apps.indices,id:\.self) { i in
                    let app=apps[i]

                    Button {
                        selectedApp = selectedApp == i ? -1 : i
                    } label: {
                        HStack(spacing:9) {
                            Image(systemName:app.icon).frame(width:24)
                            Text(app.name).fontWeight(.semibold)
                            Spacer(minLength:4)
                            Image(systemName:selectedApp == i ? "chevron.down" : "chevron.right").font(.caption)
                        }.padding(.horizontal,12).padding(.vertical,11).frame(maxWidth:.infinity,alignment:.leading)
                    .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.primary.opacity(0.09),lineWidth:1))
                    .contentShape(Rectangle())
                    }.buttonStyle(.plain).frame(maxWidth:.infinity)
                    if selectedApp == i {
                        VStack(alignment:.leading,spacing:8) {
                            Text(t(app.vi,app.en)).font(.caption).foregroundStyle(.secondary)
                            Link("github.com/trisanghy/"+app.repo,destination:URL(string:"https://github.com/trisanghy/"+app.repo)!).font(.caption)
                            Link(t("Trang chủ","Homepage"),destination:homepage(app.repo)).font(.caption)
                            Link("GitHub Releases",destination:URL(string:"https://github.com/trisanghy/"+app.repo+"/releases")!).font(.caption)
                            commandRow("macOS · Stable",app.macArch,app.mac)
                            commandRow("Windows · Stable",app.winArch,app.win)
                        }.padding(.leading, 8).padding(.bottom,6)
                    }
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func commandRow(_ platform:String,_ arch:String?,_ command:String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(platform + (arch.map { " · " + $0 } ?? "")).font(.caption.weight(.medium))
                Spacer(minLength: 2)
                if let command = command {
                    Button(copied == command ? t("Đã sao chép","Copied") : t("Sao chép lệnh","Copy command")) {
                        let board = NSPasteboard.general
                        board.clearContents()
                        if board.setString(command, forType: .string) { copied = command }
                    }.controlSize(.small)
                }
            }
            if command != nil {
                Text(platform.hasPrefix("macOS")
                    ? t("1. Mở Terminal (⌘ + Space, tìm Terminal). 2. Sao chép lệnh ở trên, dán bằng ⌘ + V và nhấn Return. 3. Chờ cài đặt hoàn tất, làm theo thông báo nếu có.","1. Open Terminal (⌘ + Space, search Terminal). 2. Copy the command above, paste with ⌘ + V and press Return. 3. Wait for installation and follow any prompts.")
                    : t("1. Mở Start, tìm Windows PowerShell rồi mở. 2. Sao chép lệnh ở trên, dán bằng Ctrl + V và nhấn Enter. 3. Chờ cài đặt hoàn tất, làm theo thông báo nếu có.","1. Open Start, search for Windows PowerShell and open it. 2. Copy the command above, paste with Ctrl + V and press Enter. 3. Wait for installation and follow any prompts."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            } else {
                Text(t("Chưa phát hành trên nền tảng này","Not released on this platform")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
