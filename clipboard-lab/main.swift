import AppKit
import SwiftUI
import Carbon
import ApplicationServices
import ServiceManagement
import CryptoKit
import Security
import Combine
import ImageIO
import QuickLookThumbnailing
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
struct ClipboardViewState<Value>: DynamicProperty {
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

// Shared scroll presentation for all native OCP windows and sheets.
// Leave scrolling, selection, keyboard navigation and lazy list virtualization native.
// Use native narrow overlay indicators, without the legacy scrollbar rails.
// Scope to OCP windows that contain a probe; never modify system scroll preferences.
final class OCPNativeScrollChrome:NSView {
    private static let pendingWindows=NSHashTable<NSWindow>.weakObjects()
    static func strip(in view:NSView) {
        if let scroll=view as? NSScrollView {
            // Preserve each view's enabled axes and AppKit's native thumb tracking.
            // Overlay style avoids a reserved rail; use the small native rounded thumb.
            if scroll.scrollerStyle != .overlay { scroll.scrollerStyle = .overlay }
            if !scroll.autohidesScrollers { scroll.autohidesScrollers=true }
            for scroller in [scroll.verticalScroller,scroll.horizontalScroller].compactMap({$0}) {
                if scroller.controlSize != .small { scroller.controlSize = .small }
            }
            if scroll.borderType != .noBorder { scroll.borderType = .noBorder }
            if scroll.drawsBackground { scroll.drawsBackground=false }
            if scroll.contentView.drawsBackground { scroll.contentView.drawsBackground=false }
        }
        for child in view.subviews { strip(in:child) }
    }
    static func refresh(in window:NSWindow?) {
        guard let window, !pendingWindows.contains(window) else{return}
        pendingWindows.add(window)
        DispatchQueue.main.async { [weak window] in
            guard let window else{return}
            if let root=window.contentView { Self.strip(in:root) }
            Self.pendingWindows.remove(window)
        }
    }
    func refresh(){Self.refresh(in:window)}
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();refresh()}
    override func layout(){super.layout();refresh()}
    override func hitTest(_ point:NSPoint)->NSView?{nil}
}
struct OCPScrollChromeProbe:NSViewRepresentable {
    func makeNSView(context:Context)->OCPNativeScrollChrome{OCPNativeScrollChrome(frame:.zero)}
    func updateNSView(_ view:OCPNativeScrollChrome,context:Context){view.refresh()}
}

// Window-level hook also reaches native descendants that appear after a SwiftUI
// probe is mounted (e.g. switching a Settings tab or rebuilding a lazy list).
private final class OCPWindowHostingView<Content:View>:NSHostingView<Content> {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();OCPNativeScrollChrome.refresh(in:window)}
    override func layout(){super.layout();OCPNativeScrollChrome.refresh(in:window)}
}

// Settings: native overlay scrollbar styling without the repeated layout scans,
// masks or fade effects used elsewhere. Coalesce per window and mount.
final class OCPSettingsScrollChrome:NSView {
    private static let pendingWindows=NSHashTable<NSWindow>.weakObjects()
    private var laidOut=false
    private func scheduleStrip() {
        guard let window, !Self.pendingWindows.contains(window) else{return}
        Self.pendingWindows.add(window)
        DispatchQueue.main.async { [weak window] in
            guard let window else{return}
            defer{Self.pendingWindows.remove(window)}
            if let root=window.contentView {OCPNativeScrollChrome.strip(in:root)}
        }
    }
    override func viewDidMoveToWindow(){
        super.viewDidMoveToWindow()
        laidOut=false
        scheduleStrip()
    }
    override func layout(){
        super.layout()
        guard window != nil,!laidOut else{return}
        laidOut=true
        scheduleStrip()
    }
    override func hitTest(_ point:NSPoint)->NSView?{nil}
}
struct OCPSettingsScrollProbe:NSViewRepresentable {
    func makeNSView(context:Context)->OCPSettingsScrollChrome{OCPSettingsScrollChrome(frame:.zero)}
    func updateNSView(_ view:OCPSettingsScrollChrome,context:Context){}
}

extension View {
    func ocpSettingsScroll()->some View {
        self.scrollIndicators(.visible)
            .background(OCPSettingsScrollProbe().allowsHitTesting(false))
    }
    func ocpSoftScrollEdges(_ fade:CGFloat=10)->some View {
        self.scrollIndicators(.visible)
            .background(OCPScrollChromeProbe().allowsHitTesting(false))
            .safeAreaInset(edge:.top,spacing:0){Color.clear.frame(height:fade).allowsHitTesting(false)}
            .safeAreaInset(edge:.bottom,spacing:0){Color.clear.frame(height:fade).allowsHitTesting(false)}
            .clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
            .mask {
                VStack(spacing:0){
                    LinearGradient(colors:[Color.clear,Color.black],startPoint:.top,endPoint:.bottom).frame(height:fade)
                    Rectangle().fill(Color.black)
                    LinearGradient(colors:[Color.black,Color.clear],startPoint:.top,endPoint:.bottom).frame(height:fade)
                }.allowsHitTesting(false)
            }
    }
    // Do not fade editable text, caret or selection at the viewport boundaries.
    func ocpSoftEditorEdges()->some View {
        self.scrollIndicators(.visible)
            .background(OCPScrollChromeProbe().allowsHitTesting(false))
            .clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
    }
}

enum BuildInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.94"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "local"
    static var labVersionLabel: String {
        let architecture = OCPUpdater.supportsARM64 ? "Apple Silicon" : "Intel"
        return "LAB · v\(version) · build \(build) · \(commit) · \(architecture)"
    }
    static let channel = Bundle.main.object(forInfoDictionaryKey: "OpenClipboardChannel") as? String ?? "lab"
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
final class ClipboardThumbnailCache {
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

// File previews are independent of clipboard payload type and are loaded only for visible rows.
private final class OCPFilePreviewCache {
    static let shared=OCPFilePreviewCache()
    private let cache=NSCache<NSString,NSImage>()
    private let queue=OperationQueue()
    private init(){cache.countLimit=256;cache.totalCostLimit=24*1024*1024;queue.maxConcurrentOperationCount=2;queue.qualityOfService = .utility}
    static func raster(_ url:URL)->NSImage? {
        guard let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:128,kCGImageSourceShouldCacheImmediately:true] as CFDictionary) else{return nil}
        return NSImage(cgImage:cg,size:NSSize(width:CGFloat(cg.width),height:CGFloat(cg.height)))
    }
    func load(_ url:URL,completion:@escaping (NSImage?)->Void){
        queue.addOperation { [self] in
            guard let attrs=try? FileManager.default.attributesOfItem(atPath:url.path),attrs[.type] as? FileAttributeType == .typeRegular else{DispatchQueue.main.async{completion(nil)};return}
            let key=(url.path+":"+String(describing:attrs[.modificationDate])+":"+String(describing:attrs[.size])) as NSString
            if let image=cache.object(forKey:key){DispatchQueue.main.async{completion(image)};return}
            if let image=Self.raster(url){cache.setObject(image,forKey:key,cost:128*128*4);DispatchQueue.main.async{completion(image)};return}
            let request=QLThumbnailGenerator.Request(fileAt:url,size:CGSize(width:128,height:128),scale:1,representationTypes:.thumbnail)
            let done=DispatchSemaphore(value:0)
            QLThumbnailGenerator.shared.generateBestRepresentation(for:request){ representation,_ in
                let image=representation?.nsImage
                if let image{self.cache.setObject(image,forKey:key,cost:128*128*4)}
                DispatchQueue.main.async{completion(image)}
                done.signal()
            }
            if done.wait(timeout:.now()+15) == .timedOut {QLThumbnailGenerator.shared.cancel(request)}
        }
    }
}
private struct OCPFilePreviewIcon:View {
    let url:URL
    @ClipboardViewState private var image:NSImage?=nil
    @ClipboardViewState private var generation=UUID()
    var body:some View {
        ZStack(alignment:.bottomTrailing){
            Image(nsImage:image ?? NSWorkspace.shared.icon(forFile:url.path)).resizable().aspectRatio(contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:5))
            if image != nil,let type=UTType(filenameExtension:url.pathExtension),type.conforms(to:.movie){Image(systemName:"play.circle.fill").font(.system(size:13)).foregroundStyle(.white).shadow(radius:2)}
        }.onAppear{let token=UUID();generation=token;image=nil;OCPFilePreviewCache.shared.load(url){result in if generation==token{image=result}}}.onDisappear{generation=UUID()}
    }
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
    var fingerprint: String {
        var hash = SHA256()
        for item in items {
            for key in item.formats.keys.sorted() {
                hash.update(data: Data(key.utf8)); hash.update(data: Data([0])); hash.update(data: item.formats[key] ?? Data())
            }
            hash.update(data: Data([255]))
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    func first(_ type: NSPasteboard.PasteboardType) -> Data? { items.lazy.compactMap { $0.formats[type.rawValue] }.first }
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
    var kind: String { if !files.isEmpty { return "Files" }; if first(.png) != nil || first(.tiff) != nil || first(NSPasteboard.PasteboardType("public.jpeg")) != nil { return "Image" }; if first(.rtf) != nil || first(.html) != nil { return "Rich text" }; if !text.isEmpty { return "Text" }; return "Other" }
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
        let hasImage=clips.contains { $0.files.isEmpty && $0.kind=="Image" }
        var html="<html><body>",texts:[String]=[],size=0
        var rtf=Data("{\\rtf1\\ansi\\ansicpg1252\\uc1\\deff0{\\fonttbl{\\f0 Helvetica;}}\\f0\\fs22\n".utf8)
        for (index,c) in clips.enumerated(){
            func tooLarge()->Payload? { fail("Vượt 1.024 MiB tại mục \(index+1). Hãy chia nhóm nhỏ hơn.","Batch exceeds 1,024 MiB at item \(index+1). Split the batch.") }
            if hasImage && index>0 {rich.append(NSAttributedString(string:"\n"));html+="<br>";rtf.append(contentsOf:"\\par\n".utf8)}
            if c.files.isEmpty && c.kind=="Image" {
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
                let value=c.files.isEmpty ? c.text : c.files.map(\.path).joined(separator:"\n")
                guard !value.isEmpty else{return fail("Mục \(index+1) không đọc được. Hãy bỏ chọn riêng mục đó.","Item \(index+1) is unreadable. Deselect it.")}
                guard value.utf8.count<=maxBytes-size else{return tooLarge()}
                size+=value.utf8.count;texts.append(value)
                if hasImage {
                    let encoded=rtfText(value)
                    guard encoded.count<=maxRichBytes-rtf.count-1 else{return tooLarge()}
                    rtf.append(encoded)
                    rich.append(NSAttributedString(string:value));html+="<div style=\"white-space:pre-wrap\">"+escapeHTML(value)+"</div>"
                }
            }
        }
        var formats:[String:Data]=[:]
        if !texts.isEmpty {formats[NSPasteboard.PasteboardType.string.rawValue]=Data(texts.joined(separator:"\n").utf8)}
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
        try handle.write(contentsOf: Data("{\"clips\":[".utf8))
        for (index, clip) in archive.clips.enumerated() {
            try autoreleasepool {
                if index > 0 { try handle.write(contentsOf: Data([44])) }
                try handle.write(contentsOf: encoder.encode(clip))
            }
        }
        try handle.write(contentsOf: Data("],\"deleted\":".utf8))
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
    static func customPalette(_ rgb:[Double])->OCPTheme {
        guard rgb.count==3,rgb.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else{return palette("Dark")}
        func mix(_ base:[Double],_ amount:Double)->Color {
            let c=(0..<3).map{base[$0]*(1-amount)+rgb[$0]*amount}
            return Color(red:c[0],green:c[1],blue:c[2])
        }
        let highlight=0.20+0.40*(1-(rgb.max() ?? 0))
        return OCPTheme(canvas:mix([0.045,0.048,0.058],0.22),
                        surface:mix([0.095,0.10,0.12],0.32),
                        accent:mix([1,1,1],1-highlight))
    }
    static func scheme(_ name: String) -> ColorScheme? {
        name == "System" ? nil : (lightNames.contains(name) ? .light : .dark)
    }
    static func systemIsLight() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua
    }
}
// All independent utility windows share the same palette and control tint.
private struct OCPThemedPanel<Content:View>:View {
    @ObservedObject var store:Store
    let content:Content
    @Environment(\.colorScheme) private var systemScheme
    var body:some View {
        content.frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(store.appearancePalette(light:systemScheme == .light).canvas)
            .tint(store.themeAccent)
            .ocpControls(store.themeAccent)
            .preferredColorScheme(OCPTheme.scheme(store.theme))
            .environment(\.locale,Locale(identifier:store.language))
    }
}
// Shared sidebar-inspired controls: no native bezel, gradient or outline.
struct OCPFlatButton: ButtonStyle {
    let accent:Color
    var primary=false
    var compact=false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        let tint = primary || configuration.role == .destructive ? (configuration.role == .destructive ? Color.red : accent) : Color.primary
        return configuration.label
            .font(.system(size:13,weight:primary ? .semibold : .medium))
            .padding(.horizontal,compact ? 7:11)
            .frame(minHeight:compact ? 26:30)
            .foregroundStyle(primary || configuration.role == .destructive ? tint : Color.primary)
            .background(tint.opacity(configuration.isPressed ? 0.23 : primary ? 0.19 : 0.065),in:RoundedRectangle(cornerRadius:8))
            .contentShape(RoundedRectangle(cornerRadius:8))
            .opacity(enabled ? 1:0.42)
    }
}
struct OCPFlatToggle: ToggleStyle {
    let accent:Color
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing:7) {
                RoundedRectangle(cornerRadius:5)
                    .fill(configuration.isOn ? accent.opacity(0.23):Color.primary.opacity(0.08))
                    .frame(width:18,height:18)
                    .overlay {
                        if configuration.isOn {
                            Image(systemName:"checkmark").font(.system(size:11,weight:.bold)).foregroundStyle(accent)
                        }
                    }
                configuration.label
            }.contentShape(Rectangle()).foregroundStyle(Color.primary)
        }.buttonStyle(.plain).opacity(enabled ? 1:0.42)
            .accessibilityRepresentation {
                Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
            }
    }
}
struct OCPFlatMenu<Value:Hashable>: View {
    let title:String
    @Binding var selection:Value
    let options:[(Value,String)]
    let accent:Color
    @Environment(\.isEnabled) private var enabled
    var body:some View {
        Menu {
            ForEach(options.indices,id:\.self) { index in
                Button { selection=options[index].0 } label: {
                    if selection==options[index].0 { Label(options[index].1,systemImage:"checkmark") }
                    else { Text(options[index].1) }
                }
            }
        } label: {
            HStack(spacing:8) {
                Text(options.first(where:{$0.0==selection})?.1 ?? title).lineLimit(1)
                Spacer(minLength:5)
                Image(systemName:"chevron.up.chevron.down").font(.system(size:10,weight:.semibold)).foregroundStyle(accent)
            }.padding(.horizontal,10).frame(minHeight:30)
                .background(Color.primary.opacity(0.065),in:RoundedRectangle(cornerRadius:8))
                .contentShape(RoundedRectangle(cornerRadius:8))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .opacity(enabled ? 1:0.42)
            .accessibilityLabel(title)
            .accessibilityValue(options.first(where:{$0.0==selection})?.1 ?? "")
    }
}
extension View {
    func ocpControls(_ accent:Color)->some View {
        self.buttonStyle(OCPFlatButton(accent:accent))
            .toggleStyle(OCPFlatToggle(accent:accent))
    }
    func ocpField()->some View {
        self.textFieldStyle(.plain)
            .padding(.horizontal,10).frame(minHeight:30)
            .background(Color.primary.opacity(0.065),in:RoundedRectangle(cornerRadius:8))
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
    var names:[String]=["Light","Dark","System","AMOLED"]
    private func preview(_ name:String)->some View {
        let light=name=="Light"
        let outer=OCPTheme.color(light || name=="System" ? 0xF0F0F2 : name=="AMOLED" ? 0x000000:0x191A1D)
        let sidebar=OCPTheme.color(light ? 0xE0E1E5:name=="AMOLED" ? 0x101010:0x292A2E)
        let body=OCPTheme.color(light ? 0xFFFFFF:name=="AMOLED" ? 0x080808:0x222327)
        let ink=OCPTheme.color(light ? 0xBFC0C4:0x626369)
        let accent=store.themeAccent
        return VStack(alignment:.leading,spacing:7){
            HStack(spacing:3){
                ForEach([UInt32(0xD47C7E),0xD9B66F,0x83AE86],id:\.self){hex in
                    Circle().fill(OCPTheme.color(hex)).frame(width:5,height:5)
                }
                Spacer(minLength:0)
            }
            HStack(spacing:5){
                VStack(alignment:.leading,spacing:7){
                    RoundedRectangle(cornerRadius:3).fill(accent.opacity(0.8)).frame(height:9)
                    ForEach(0..<3){_ in Capsule().fill(ink.opacity(0.75)).frame(width:19,height:3)}
                    Spacer(minLength:0)
                }.padding(6).frame(width:34).frame(maxHeight:.infinity)
                    .background(sidebar,in:RoundedRectangle(cornerRadius:5))
                VStack(alignment:.leading,spacing:9){
                    Capsule().fill(ink).frame(width:40,height:5)
                    RoundedRectangle(cornerRadius:4).fill(accent.opacity(0.20)).frame(height:17)
                        .overlay(Capsule().fill(accent).frame(width:38,height:3))
                    RoundedRectangle(cornerRadius:4).fill(accent).frame(width:34,height:13)
                    Spacer(minLength:0)
                }.padding(8).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                    .background(body,in:RoundedRectangle(cornerRadius:5))
            }
        }.padding(7).frame(height:96)
            .background(outer,in:RoundedRectangle(cornerRadius:9))
    }
    private func symbol(_ name:String)->String{
        switch name {case "Light":return "sun.max";case "Dark":return "moon";case "System":return "display";default:return "moon.stars"}
    }
    var body: some View {
        HStack(spacing:8){
            ForEach(names,id:\.self){name in
                let active=store.theme==name
                Button {store.theme=name} label:{
                    VStack(spacing:10){
                        preview(name)
                        HStack(spacing:4){
                            Image(systemName:symbol(name))
                            Text(store.tr(name)).lineLimit(1).minimumScaleFactor(0.65)
                            if active {Image(systemName:"checkmark.circle.fill").foregroundStyle(.green).font(.system(size:10))}
                        }.font(.system(size:12))
                    }.padding(7).padding(.bottom,3).frame(maxWidth:.infinity)
                    .background(active ? store.themeAccent.opacity(0.19):Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:12))
                    .contentShape(RoundedRectangle(cornerRadius:12))
                }.buttonStyle(.plain).accessibilityLabel(store.tr(name))
                    .accessibilityAddTraits(active ? .isSelected:[])
            }
        }
    }
}
final class Store: ObservableObject {
    @Published var automaticUpdates = UserDefaults.standard.object(forKey:"automaticUpdates") as? Bool ?? true { didSet { defaults.set(automaticUpdates,forKey:"automaticUpdates") } }
    @Published var updateInProgress = false
    @Published var autoUpdateStatus = ""
    @Published var soundEnabled = UserDefaults.standard.object(forKey:"soundEnabled") as? Bool ?? true { didSet { defaults.set(soundEnabled,forKey:"soundEnabled"); if !soundEnabled { activeSounds.values.forEach { $0.stop() }; activeSounds.removeAll() }; controller?.configurePasteMonitor() } }
    @Published var soundTheme = UserDefaults.standard.string(forKey:"soundTheme") ?? "Minimal" { didSet { defaults.set(soundTheme,forKey:"soundTheme") } }
    @Published var soundVolume = UserDefaults.standard.object(forKey:"soundVolume") as? Double ?? 0.35 { didSet { defaults.set(soundVolume,forKey:"soundVolume") } }
    @Published var soundCopy = UserDefaults.standard.object(forKey:"soundCopy") as? Bool ?? true { didSet { defaults.set(soundCopy,forKey:"soundCopy") } }
    @Published var soundPaste = UserDefaults.standard.object(forKey:"soundPaste") as? Bool ?? true { didSet { defaults.set(soundPaste,forKey:"soundPaste"); controller?.configurePasteMonitor() } }
    @Published var soundDirect = UserDefaults.standard.object(forKey:"soundDirect") as? Bool ?? true { didSet { defaults.set(soundDirect,forKey:"soundDirect") } }
    @Published var soundSelectAll = UserDefaults.standard.object(forKey:"soundSelectAll") as? Bool ?? true { didSet { defaults.set(soundSelectAll,forKey:"soundSelectAll"); controller?.configurePasteMonitor() } }
    @Published var soundCut = UserDefaults.standard.object(forKey:"soundCut") as? Bool ?? true { didSet { defaults.set(soundCut,forKey:"soundCut"); controller?.configurePasteMonitor() } }
    @Published var pasteMonitorNotice = ""
    @Published var pasteAccessMissing = false
    @Published var queueAccessMissing = false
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
    @Published var customThemeRGB = UserDefaults.standard.array(forKey:"customThemeRGB") as? [Double] ?? [0.737,0.486,1] {
        didSet {
            defaults.set(customThemeRGB,forKey:"customThemeRGB")
            if theme=="Custom" {controller?.applyWindowTheme()}
        }
    }
    func appearancePalette(light:Bool=false)->OCPTheme {
        theme=="Custom" ? OCPTheme.customPalette(customThemeRGB):OCPTheme.palette(theme,light:light)
    }
    func applyCustomTheme(_ rgb:[Double]) {
        guard rgb.count==3,rgb.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else{return}
        customThemeRGB=rgb
        theme="Custom"
    }
    func applyCustomAccent(_ rgb:[Double]) {
        guard rgb.count==3, rgb.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else{return}
        if customRGB != rgb {customRGB=rgb}
        if accentName != "Custom" {accentName="Custom"}
    }
    var themeAccent: Color {
        if accentName=="Custom", customRGB.count==3 {return Color(red:customRGB[0],green:customRGB[1],blue:customRGB[2])}
        switch accentName {
        case "Purple": return Color(red: 0.737, green: 0.486, blue: 1)
        case "Blue": return OCPTheme.color(0x6599E5)
        case "Green": return OCPTheme.color(0x7EB981)
        case "Teal": return OCPTheme.color(0x60B4AE)
        case "Gray": return OCPTheme.color(0x969BA5)
        case "Pink": return OCPTheme.color(0xD187AB)
        case "Orange": return OCPTheme.color(0xDEA367)
        default: break
        }
        return appearancePalette(light: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua).accent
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
    @Published var skipCreativeApps = UserDefaults.standard.object(forKey: "skipCreativeApps") as? Bool ?? true { didSet { defaults.set(skipCreativeApps, forKey: "skipCreativeApps") } }
    @Published var deferCreativeCapture = UserDefaults.standard.object(forKey: "deferCreativeCapture") as? Bool ?? true { didSet { defaults.set(deferCreativeCapture, forKey: "deferCreativeCapture") } }
    @Published var preserveCreativeVectors = UserDefaults.standard.object(forKey: "preserveCreativeVectors") as? Bool ?? false { didSet { defaults.set(preserveCreativeVectors, forKey: "preserveCreativeVectors") } }
    private var creativeDeferWork: DispatchWorkItem?
    private var creativeDeferChange: Int = -1
    @Published var ignored = UserDefaults.standard.string(forKey: "ignored") ?? "com.agilebits.onepassword7,com.1password.1password,com.bitwarden.desktop,com.apple.keychainaccess,com.apple.Passwords" { didSet { defaults.set(ignored, forKey: "ignored") } }
    @Published var theme = UserDefaults.standard.string(forKey: "theme") ?? "Dark" { didSet { defaults.set(theme, forKey: "theme"); controller?.applyWindowTheme() } }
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
    private var liveOutbox:[Data] = []
    private var liveOutboxURL: URL { dir.appendingPathComponent("lan-outbox.json") }
    private var saveGeneration: UInt64 = 0
    // Accessed exclusively on the serial disk queue.
    private var persistedGeneration: UInt64?
    let disk = DispatchQueue(label: "openclipboard.disk")
    weak var controller: Controller?
    init(directory: URL? = nil) {
        dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Open Clipboard Pro", isDirectory: true)
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); if FileManager.default.fileExists(atPath: archiveURL.path) { let a = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: archiveURL)); clips = a.clips; tombstones = a.deleted }; if let d=try? Data(contentsOf: liveOutboxURL),let q=try? JSONDecoder().decode([Data].self,from:d) { liveOutbox=Array(q.suffix(32)) } } catch { historyReadable = false; self.error = "Original history retained; could not read local history: \(error.localizedDescription)" }
        loadNotes(); rebuildIndex(); loadQueues(); prune(); cleanupManagedImportFiles(removeStaleTemp: true)
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in self?.poll() }
        timer?.tolerance = 0.08
        syncTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.sync() }
        syncTimer?.tolerance = 5
    }
    func cleanupManagedImportFiles(removeStaleTemp: Bool = false) {
        guard historyReadable else { return }
        let root = dir
        let referenced = Set(clips.flatMap(\.files).map { $0.standardizedFileURL.path })
        disk.async { [weak self] in
            let fm = FileManager.default
            var removedAny = false
            for folderName in ["Phone Imports", "LAN Received"] {
                let base = root.appendingPathComponent(folderName, isDirectory: true)
                guard let entries = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
                for entry in entries {
                    let prefix = entry.standardizedFileURL.path
                    let inUse = referenced.contains { $0 == prefix || $0.hasPrefix(prefix + "/") }
                    if !inUse {
                        if (try? fm.removeItem(at: entry)) != nil { removedAny = true }
                    }
                }
            }
            if removeStaleTemp, let rootEntries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: []) {
                let cutoff = Date().addingTimeInterval(-3600)
                for entry in rootEntries where entry.lastPathComponent.hasPrefix(".ocp-phone-upload-") {
                    let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    if modified < cutoff, (try? fm.removeItem(at: entry)) != nil { removedAny = true }
                }
            }
            if removedAny {
                DispatchQueue.main.async { [weak self] in self?.refreshStorageUsage() }
            }
        }
    }
    func rebuildIndex() { fingerprints = [:]; for c in clips { fingerprints[c.fingerprint] = c.id } }
    private func isCreativeApp(bundle: String, name: String) -> Bool {
        let b = bundle.lowercased(), n = name.lowercased()
        let ids = ["com.adobe.illustrator", "com.adobe.photoshop", "com.adobe.indesign", "com.adobe.aftereffects", "com.corel.coreldraw", "org.blenderfoundation.blender", "org.inkscape.inkscape"]
        if ids.contains(where: { b.hasPrefix($0) }) { return true }
        return n.contains("illustrator") || n.contains("photoshop") || n.contains("indesign") || n.contains("after effects") || n.contains("coreldraw") || n.contains("blender") || n.contains("inkscape")
    }
    private func isCreativeVectorType(_ raw: String) -> Bool {
        let s = raw.lowercased()
        return s == "com.adobe.pdf" || s.contains("com.adobe.illustrator") || s.contains("com.adobe.photoshop") || s.contains("encapsulated-postscript") || s == "public.svg-image"
    }
    private func hasCreativeClipboardType(_ pb: NSPasteboard) -> Bool {
        (pb.types ?? []).contains { t in
            let s = t.rawValue.lowercased()
            return s.contains("com.adobe.illustrator") || s.contains("com.adobe.photoshop") || s.contains("coreldraw") || s.contains("aicb")
        }
    }
    private func isLightweightType(_ raw: String) -> Bool {
        let s = raw.lowercased()
        return s == NSPasteboard.PasteboardType.string.rawValue.lowercased() || s == NSPasteboard.PasteboardType.fileURL.rawValue.lowercased() || s == "public.utf8-plain-text" || s == "public.utf16-external-plain-text"
    }
    private func capturePasteboard(expectedChange: Int, bundle: String, appName: String, allowDeferredHeavy: Bool) {
        let pb = NSPasteboard.general
        guard pb.changeCount == expectedChange, !paused, historyReadable else { return }
        if skipPrivate && (pb.types ?? []).contains(where: { t in let s = t.rawValue.lowercased(); return s.contains("concealed") || s.contains("transient") || s.contains("autogenerated") || s.contains("password") || s.contains("handoff") || s.contains("remoteclipboard") }) { return }
        let creative = isCreativeApp(bundle: bundle, name: appName) || hasCreativeClipboardType(pb)
        if creative && skipCreativeApps { return }
        let deferHeavy = creative && deferCreativeCapture && !allowDeferredHeavy
        if deferHeavy {
            creativeDeferWork?.cancel()
            creativeDeferChange = expectedChange
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.creativeDeferChange == expectedChange else { return }
                self.creativeDeferWork = nil
                self.capturePasteboard(expectedChange: expectedChange, bundle: bundle, appName: appName, allowDeferredHeavy: true)
            }
            creativeDeferWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
        } else if allowDeferredHeavy {
            creativeDeferWork = nil
        }
        let source = pb.pasteboardItems ?? []
        var result: [Payload] = []; var bytes = 0
        for item in source {
            var formats: [String: Data] = [:]
            for t in item.types {
                if t.rawValue.lowercased().contains("promise") { continue }
                if isCreativeVectorType(t.rawValue) && !preserveCreativeVectors { continue }
                if deferHeavy && !isLightweightType(t.rawValue) { continue }
                if let d = item.data(forType: t), !d.isEmpty {
                    bytes += d.count; if bytes > 50 * 1024 * 1024 { status = "Skipped clipboard larger than 50 MB"; return }; formats[t.rawValue] = d
                }
            }
            if !formats.isEmpty { result.append(Payload(formats: formats)) }
        }
        guard !result.isEmpty else { return }
        var c = Clip(items: result, app: appName, bundle: bundle)
        let fp = c.fingerprint
        if let id = fingerprints[fp], let i = clips.firstIndex(where: { $0.id == id }) { c = clips.remove(at: i); c.date = Date(); c.updated = Date(); c.app = appName; c.bundle = bundle }
        clips.insert(c, at: 0); fingerprints[fp] = c.id; prune(); status = "Captured \(c.kind)"; save(); if !allowDeferredHeavy { playCue(.copy) }; offerLive(c)
    }
    func poll() {
        let pb = NSPasteboard.general; let count = pb.changeCount
        guard count != lastChange else { return }; lastChange = count
        creativeDeferWork?.cancel(); creativeDeferWork = nil; creativeDeferChange = -1
        guard !paused, historyReadable else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let bundle = front?.bundleIdentifier ?? ""
        let appName = front?.localizedName ?? "Unknown"
        let blocked = ignored.split(whereSeparator: { $0 == "," || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if blocked.contains(where: { !$0.isEmpty && bundle.lowercased().hasPrefix($0) }) { return }
        capturePasteboard(expectedChange: count, bundle: bundle, appName: appName, allowDeferredHeavy: false)
    }
    func prune() {
        if limit > 0 {
            let before = clips.count
            let queued = protectedQueueIDs.union(phoneSharedIDs); var n = 0
            clips = clips.filter { c in
                if c.favorite || c.isPinned || queued.contains(c.id) { return true }
                n += 1
                if n > limit { fingerprints.removeValue(forKey: c.fingerprint); return false }
                return true
            }
            if clips.count < before { cleanupManagedImportFiles() }
        }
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
            let archive = Archive(clips: self.clips, deleted: self.tombstones)
            self.disk.async { [weak self] in
                guard let self else { return }
                do {
                    try HistoryArchiveWriter.write(archive, to: self.archiveURL)
                    self.persistedGeneration = generation
                } catch {
                    DispatchQueue.main.async { [weak self] in self?.error = "Save failed: \(error.localizedDescription)" }
                }
            }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }
    func flush() {
        guard historyReadable else { return }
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
    // QR management is scoped to explicitly shared clipboard items.
    var phoneSharedIDs=Set<UUID>()
    var phoneSharingActive=false
    var phoneWriteIssue:String? {
        if !historyReadable{return "history_unavailable"}
        if updateInProgress{return "updating"}
        if queuePastePending{return "paste_busy"}
        return nil
    }
    var canManagePhoneClips: Bool {phoneWriteIssue==nil}
    func addPhoneText(_ text: String) -> UUID? {
        guard canManagePhoneClips, !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 65536 else { return nil }
        let clip = Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.string.rawValue:Data(text.utf8)])],app:"Open Clipboard Phone",bundle:"")
        // Resubmitting the exact plain text is a successful import, not a conflict.
        if let existing=clips.first(where:{$0.items.count==1 && $0.items[0].formats==clip.items[0].formats}){
            if phoneSharingActive{phoneSharedIDs.insert(existing.id)}
            return existing.id
        }
        if phoneSharingActive{phoneSharedIDs.insert(clip.id)}
        clips.insert(clip,at:0); rebuildIndex(); prune(); save(); flush()
        return clip.id
    }
    // Imports are inert local files. Never execute, expand archives or overwrite existing files.
    func addPhoneFile(_ name:String,staged:URL)->UUID? {
        guard canManagePhoneClips,staged.isFileURL else{return nil}
        let fm=FileManager.default
        let folder=dir.appendingPathComponent("Phone Imports",isDirectory:true).appendingPathComponent(UUID().uuidString,isDirectory:true)
        let url=folder.appendingPathComponent(OCPPhoneTransfer.safeName(name),isDirectory:false)
        do{
            try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try fm.moveItem(at:staged,to:url)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
            let clip=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.fileURL.rawValue:Data(url.absoluteString.utf8)])],app:"Open Clipboard Phone",bundle:"")
            if phoneSharingActive{phoneSharedIDs.insert(clip.id)}
            clips.insert(clip,at:0);rebuildIndex();prune();save();flush()
            return clip.id
        }catch{try? fm.removeItem(at:folder);self.error=error.localizedDescription;return nil}
    }
    func editText(_ id: UUID, _ value: String) -> Bool {
        guard let i = clips.firstIndex(where: { $0.id == id }), clips[i].canEditText, !value.isEmpty else { return false }
        if clips[i].text == value { return true }
        var replacement = clips[i]
        replacement.items = [Payload(formats: [NSPasteboard.PasteboardType.string.rawValue: Data(value.utf8)])]
        if clips.contains(where: { $0.id != id && $0.fingerprint == replacement.fingerprint }) { return false }
        replacement.updated = Date()
        clips[i] = replacement
        rebuildIndex(); save(); status = "Content saved"; return true
    }
    func rename(_ id: UUID, _ title: String) { if let i = clips.firstIndex(where: { $0.id == id }) { clips[i].title = title; clips[i].updated = Date(); save() } }
    func delete(_ ids: Set<UUID>) { for c in clips where ids.contains(c.id) { tombstones[c.id] = Date(); fingerprints.removeValue(forKey: c.fingerprint) }; clips.removeAll { ids.contains($0.id) }; reconcileQueues(); save(); cleanupManagedImportFiles() }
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
        if items.count==1 {if direct{paste(items[0]);return true};return copy(items[0])}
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
        var seen = Set<String>(); clips = valid.filter { seen.insert($0.fingerprint).inserted }.sorted { $0.date > $1.date }; rebuildIndex(); reconcileQueues(); prune(); save(); cleanupManagedImportFiles()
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
    private func persistLiveOutbox(){
        let snapshot=liveOutbox,url=liveOutboxURL
        disk.async {
            // This is potentially large; do not serialize or write it on the UI/network run loop.
            if snapshot.isEmpty{try? FileManager.default.removeItem(at:url);return}
            if let d=try? JSONEncoder().encode(snapshot){try? d.write(to:url,options:.atomic);try? FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)}
        }
    }
    private func queueLivePacket(_ data:Data){
        // Do not discard previously queued data or allow the retry queue to grow without bound.
        let budget=128*1024*1024
        guard !data.isEmpty,data.count<=liveWireLimit,liveOutbox.count<32,
              data.count<=budget,liveOutbox.reduce(0,{$0+$1.count})<=budget-data.count else{
            liveNotice=language=="vi" ? "Hàng đợi LAN đã đầy; mục này chưa được gửi. Thử lại khi kết nối.":"LAN retry queue is full; item not sent. Retry when connected.";return
        }
        liveOutbox.append(data);persistLiveOutbox()
        liveNotice=language=="vi" ? "Đã xếp hàng; sẽ tự đồng bộ khi máy kia kết nối lại.":"Queued for automatic sync when the other machine reconnects."
    }
    private func flushLiveOutbox(){
        guard livePaired,!paused,!liveOutbox.isEmpty,ocp_live_status()==2 else{return}
        let before=liveOutbox.count
        while let data=liveOutbox.first {
            let ok=data.withUnsafeBytes{ocp_live_offer($0.bindMemory(to:UInt8.self).baseAddress,Int32(data.count))}
            guard ok != 0 else{break}
            liveOutbox.removeFirst()
        }
        // The 200 ms timer must never rewrite an unchanged outbox.
        if liveOutbox.count != before {persistLiveOutbox()}
    }
    private func sendLivePacket(_ data:Data){
        guard livePaired,!paused,data.count<=liveWireLimit else{return}
        if !liveOutbox.isEmpty {queueLivePacket(data);return}
        let ok=data.withUnsafeBytes{ocp_live_offer($0.bindMemory(to:UInt8.self).baseAddress,Int32(data.count))}
        if ok==0 {queueLivePacket(data)}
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
        // An explicit new pairing must not inherit pending data from a different peer.
        liveOutbox.removeAll();persistLiveOutbox()
        startLive()
    }
    func forgetPairing(){
        do{if FileManager.default.fileExists(atPath:trustURL.path){try FileManager.default.removeItem(at:trustURL)};ocp_live_stop();livePaired=false;liveStatus=0;liveTimer?.invalidate();liveTimer=nil;liveOutbox.removeAll();persistLiveOutbox();liveNotice=""}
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
        flushLiveOutbox()
        poll()
        let n=ocp_live_take(nil,0);guard n>0,n<=liveWireLimit else{return}
        var data=[UInt8](repeating:0,count:Int(n))
        guard data.withUnsafeMutableBufferPointer({ocp_live_take($0.baseAddress,Int32($0.count))})==n else{return}
        let pb=NSPasteboard.general,canReplace=pb.changeCount==lastChange
        var c:Clip
        if let media=receiveLiveMedia(Data(data)){c=media}
        else if let texts=try? PortableSync.decode(Data(data)),texts.count==1,let t=texts.first {c=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.string.rawValue:Data(t.utf8)])],app:"Open Clipboard LAN",bundle:"")}
        else{return}
        if let i=clips.firstIndex(where:{$0.fingerprint==c.fingerprint}){c=clips.remove(at:i);c.date=Date();c.updated=Date()}
        clips.insert(c,at:0);fingerprints[c.fingerprint]=c.id;prune();save()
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
// A utility panel can appear alongside another application's full-screen window.
private final class OCPHistoryPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {true}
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
    private var auxiliaryWindows: [String:NSWindow] = [:]
    private var rowMenuTracking=false
    private var outsideClickMonitor:Any?
    private var localOutsideClickMonitor:Any?
    private var outsideClickFallback:Timer?
    private var lastMouseButtons=0
    private var presentationGeneration:UInt64=0
    private var updateTimer: Timer?
    private var lastAutomaticCheck = Date.distantPast
    private var canAutoUpdate: Bool {
        store.automaticUpdates && !store.phoneSharingActive && !window.isVisible && !auxiliaryWindows.values.contains(where:{$0.isVisible}) && !noteWindows.values.contains(where: { $0.isVisible }) && !store.queuePasteMode && !store.queuePastePending && !NSApp.isActive
    }
    private func checkAutomaticUpdate() {
        guard canAutoUpdate, !store.updateInProgress, Date().timeIntervalSince(lastAutomaticCheck) >= 60 else { return }
        lastAutomaticCheck = Date(); store.updateInProgress = true
        Task { @MainActor in
            defer { self.store.updateInProgress = false }
            do {
                guard let choice = try await OCPUpdater.latestCI() else { return }
                guard let destination = OCPUpdater.installDestination() else { throw OCPUpdater.fail("Update requires a single writable Applications installation") }
                guard self.canAutoUpdate else { self.lastAutomaticCheck = .distantPast; return }
                self.store.autoUpdateStatus = self.store.local("Đang chuẩn bị bản cập nhật…","Preparing update…")
                let stage = try await Task.detached(priority: .utility) { try await OCPUpdater.prepare(choice, local: nil, destination: destination, requirePersistentIdentity: true) }.value
                guard self.canAutoUpdate else { try? FileManager.default.removeItem(at: stage); self.lastAutomaticCheck = .distantPast; return }
                self.store.flush(); self.store.flushNotes(); self.store.saveQueues()
                try OCPUpdater.handoff(stage, destination: destination)
                NSApp.terminate(nil)
            } catch { self.store.autoUpdateStatus = error.localizedDescription }
        }
    }
    // The native titlebar must share the same canvas as the SwiftUI view,
    // including when the history view is temporarily released while hidden.
    func applyWindowTheme() {
        guard let window = window else { return }
        let systemLight = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        let palette = store.appearancePalette(light: systemLight)
        for panel in [window]+Array(auxiliaryWindows.values)+noteWindows.values.map({$0 as NSWindow}) {
            panel.backgroundColor = NSColor(palette.canvas)
            panel.titlebarAppearsTransparent = true
            panel.titleVisibility = .hidden
            panel.titlebarSeparatorStyle = .none
            panel.appearance = store.theme == "System" ? nil : NSAppearance(named: OCPTheme.lightNames.contains(store.theme) ? .aqua : .darkAqua)
        }
    }
    private var releaseHistoryView: DispatchWorkItem?
    private func ensureHistoryView() {
        releaseHistoryView?.cancel(); releaseHistoryView = nil
        if !(window.contentView is NSHostingView<MainView>) {
            window.contentView = OCPWindowHostingView(rootView: MainView(store: store))
        }
        applyWindowTheme()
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
        presentationGeneration &+= 1
        window.orderOut(nil)
        updateFloatingLevel()
        scheduleHistoryViewRelease()
    }
    func windowDidMiniaturize(_ notification: Notification) {
        if (notification.object as? NSWindow) === window { scheduleHistoryViewRelease() }
    }
    func windowDidDeminiaturize(_ notification: Notification) {
        if (notification.object as? NSWindow) === window { ensureHistoryView() }
    }
    // Nonactivating panels may retain their level even when the underlying
    // fullscreen app receives a click. Do not rely on app deactivation alone.
    static func shouldDismissHistoryOnOutsideClick(visible:Bool,blocked:Bool,point:NSPoint,protectedFrames:[NSRect])->Bool {
        visible && !blocked && !protectedFrames.contains(where:{$0.contains(point)})
    }
    private var historyDismissalBlocked:Bool {
        rowMenuTracking || statusItem?.menu != nil || NSApp.modalWindow != nil || window?.attachedSheet != nil ||
        auxiliaryWindows.values.contains(where:{$0.attachedSheet != nil}) ||
        noteWindows.values.contains(where:{$0.attachedSheet != nil})
    }
    private var managedClipboardWindows:[NSWindow] {
        guard let window else{return []}
        return [window]+Array(auxiliaryWindows.values)+noteWindows.values.map{$0 as NSWindow}
    }
    private func dismissOutsideWindows(at point:NSPoint){
        // AppKit's active-Space flag can be false for a visible nonactivating
        // panel above a fullscreen app. Use actual visibility, not that flag.
        let visible=managedClipboardWindows.filter{$0.isVisible && !$0.isMiniaturized}
        var protectedFrames=visible.map(\.frame)
        // Do not include all NSApp.windows: hidden/transparent helper windows
        // may cover the entire display and swallow every outside click.
        protectedFrames += NSApp.windows.filter{$0 is NSColorPanel && $0.isVisible}.map(\.frame)
        if let button=statusItem?.button,let host=button.window,host.isVisible {
            protectedFrames.append(host.convertToScreen(button.convert(button.bounds,to:nil)))
        }
        if Self.shouldDismissHistoryOnOutsideClick(visible:!visible.isEmpty,
            blocked:historyDismissalBlocked,point:point,protectedFrames:protectedFrames){
            self.hideAllClipboardWindows()
        }
    }
    private func configureOutsideClickMonitor() {
        guard outsideClickMonitor == nil,localOutsideClickMonitor == nil else{return}
        let mask:NSEvent.EventTypeMask=[.leftMouseDown,.rightMouseDown,.otherMouseDown]
        outsideClickMonitor=NSEvent.addGlobalMonitorForEvents(matching:mask){[weak self] _ in
            guard let self else{return}
            self.lastMouseButtons=NSEvent.pressedMouseButtons
            self.dismissOutsideWindows(at:NSEvent.mouseLocation)
        }
        localOutsideClickMonitor=NSEvent.addLocalMonitorForEvents(matching:mask){[weak self] event in
            guard let self else{return event}
            self.lastMouseButtons=NSEvent.pressedMouseButtons
            if event.window == nil {self.dismissOutsideWindows(at:NSEvent.mouseLocation)}
            return event
        }
        // Backup for fullscreen/Space transitions that miss the global event.
        // Inspect only mouse button state; never intercept or swallow clicks.
        lastMouseButtons=NSEvent.pressedMouseButtons
        let timer=Timer(timeInterval:0.05,repeats:true){[weak self] _ in
            guard let self else{return}
            let buttons=NSEvent.pressedMouseButtons
            let newlyPressed=buttons & ~self.lastMouseButtons
            self.lastMouseButtons=buttons
            if newlyPressed != 0 {self.dismissOutsideWindows(at:NSEvent.mouseLocation)}
        }
        outsideClickFallback=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    private func hideAllClipboardWindows(){
        presentationGeneration &+= 1
        for panel in auxiliaryWindows.values where panel.isVisible {panel.orderOut(nil)}
        let visibleNotes=noteWindows.filter{$0.value.isVisible}.map(\.key)
        for id in visibleNotes {hideNote(id)}
        hideHistoryWindow()
    }
    // Join the current full-screen Space before activating OCP. Do not combine
    // canJoinAllSpaces and moveToActiveSpace; restore the normal policy on resign.
    static let clipboardSpaceBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    static func historyLevel(floating:Bool)->NSWindow.Level {floating ? .floating : .normal}
    static func historySpaceBehavior(floating:Bool)->NSWindow.CollectionBehavior {
        // Never rewrite a visible panel's Space membership when its level changes.
        clipboardSpaceBehavior
    }
    static var historyWindowStyle:NSWindow.StyleMask {
        [.titled,.closable,.resizable,.miniaturizable,.fullSizeContentView,.nonactivatingPanel]
    }
    static var noteWindowStyle:NSWindow.StyleMask {
        [.titled,.closable,.resizable,.utilityWindow,.nonactivatingPanel]
    }
    static func hasUsableScreenArea(_ frame: NSRect, screens: [NSRect]) -> Bool {
        screens.contains { screen in
            let overlap = frame.intersection(screen)
            return !overlap.isNull && overlap.width >= 100 && overlap.height >= 60
        }
    }
    private func revealOnActiveSpace(_ panel: NSWindow, moveToActiveSpace: Bool = true) {
        let history=panel === window
        if moveToActiveSpace && panel.isVisible && !panel.isOnActiveSpace { panel.orderOut(nil) }
        if moveToActiveSpace { panel.collectionBehavior=Self.clipboardSpaceBehavior }
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        if !history && moveToActiveSpace, let source=window, source.isVisible,
           source.isOnActiveSpace, let screen=source.screen,
           !Self.hasUsableScreenArea(panel.frame,screens:[screen.visibleFrame]) {
            let bounds=screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x:bounds.midX-panel.frame.width/2,y:bounds.midY-panel.frame.height/2))
        } else if !Self.hasUsableScreenArea(panel.frame, screens: NSScreen.screens.map(\.visibleFrame)) {
            panel.center()
        }
        panel.ignoresMouseEvents = false
        // Order utility panels in the current full-screen Space before app activation.
        // Restore the user's normal level on resign; this is not permanent Always on Top.
        if moveToActiveSpace || history {
            panel.level = .floating
            panel.attachedSheet?.level = .floating
        }
        // Nonactivating NSPanel obtains keyboard focus without activating the
        // accessory app (activation can switch away from another app's full-screen Space).
        panel.orderFrontRegardless()
        if !panel.styleMask.contains(.nonactivatingPanel), !NSApp.isActive {
            NSApp.activate(ignoringOtherApps:true)
        }
        panel.makeKeyAndOrderFront(nil)
        panel.attachedSheet?.makeKey()
        OCPNativeScrollChrome.refresh(in:panel)
        // AppKit can finish ordering only after the SwiftUI button/menu event returns.
        // Retry once, only if this remains the requested visible panel and no newer
        // presentation or explicit close has superseded it.
        presentationGeneration &+= 1
        let generation=presentationGeneration
        DispatchQueue.main.async { [weak self,weak panel] in
            guard let self,let panel,self.presentationGeneration==generation,panel.isVisible else{return}
            if !panel.isOnActiveSpace || !panel.isKeyWindow {
                panel.collectionBehavior=Self.clipboardSpaceBehavior
                panel.orderFrontRegardless()
                panel.makeKeyAndOrderFront(nil)
                panel.attachedSheet?.makeKey()
            }
            OCPNativeScrollChrome.refresh(in:panel)
        }
    }
    // Independent functional windows; no sheet or child-window relationship.
    static var auxiliaryWindowStyle:NSWindow.StyleMask { [.titled,.closable,.fullSizeContentView,.nonactivatingPanel] }
    func showAuxiliary<Content:View>(_ key:String,title:String,size:NSSize,frameName:String?=nil,
                                     @ViewBuilder content:(_ close:@escaping ()->Void)->Content) {
        if let existing=auxiliaryWindows[key] {
            existing.level = .floating
            revealOnActiveSpace(existing)
            return
        }
        let panel=OCPHistoryPanel(contentRect:NSRect(origin:.zero,size:size),styleMask:Self.auxiliaryWindowStyle,backing:.buffered,defer:false)
        panel.title=title;panel.isReleasedWhenClosed=false;panel.delegate=self;panel.hidesOnDeactivate=false
        panel.becomesKeyOnlyIfNeeded=false
        panel.titleVisibility = .hidden;panel.titlebarAppearsTransparent=true;panel.titlebarSeparatorStyle = .none
        panel.isMovableByWindowBackground=true;panel.isRestorable=false;panel.animationBehavior = .none
        panel.collectionBehavior=Self.clipboardSpaceBehavior
        panel.standardWindowButton(.closeButton)?.isHidden=true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden=true
        panel.standardWindowButton(.zoomButton)?.isHidden=true
        panel.contentView=OCPWindowHostingView(rootView:OCPThemedPanel(store:store,content:content({[weak self] in self?.closeAuxiliary(key)})))
        panel.setContentSize(size)
        let savedName=frameName ?? "OpenClipboardIndependent-"+key
        panel.setFrameAutosaveName(savedName)
        if !panel.setFrameUsingName(savedName) {panel.center()}
        resizeAuxiliary(panel,to:size)
        auxiliaryWindows[key]=panel
        applyWindowTheme()
        panel.level = .floating
        revealOnActiveSpace(panel)
    }
    private func resizeAuxiliary(_ panel:NSWindow,to size:NSSize) {
        guard size.width.isFinite,size.height.isFinite,size.width>0,size.height>0 else{return}
        let old=panel.frame
        let wanted=panel.frameRect(forContentRect:NSRect(origin:.zero,size:size)).size
        guard abs(old.width-wanted.width)>1 || abs(old.height-wanted.height)>1 else{return}
        var frame=NSRect(x:old.minX,y:old.maxY-wanted.height,width:wanted.width,height:wanted.height)
        if let screen=panel.screen?.visibleFrame {
            if frame.width<=screen.width {frame.origin.x=min(max(frame.minX,screen.minX),screen.maxX-frame.width)}
            if frame.height<=screen.height {frame.origin.y=min(max(frame.minY,screen.minY),screen.maxY-frame.height)}
        }
        panel.setFrame(frame,display:true,animate:false)
    }
    private func closeAuxiliary(_ key:String) {
        guard let panel=auxiliaryWindows.removeValue(forKey:key) else{return}
        presentationGeneration &+= 1
        let restoreHistory=panel.isKeyWindow && window.isVisible && window.isOnActiveSpace
        panel.orderOut(nil);panel.delegate=nil;panel.contentView=nil;panel.close()
        if restoreHistory {revealOnActiveSpace(window)}
        if key=="settings" {registerKeys()}
    }
    @objc func showSettings() {
        showAuxiliary("settings",title:store.tr("Settings"),size:NSSize(width:760,height:500)){close in
            SettingsView(store:self.store,onClose:close)
        }
    }
    func showPhoneManager() {
        showAuxiliary("phone",title:store.local("Quản lý trên điện thoại","Manage on phone"),size:NSSize(width:560,height:620)){close in
            OCPPhoneManagerView(store:self.store,onClose:close,onSizeChange:{[weak self] size in
                DispatchQueue.main.async {
                    guard let self,let panel=self.auxiliaryWindows["phone"] else{return}
                    self.resizeAuxiliary(panel,to:size)
                }
            })
        }
    }
    func showPreview(_ clip:Clip) {
        showAuxiliary("preview-"+clip.id.uuidString,title:store.tr("Preview"),size:NSSize(width:560,height:420)){close in
            PreviewView(clip:clip,store:self.store,onClose:close)
        }
    }
    func showClipEditor(_ clip:Clip) {
        showAuxiliary("edit-"+clip.id.uuidString,title:store.tr("Edit clipping"),size:NSSize(width:500,height:380)){close in
            ClipEditView(clip:clip,store:self.store,onClose:close)
        }
    }
    func showNotes() {
        showAuxiliary("notes",title:store.tr("Notes"),size:NSSize(width:470,height:360)){close in
            NoteListView(store:self.store,onClose:close)
        }
    }
    func showBulkDelete(_ items:[Clip],initial:Set<UUID>) {
        showAuxiliary("bulk-delete",title:store.local("Chọn nhiều mục để xóa","Select multiple to delete"),size:NSSize(width:480,height:460)){close in
            BulkDeleteView(store:self.store,items:items,initial:initial,onClose:close)
        }
    }
    func showRename(_ clip:Clip) {
        showNameEditor(key:"rename-"+clip.id.uuidString,title:store.tr("Rename clipping"),value:clip.title,allowEmpty:true){[weak self] value in
            self?.store.rename(clip.id,value.trimmingCharacters(in:.whitespacesAndNewlines))
        }
    }
    func showNameEditor(key:String,title:String,value:String,allowEmpty:Bool,onSave:@escaping(String)->Void) {
        showAuxiliary(key,title:title,size:NSSize(width:340,height:160)){close in
            OCPNameEditor(store:self.store,title:title,value:value,allowEmpty:allowEmpty,onSave:onSave,onClose:close)
        }
    }
    func trackRowMenu(_ action:()->Void) {
        rowMenuTracking=true
        defer {
            rowMenuTracking=false
            if !NSApp.isActive {updateFloatingLevel()}
        }
        action()
    }
    func updateFloatingLevel(preserveActiveAuxiliary:Bool=true) {
        guard let window else{return}
        let level=Self.historyLevel(floating:store.floating)
        window.level=(preserveActiveAuxiliary && window.isKeyWindow) ? .floating : level
        window.collectionBehavior=Self.historySpaceBehavior(floating:store.floating)
        if let sheet=window.attachedSheet{sheet.level=level}
        for panel in auxiliaryWindows.values {
            if preserveActiveAuxiliary && panel.isVisible && (NSApp.isActive || panel.isKeyWindow) {
                panel.level = .floating
                panel.collectionBehavior=Self.clipboardSpaceBehavior
            } else {
                panel.level=level
                panel.collectionBehavior=Self.historySpaceBehavior(floating:store.floating)
            }
        }
    }
    func applicationDidResignActive(_ notification:Notification){
        guard !store.floating,!rowMenuTracking else{return}
        updateFloatingLevel(preserveActiveAuxiliary:false)
        // Accessory apps can keep their normal windows above the newly active
        // application after a sheet was raised. Lower this window without
        // closing it or changing separately pinned notes.
        if let window,window.isVisible,!window.isMiniaturized,!window.isKeyWindow {window.order(.below,relativeTo:0)}
    }
    func windowDidResignKey(_ notification:Notification) {
        guard let panel=notification.object as? NSWindow else{return}
        DispatchQueue.main.async { [weak self,weak panel] in
            guard let self,let panel,!panel.isKeyWindow,!self.rowMenuTracking else{return}
            if panel === self.window || self.auxiliaryWindows.values.contains(where:{$0 === panel}) {
                panel.level=Self.historyLevel(floating:self.store.floating)
            } else if let id=self.noteWindows.first(where:{$0.value === panel})?.key,
                      let note=self.store.notes.first(where:{$0.id==id}) {
                panel.level=note.floating ? .floating : .normal
            }
        }
    }
    func windowDidBecomeKey(_ notification:Notification) {
        guard let panel=notification.object as? NSWindow else{return}
        OCPNativeScrollChrome.refresh(in:panel)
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
            panel = OCPHistoryPanel(contentRect: NSRect(x:0,y:0,width:320,height:270), styleMask:Self.noteWindowStyle, backing:.buffered, defer:false)
            panel.becomesKeyOnlyIfNeeded=false
            panel.title = store.tr("Notes"); panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false; panel.delegate = self
            panel.minSize = NSSize(width:240,height:190); panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            panel.setFrameAutosaveName("OpenClipboardNote-" + id.uuidString)
            if !panel.setFrameUsingName("OpenClipboardNote-" + id.uuidString) { panel.center(); panel.cascadeTopLeft(from: NSPoint(x: panel.frame.minX + CGFloat(noteWindows.count % 8)*22, y: panel.frame.maxY - CGFloat(noteWindows.count % 8)*22)) }
            panel.contentView = OCPWindowHostingView(rootView: OCPThemedPanel(store:store,content:PinnedNoteView(store:store,id:id)))
            noteWindows[id] = panel
        }
        panel.level = note.floating ? .floating : .normal
        applyWindowTheme()
        if !note.visible { store.editNote(id) { $0.visible = true } }
        if activate { revealOnActiveSpace(panel) } else { panel.orderFrontRegardless() }
    }
    func hideNote(_ id: UUID) { presentationGeneration &+= 1; noteWindows[id]?.orderOut(nil); store.editNote(id) { $0.visible = false } }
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
        let historyPanel=OCPHistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 710), styleMask:Self.historyWindowStyle, backing: .buffered, defer: false)
        historyPanel.hidesOnDeactivate=false
        historyPanel.becomesKeyOnlyIfNeeded=false
        window=historyPanel
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true; window.isMovableByWindowBackground = true
        window.title = "Open Clipboard Pro — " + BuildInfo.label; window.minSize = NSSize(width: 420, height: 460); window.isReleasedWhenClosed = false; window.delegate = self; window.level = store.floating ? .floating : .normal; window.alphaValue = store.opacity; window.setFrameAutosaveName("OpenClipboardCompactMain")
        updateFloatingLevel()
        applyWindowTheme()
        if !hidden { ensureHistoryView() }
        if !window.setFrameUsingName("OpenClipboardCompactMain") { window.center() }
        window.isRestorable = false
        if !hidden { window.makeKeyAndOrderFront(nil) }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button { button.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "Open Clipboard Pro"); button.image?.isTemplate = true; button.target = self; button.action = #selector(statusClick); button.sendAction(on: [.leftMouseUp, .rightMouseUp]); button.toolTip = "Open Clipboard Pro" }
        updateMenuBarVisibility()
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)); InstallEventHandler(GetApplicationEventTarget(), handler, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler); registerKeys(); configurePasteMonitor(); configureOutsideClickMonitor(); store.startLive(); store.startStorageUsage()
        if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true" && !ProcessInfo.processInfo.arguments.contains("--temporary") {
            updateTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.checkAutomaticUpdate() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.checkAutomaticUpdate() }
        }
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
        offerPasteAccessOnShow()
    }
    func toggle() {
        if window.isVisible && window.isOnActiveSpace && window.isKeyWindow { hideHistoryWindow() }
        else { show() }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { if let key=auxiliaryWindows.first(where:{$0.value === sender})?.key {closeAuxiliary(key);return false}; if let id = noteWindows.first(where: { $0.value === sender })?.key { hideNote(id); return false }; if ProcessInfo.processInfo.arguments.contains("--temporary") { NSApp.terminate(nil); return false }; hideHistoryWindow(); return false }
    private var queueTap: CFMachPort?
    private var queueTapSource: CFRunLoopSource?
    private var queuePasteKeyHeld = false
    static let syntheticPasteMarker: Int64 = 0x4F435051
    private var lastPermissionRequest = Date.distantPast
    private var offeredPermissionOnShow = false
    func refreshPasteAccess() {
        let missing = !AXIsProcessTrusted() || !CGPreflightPostEventAccess()
        if store.pasteAccessMissing != missing {store.pasteAccessMissing = missing}
        if !missing && store.queueAccessMissing && CGPreflightListenEventAccess() { store.queueAccessMissing = false }
    }
    func requestPasteAccess(includeInput: Bool = false, explicit: Bool = false) {
        refreshPasteAccess()
        let needsAX = !AXIsProcessTrusted()
        let needsPost = !CGPreflightPostEventAccess()
        let needsInput = includeInput && !CGPreflightListenEventAccess()
        if needsInput { store.queueAccessMissing = true }
        guard needsAX || needsPost || needsInput else { configurePasteMonitor(); return }
        guard explicit || Date().timeIntervalSince(lastPermissionRequest) >= 20 else { return }
        lastPermissionRequest = Date()
        if needsAX {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        } else if needsPost {
            _ = CGRequestPostEventAccess()
        } else if needsInput {
            _ = CGRequestListenEventAccess()
        }
        let pane = (needsAX || needsPost) ? "Privacy_Accessibility" : "Privacy_ListenEvent"
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?"+pane) { NSWorkspace.shared.open(url) }
        refreshPasteAccess()
    }
    func offerPasteAccessOnShow() {
        refreshPasteAccess()
        guard !offeredPermissionOnShow, store.singleClickPaste, store.pasteAccessMissing,
              ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true",
              ProcessInfo.processInfo.environment["OCP_CI_DATA_DIR"] == nil,
              !ProcessInfo.processInfo.arguments.contains("--temporary") else { return }
        offeredPermissionOnShow = true
        requestPasteAccess()
    }
    func configureQueuePasteTap() {
        if let tap=queueTap { CGEvent.tapEnable(tap:tap,enable:false);CFMachPortInvalidate(tap) }
        if let source=queueTapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes) }
        queueTap=nil;queueTapSource=nil;queuePasteKeyHeld=false
        guard store.queuePasteMode else{return}
        guard !store.queue.isEmpty else { store.queuePasteMode=false; return }
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess(), CGPreflightListenEventAccess() else {
            store.queuePasteMode=false
            store.queueAccessMissing=true
            store.status=store.local("Cần cấp quyền để dán hàng đợi.","Permissions required for queue paste.")
            requestPasteAccess(includeInput:true)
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
        guard AXIsProcessTrusted(), CGPreflightListenEventAccess() else { store.pasteMonitorNotice = store.local("Chưa có quyền Trợ năng hoặc Giám sát đầu vào thực tế. Kiểm tra quyền trong Cài đặt.", "Accessibility or Input Monitoring is not currently authorized. Check permissions in Settings."); return }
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
    func applicationDidBecomeActive(_ notification: Notification) { refreshPasteAccess(); configurePasteMonitor() }
    func pasteDestination()->NSRunningApplication? {
        let front=NSWorkspace.shared.frontmostApplication
        return front?.processIdentifier==ProcessInfo.processInfo.processIdentifier ? previous : front
    }
    func directPaste(completion: ((Bool)->Void)? = nil) {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
            store.status = store.local("Đã sao chép. Chưa có quyền dán thực tế; nhấn ⌘V hoặc kiểm tra quyền trong Cài đặt → Riêng tư.", "Copied. Paste access unavailable; press ⌘V or check Settings → Privacy.")
            requestPasteAccess()
            store.playCue(.copy); completion?(false); return
        }
        let own = ProcessInfo.processInfo.processIdentifier; let target = pasteDestination()
        guard let target = target, target.processIdentifier != own, !target.isTerminated else { store.status = "Copied. Select a destination and press ⌘V."; store.playCue(.copy); completion?(false); return }
        let expectedClipboard = NSPasteboard.general.changeCount
        hideHistoryWindow(); target.activate(options: [.activateIgnoringOtherApps])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
            guard AXIsProcessTrusted(), CGPreflightPostEventAccess(), NSPasteboard.general.changeCount == expectedClipboard, NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else { self?.store.status = "Copied. Destination did not activate."; self?.store.playCue(.copy); completion?(false); return }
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
        for (name,id) in [("window",UInt32(1)),("plain",UInt32(2)),("next",UInt32(3)),("pause",UInt32(4)),("settings",UInt32(5)),("note",UInt32(6)),("copyLatest",UInt32(7)),("pasteLatest",UInt32(8)),("pastePlainLatest",UInt32(9)),("queueMode",UInt32(30)),("phone",UInt32(31))] {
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
    func handleKey(_ id: UInt32) {
        switch id {
        case 1: toggle()
        case 2: store.plain.toggle()
        case 3: store.next()
        case 4: store.paused.toggle()
        case 5: showSettings()
        case 6: newBlankNote()
        case 7: if let clip=store.clips.first { _=store.copy(clip) }
        case 8: if let clip=store.clips.first { store.paste(clip) }
        case 9: if let clip=store.clips.first, !clip.text.isEmpty { store.paste(clip,forcePlain:true) }
        case 30: if !store.queue.isEmpty { store.queuePasteMode.toggle() }
        case 31: showPhoneManager()
        case 10...29:
            let all = id >= 20 ? store.clips.filter(\.favorite) : store.clips
            let i = Int(id % 10); if all.indices.contains(i) { store.paste(all[i]) }
        default: break
        }
    }
    func applicationWillTerminate(_ notification: Notification) { outsideClickFallback?.invalidate();outsideClickFallback=nil; if let monitor=localOutsideClickMonitor {NSEvent.removeMonitor(monitor);localOutsideClickMonitor=nil}; if let monitor=outsideClickMonitor {NSEvent.removeMonitor(monitor);outsideClickMonitor=nil}; store.queuePasteMode=false;store.stopLive(); ocp_lan_stop(); if let monitor = pasteMonitor { NSEvent.removeMonitor(monitor); pasteMonitor = nil }; if let monitor = localSelectMonitor { NSEvent.removeMonitor(monitor); localSelectMonitor = nil }; store.flush(); store.flushNotes(); for key in keys { UnregisterEventHotKey(key) }; if let h = eventHandler { RemoveEventHandler(h) } }
}


enum SmartFind {
    static func normalize(_ s:String)->String {
        s.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale(identifier:"vi")).lowercased().replacingOccurrences(of:"đ",with:"d")
    }
    static func words(_ s:String)->[String] { s.split(whereSeparator:{ !$0.isLetter && !$0.isNumber }).map(String.init) }
    static func near(_ a:String,_ b:String)->Bool {
        let x=Array(a), y=Array(b), limit=x.count>=7 ? 2:1
        guard x.count>=3, x.count<=40, abs(x.count-y.count)<=limit else{return false}
        var prev=Array(0...y.count), older=prev
        for i in 1...x.count {
            var row=[i]+Array(repeating:0,count:y.count)
            if !y.isEmpty { for j in 1...y.count {
                row[j]=min(prev[j]+1,row[j-1]+1,prev[j-1]+(x[i-1]==y[j-1] ? 0:1))
                if i>1 && j>1 && x[i-1]==y[j-2] && x[i-2]==y[j-1] {row[j]=min(row[j],older[j-2]+1)}
            }}
            older=prev;prev=row
        }
        return prev[y.count]<=limit
    }
    static func score(_ query:String,_ fields:[String])->Int? {
        let q=normalize(query.trimmingCharacters(in:.whitespacesAndNewlines));if q.isEmpty{return 0}
        let f=fields.map{normalize($0)}
        if f.contains(where:{$0.contains(q)}){return 0}
        let qs=words(q);guard !qs.isEmpty,qs.count<=12 else{return nil}
        let hay=f.joined(separator:" ");let ws=Array(words(String(hay.prefix(24000))).prefix(1500))
        var rank=1
        for t in qs {if hay.contains(t){continue};guard ws.contains(where:{near(t,$0)}) else{return nil};rank+=2}
        return rank
    }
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
// A synchronous layout avoids resize-state feedback and keeps all seven
// buttons the same size, including the centered second row.
struct OCPAdaptiveToolbar: Layout {
    static let spacing: CGFloat = 6
    static let cellHeight: CGFloat = 40
    static let minimumCellWidth: CGFloat = 92
    static func columns(_ available: CGFloat) -> Int {
        available >= 8 * minimumCellWidth + 7 * spacing ? 8 : 4
    }
    static func cellWidth(_ available: CGFloat) -> CGFloat {
        let count = columns(available)
        return max(1, min(112, floor((available - CGFloat(count - 1) * spacing) / CGFloat(count))))
    }
    static func height(_ available: CGFloat, count: Int = 8) -> CGFloat {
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
    @ClipboardViewState private var confirm = false
    @ClipboardViewState private var deleteIDs=Set<UUID>()
    @ClipboardViewState private var clearHistory = false
    @FocusState private var searchFocused: Bool
    var results: [Clip] {
        let key=VisibleHistoryCache.Key(revision:store.historyRevision,query:search,tab:tab,filter:filter,sort:sortOrder,source:sourceFilter,date:dateFilter,queue:tab=="Queue" ? store.queue:[],minute:dateFilter=="Any time" ? 0:Int(Date().timeIntervalSince1970/60))
        return visibleCache.read(key){ computeResults() }
    }
    private func computeResults() -> [Clip] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = store.clips.filter { c in
            (sourceFilter.isEmpty || c.app == sourceFilter) && (dateFilter == "Any time" || (dateFilter == "Today" && Calendar.current.isDateInToday(c.date)) || (dateFilter == "Last 7 days" && c.date >= Date().addingTimeInterval(-7 * 86400))) && (tab == "All" || (tab == "Favorites" && c.favorite) || (tab == "Queue" && store.queue.contains(c.id))) && (filter == "All types" || c.kind == filter)
        }
        let scored: [(Clip,Int)] = q.isEmpty ? candidates.map{($0,0)} : candidates.compactMap { c -> (Clip,Int)? in guard let score = SmartFind.score(q,[c.title,c.text,c.app,c.summary,c.kind]+c.files.map(\.path)) else{return nil};return(c,score) }
        let matching = scored.map{$0.0}
        if tab == "Queue" { return matching.sorted { (store.queue.firstIndex(of: $0.id) ?? Int.max) < (store.queue.firstIndex(of: $1.id) ?? Int.max) } }
        let pinned = matching.filter(\.isPinned).sorted { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
        let normal = matching.filter { !$0.isPinned }
        if !q.isEmpty && sortOrder == "Newest" { return pinned + scored.filter{!$0.0.isPinned}.enumerated().sorted{ $0.element.1 == $1.element.1 ? $0.offset < $1.offset : $0.element.1 < $1.element.1 }.map{$0.element.0} }
        if sortOrder == "Oldest" { return pinned + normal.sorted { $0.date < $1.date } }
        if sortOrder == "A–Z" { return pinned + normal.sorted { $0.summary.localizedStandardCompare($1.summary) == .orderedAscending } }
        return pinned + normal
    }
    var selected: [Clip] { let visible=results; let s=visible.filter{selection.contains($0.id)}; return s.isEmpty && !explicitlyDeselected ? Array(visible.prefix(1)) : s }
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
        store.controller?.showBulkDelete(results,initial:selection)
    }
    var accent: Color { store.themeAccent }
    var scheme: ColorScheme? { OCPTheme.scheme(store.theme) }
    var isLight: Bool { (scheme ?? systemScheme) == .light }
    var palette: OCPTheme { store.appearancePalette(light: isLight) }
    var backgroundColor: Color { palette.canvas }
    var panelColor: Color { palette.surface }
    var topSurfaceColor: Color { store.wallpaperImage != nil ? panelColor.opacity(0.68) : panelColor }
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
        }.buttonStyle(OCPToolbarButton(accent: accent, surface: topSurfaceColor))
            .help(title).accessibilityLabel(title)
    }
    // Native menus are used by the AppKit click overlay; the rest of the
    // SwiftUI row uses the same command list so right-click never copies/pastes.
    private func rowCommands(_ c:Clip)->[OCPRowCommand]{
        [
            .init(store.tr("Copy")){_=store.copyBatch(selection.contains(c.id) ? selected:[c])},
            .init(store.tr("Direct paste")){_=store.copyBatch(selection.contains(c.id) ? selected:[c],direct:true)},
            .init(store.tr("Paste as plain text"),enabled:!c.text.isEmpty){store.paste(c,forcePlain:true)},
            .init(store.tr("Copy trimmed text"),enabled:!c.text.isEmpty){store.copyTransformed(c.text.trimmingCharacters(in:.whitespacesAndNewlines))},
            .init(store.tr("Copy uppercase"),enabled:!c.text.isEmpty){store.copyTransformed(c.text.uppercased())},
            .init(store.tr("Copy lowercase"),enabled:!c.text.isEmpty){store.copyTransformed(c.text.lowercased())},
            .init(store.tr("Preview")){store.controller?.showPreview(c)},
            .init(store.tr("Edit content"),enabled:c.canEditText){store.controller?.showClipEditor(c)},
            .init(store.tr(c.isPinned ? "Unpin":"Pin note")){store.togglePin(c.id)},
            .init(store.tr("Open floating window")){store.newNote(c)},
            .separator,
            .init(store.tr(c.favorite ? "Remove favorite":"Add favorite")){store.favorite([c.id])},
            .init(store.local("Đổi tên gợi nhớ","Rename clipping")){store.controller?.showRename(c)},
            .init(store.tr("Add to serial queue")){store.addQueue([c.id])},
            .separator,
            .init(store.local("Chọn nhiều mục để xóa…","Select multiple to delete…")){openBulkDelete()},
            .init(store.tr("Delete"),destructive:true){requestDelete(selection.contains(c.id) ? Set(selected.map(\.id)):[c.id])}
        ]
    }
    private func flatFilter(_ selection:Binding<String>,options:[String],title:@escaping(String)->String)->some View{
        Menu {
            ForEach(options,id:\.self){value in
                Button {selection.wrappedValue=value} label:{
                    if selection.wrappedValue==value{Label(title(value),systemImage:"checkmark")}
                    else{Text(title(value))}
                }
            }
        } label:{
            HStack(spacing:5){
                Text(title(selection.wrappedValue)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength:2)
                Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold)).foregroundStyle(.secondary)
            }.font(.system(size:12,weight:.medium)).foregroundStyle(Color.primary)
                .padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:24)
                .contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .accessibilityLabel(title(selection.wrappedValue))
    }
    var body: some View {
        let visible=results
        let active=selected.first
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "clipboard.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(accent).frame(width: 42, height: 42).background(topSurfaceColor, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 2) { Text("Open Clipboard").font(.system(size: 19, weight: .bold)); Text(BuildInfo.label).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary) }
                Spacer()
                Button { store.paused.toggle() } label: { Image(systemName: store.paused ? "play.circle" : "pause.circle").font(.system(size: 19)).frame(width: 22, height: 22) }.buttonStyle(OCPSoftButton(accent: accent, surface: topSurfaceColor)).help(store.tr(store.paused ? "Resume capture" : "Pause capture"))
                Button { store.controller?.showNotes() } label: { Image(systemName: "note.text").font(.system(size: 19)).frame(width: 22, height: 22) }.buttonStyle(OCPSoftButton(accent: accent, surface: topSurfaceColor)).help(store.tr("Notes"))
                Button { store.controller?.showSettings() } label: { Image(systemName: "gearshape").font(.system(size: 19)).frame(width: 22, height: 22) }.buttonStyle(OCPSoftButton(accent: accent, surface: topSurfaceColor)).help(store.tr("Settings")).keyboardShortcut(",", modifiers: .command)
            }.padding(.horizontal, 15).padding(.top, 8).padding(.bottom, 10)
            OCPAdaptiveToolbar {
                    action("doc.on.doc", store.tr("Copy"), short: store.local("Sao chép","Copy")) { _=store.copyBatch(selected) }.disabled(active == nil)
                    action("clipboard", store.tr("Paste"), short: store.local("Dán","Paste")) { _=store.copyBatch(selected,direct:true) }.disabled(active == nil)
                    action("eye", store.tr("Preview"), short: store.local("Xem trước","Preview")) { if let c=current {store.controller?.showPreview(c)} }.disabled(active == nil)
                    action("star", store.tr("Favorite"), short: store.local("Yêu thích","Favorite")) { store.favorite(Set(selected.map(\.id))) }.disabled(active == nil)
                    action("text.badge.plus", store.local("Thêm vào hàng đợi","Add to queue"), short: store.local("Hàng đợi","Queue")) { store.addQueue(selected.reversed().map(\.id)) }.disabled(active == nil || tab == "Queue")
                    action(active?.isPinned == true ? "pin.slash" : "pin", store.tr(active?.isPinned == true ? "Unpin" : "Pin note"), short: active?.isPinned == true ? store.local("Bỏ ghim","Unpin") : store.local("Ghim","Pin")) { if let c = current { store.togglePin(c.id) } }.disabled(active == nil)
                    action("macwindow", store.tr("Open floating window"), short: store.local("Cửa sổ nổi","Float")) { if let c = current { store.newNote(c) } }.disabled(active == nil)
                    action("qrcode",store.local("Quản lý qua điện thoại","Manage on phone"),short:"QR") { store.controller?.showPhoneManager() }
            }.padding(.horizontal, 12).padding(.bottom, 4)
            if store.pasteAccessMissing || store.queueAccessMissing {
                HStack(spacing: 8) {
                    Image(systemName:"exclamationmark.shield").foregroundStyle(.orange)
                    Text(store.pasteAccessMissing ? store.local("Thiếu quyền dán","Paste access required") : store.local("Thiếu quyền hàng đợi","Queue access required")).font(.caption.weight(.medium))
                    Spacer(minLength: 0)
                    Button(store.local("Cấp quyền ngay","Grant access")) { store.controller?.requestPasteAccess(includeInput:store.queueAccessMissing, explicit:true) }.buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:true)).controlSize(.small)
                    Button(store.local("Kiểm tra lại","Check again")) { store.controller?.refreshPasteAccess(); store.controller?.configurePasteMonitor() }.controlSize(.small)
                }.padding(8).background(panelColor,in:RoundedRectangle(cornerRadius:8)).padding(.horizontal,12).padding(.top,4)
            }
            HStack(spacing: 4) { nav("All","tray.full",store.clips.count); nav("Favorites","star",store.clips.filter(\.favorite).count); nav("Queue","list.number",store.queue.count) }.padding(.horizontal, 12).padding(.top, 10)
            if tab == "Queue" { PasteQueueView(store:store) } else {
            HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField(store.tr("Search clipboard…"), text: $search).textFieldStyle(.plain).focused($searchFocused).onSubmit { _ = store.copyBatch(selected,direct:true) }; if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless) }; flatFilter($filter,options:["All types","Text","Rich text","Image","Files","Other"],title:{store.tr($0)}).frame(width:125) }.padding(10).background(topSurfaceColor, in: RoundedRectangle(cornerRadius: 13)).padding(14)
            HStack(spacing: 8) {
                flatFilter($sortOrder,options:["Newest","Oldest","A–Z"],title:{store.tr($0)})
                flatFilter($sourceFilter,options:[""]+Array(Set(store.clips.map(\.app))).filter{!$0.isEmpty}.sorted(),title:{$0.isEmpty ? store.tr("Any application"):$0})
                flatFilter($dateFilter,options:["Any time","Today","Last 7 days"],title:{store.tr($0)})
            }.padding(8).background(panelColor.opacity(0.85), in: RoundedRectangle(cornerRadius: 11)).padding(.horizontal, 14).padding(.bottom, 8)
            if selected.count>1 { HStack {Text(store.language=="vi" ? "Đã chọn \(selected.count) mục" : "\(selected.count) selected").font(.caption);Spacer();Button(store.local("Dán tất cả","Paste all")){_=store.copyBatch(selected,direct:true)};Button(store.language=="vi" ? "Bỏ chọn (⌘D)":"Deselect (⌘D)"){deselectAll()} }.padding(.horizontal,14).padding(.bottom,6) }
            if visible.isEmpty { VStack(spacing: 10) { Spacer(); Image(systemName: search.isEmpty ? "clipboard" : "magnifyingglass").font(.system(size: 38, weight: .light)).foregroundStyle(.secondary); Text(store.tr(search.isEmpty ? "No clippings yet" : "No matching clippings")).font(.headline); Text(store.tr(search.isEmpty ? "Copy text, an image or files to get started." : "Try another search or filter.")).font(.caption).foregroundStyle(.secondary); Spacer() }.frame(maxWidth: .infinity) }
            else { ScrollView(.vertical,showsIndicators:true) {
                LazyVStack(spacing:6){
                    ForEach(visible) { c in
                        ClipInteractiveRow(clip:c,store:store,onClick:{flags,clicks in rowClick(c,modifiers:flags,clicks:clicks)},commands:{rowCommands(c)})
                            .padding(.horizontal,12).padding(.vertical,5)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background(selection.contains(c.id) ? accent.opacity(0.22):panelColor.opacity(0.68),in:RoundedRectangle(cornerRadius:12))
                    }
                }.padding(.horizontal,4)
            }.ocpSoftScrollEdges().onDeleteCommand { requestDelete(Set(selected.map(\.id))) } }
            }
            HStack(spacing: 10) { Circle().fill(store.paused ? Color.orange : Color.green).frame(width: 7, height: 7); Text(store.tr(store.paused ? "Paused" : store.status)).lineLimit(1).font(.caption).foregroundStyle(.secondary); Spacer(minLength:4); HStack(spacing:4) { Image(systemName:store.liveStatus==2 ? "checkmark.icloud" : "icloud.slash").foregroundStyle(store.liveStatus==2 ? Color.green:Color.secondary);Text("Sync").foregroundStyle(.secondary) }.font(.caption).help(store.livePaired ? (store.liveStatus==2 ? "LAN connected":"LAN reconnecting") : "LAN not paired"); Divider().frame(height:12); HStack(spacing:4){Image(systemName:"internaldrive");Text(store.storageLabel).monospacedDigit()}.font(.caption).foregroundStyle(.secondary).fixedSize().help(store.language=="vi" ? "Dung lượng tệp dữ liệu cục bộ của ứng dụng, gồm lịch sử, ghi chú, ảnh nền và tệp LAN; không phải RAM." : "Local app data file sizes, including history, notes, wallpaper and LAN files; not RAM."); Menu { Button(store.language == "vi" ? (store.showMenuBarIcon ? "Ẩn icon thanh menu" : "Hiện icon thanh menu") : (store.showMenuBarIcon ? "Hide menu bar icon" : "Show menu bar icon")) { store.showMenuBarIcon.toggle() }; Button(store.tr("Focus search")) { searchFocused = true }.keyboardShortcut("f", modifiers: .command); Button(store.tr("Rename selected")) { if let c = current { store.controller?.showRename(c) } }; Button(store.local("Chọn nhiều mục để xóa…","Select multiple to delete…")){openBulkDelete()}; Button(store.tr("Delete selected"), role: .destructive) { requestDelete(Set(selected.map(\.id))) }; Button(store.tr("Clear non-favorites"), role: .destructive) { clearHistory = true }; Divider(); Button(store.tr("Quit Open Clipboard Pro")) { NSApp.terminate(nil) } } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize(); Text(store.windowShortcutLabel).font(.caption.monospaced()).foregroundStyle(.secondary) }.padding(12)
        }.ocpControls(store.themeAccent).frame(minWidth: 420, minHeight: 460).background { GeometryReader { geo in ZStack { backgroundColor; LinearGradient(colors: [panelColor.opacity(0.48), backgroundColor], startPoint: .topLeading, endPoint: .bottomTrailing); if let image=store.wallpaperImage { Image(nsImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped().opacity(store.wallpaperOpacity) } } }.clipped().ignoresSafeArea(.container, edges: .top) }.onAppear{store.loadWallpaper();store.controller?.applyWindowTheme()}.onChange(of: systemScheme){ _ in store.controller?.applyWindowTheme() }.tint(accent).preferredColorScheme(scheme).environment(\.locale, Locale(identifier: store.language))
        .background(Button("") { _=store.copyBatch(selected,direct:true) }.keyboardShortcut(.return, modifiers: []).opacity(0).frame(width: 0,height: 0))
        .background(Button("") { if !searchFocused { explicitlyDeselected=false;selection=Set(results.map(\.id));selectionAnchor=results.first?.id } }.keyboardShortcut("a",modifiers:.command).disabled(searchFocused).opacity(0).frame(width:0,height:0))

        .background(Button("") { deselectAll() }.keyboardShortcut("d",modifiers:.command).disabled(searchFocused).opacity(0).frame(width:0,height:0))
        .alert(store.tr("Delete selected clippings?"), isPresented: $confirm) { Button(store.tr("Cancel"), role: .cancel) {deleteIDs=[]}; Button(store.tr("Delete"), role: .destructive) { store.delete(deleteIDs);selection.subtract(deleteIDs);deleteIDs=[] } } message: { Text(store.language=="vi" ? "Xóa \(deleteIDs.count) mục khỏi lịch sử cục bộ. Mục đã ghim hoặc yêu thích cũng bị xóa nếu được chọn." : "Remove \(deleteIDs.count) items from local history, including selected pinned or favorite items.") }
        .alert(store.tr("Clear non-favorite history?"), isPresented: $clearHistory) { Button(store.tr("Cancel"), role: .cancel) {}; Button(store.tr("Clear"), role: .destructive) { store.delete(Set(store.clips.filter { !$0.favorite && !$0.isPinned }.map(\.id))) } }
        .alert("Open Clipboard Pro", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        .onChange(of: tab) { _ in selection = []; selectionAnchor=nil;explicitlyDeselected=false }.onChange(of: search) { _ in selection = []; selectionAnchor=nil;explicitlyDeselected=false }.onChange(of: filter) { _ in selection = []; selectionAnchor=nil;explicitlyDeselected=false }
    }
}
struct PasteQueueView: View {
    @ObservedObject var store: Store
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
                OCPFlatMenu(title:store.local("Bộ đã lưu","Saved sets"),selection:$selectedSet,options:[(nil as UUID?,store.local("Chọn bộ…","Choose set…"))]+store.savedQueues.map{(Optional($0.id),$0.name+" ("+String($0.items.count)+")")},accent:store.themeAccent)
                Button(store.local("Lưu bộ","Save set")){
                    store.controller?.showNameEditor(key:"queue-save",title:store.local("Tên bộ hàng đợi","Queue set name"),value:"",allowEmpty:false){value in
                        store.saveQueueSet(value)
                        selectedSet=store.savedQueues.first(where:{$0.name==value.trimmingCharacters(in:.whitespacesAndNewlines)})?.id
                    }
                }.disabled(store.queue.isEmpty || store.queuePastePending)
                Menu {
                    Button(store.local("Nạp bộ","Load set")){if store.queue.isEmpty {if let id=selectedSet{store.restoreQueueSet(id)}} else{confirmLoad=true}}
                    Button(store.local("Đổi tên bộ","Rename set")){if let set=store.savedQueues.first(where:{$0.id==selectedSet}){
                        store.controller?.showNameEditor(key:"queue-rename-"+set.id.uuidString,title:store.local("Tên bộ hàng đợi","Queue set name"),value:set.name,allowEmpty:false){value in store.renameQueueSet(set.id,value)}
                    }}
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
                            ClipRow(clip:clip,size:store.rowSize,fontSize:store.fontSize,kindLabel:store.tr(clip.kind),language:store.language)
                            Button{store.controller?.showRename(clip)}label:{Image(systemName:"pencil")}.buttonStyle(.borderless).help(store.local("Đổi tên gợi nhớ","Rename clipping"))
                            Button{store.removeFromQueue([clip.id])}label:{Image(systemName:"minus.circle")}.buttonStyle(.borderless).help(store.local("Chỉ bỏ khỏi hàng đợi","Remove from queue only"))
                        }.disabled(store.queuePastePending)
                    }.onMove{store.moveQueue(from:$0,to:$1)}
                }.listStyle(.inset).scrollContentBackground(.hidden).ocpSoftScrollEdges()
            }
        }.padding(.horizontal,14).padding(.vertical,8)
        .alert(store.local("Thay hàng đợi hiện tại?","Replace the current queue?"),isPresented:$confirmLoad){Button(store.tr("Cancel"),role:.cancel){};Button(store.local("Nạp bộ","Load set")){if let id=selectedSet{store.restoreQueueSet(id)}}}
        .alert(store.local("Xóa hàng đợi hiện tại?","Clear current queue?"),isPresented:$confirmClear){Button(store.tr("Cancel"),role:.cancel){};Button(store.tr("Clear"),role:.destructive){store.clearQueue()}}
        .alert(store.local("Xóa bộ đã lưu?","Delete saved set?"),isPresented:$confirmDeleteSet){Button(store.tr("Cancel"),role:.cancel){};Button(store.tr("Delete"),role:.destructive){if let id=selectedSet{store.deleteQueueSet(id);selectedSet=nil}}}
    }
}
private struct OCPNameEditor:View {
    @ObservedObject var store:Store
    let title:String
    @ClipboardViewState private var value:String
    let allowEmpty:Bool
    let onSave:(String)->Void
    let onClose:()->Void
    init(store:Store,title:String,value:String,allowEmpty:Bool,onSave:@escaping(String)->Void,onClose:@escaping()->Void){
        self.store=store
        self.title=title
        self.allowEmpty=allowEmpty
        self.onSave=onSave
        self.onClose=onClose
        _value=ClipboardViewState(wrappedValue:value)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            Text(title).font(.headline)
            TextField(store.tr("Label"),text:$value).ocpField()
            HStack{
                Spacer()
                Button(store.tr("Cancel"),action:onClose).keyboardShortcut(.cancelAction)
                Button(store.tr("Save")){onSave(value);onClose()}.keyboardShortcut(.defaultAction)
                    .disabled(!allowEmpty && value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:340)
    }
}
struct BulkDeleteView:View {
    @ObservedObject var store:Store
    let items:[Clip]
    let onClose:()->Void
    @ClipboardViewState private var chosen:Set<UUID> = []
    @ClipboardViewState private var confirmation=false
    init(store:Store,items:[Clip],initial:Set<UUID>,onClose:@escaping()->Void){
        self.store=store;self.items=items;self.onClose=onClose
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
            }.scrollContentBackground(.hidden).frame(minHeight:220).ocpSoftScrollEdges()
            HStack{Spacer();Button(store.tr("Cancel")){onClose()};Button(vi ? "Xóa \(chosen.count) mục":"Delete \(chosen.count) items",role:.destructive){confirmation=true}.disabled(chosen.isEmpty)}
        }.padding(18).frame(minWidth:420,minHeight:400).tint(store.themeAccent)
        .alert(vi ? "Xác nhận xóa":"Confirm deletion",isPresented:$confirmation){
            Button(store.tr("Cancel"),role:.cancel){}
            Button(store.tr("Delete"),role:.destructive){store.delete(chosen);onClose()}
        } message:{Text(vi ? "Xóa \(chosen.count) mục đã chọn khỏi lịch sử cục bộ, kể cả mục ghim hoặc yêu thích đã chọn." : "Delete \(chosen.count) selected local history items, including selected pinned and favorite items.")}
    }
}
struct NoteListView: View {
    @ObservedObject var store: Store
    let onClose:()->Void
    @ClipboardViewState private var deleteID: UUID? = nil
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Text(store.tr("Notes")).font(.title2.bold()); Spacer(); Button(store.tr("New note")) { store.newNote() }; Button(store.tr("Done")) { onClose() } }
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
                }.scrollContentBackground(.hidden).ocpSoftScrollEdges()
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
                TextField(store.tr("Note title"),text:titleBinding).ocpField().font(.headline)
                Button { store.controller?.setNoteFloating(id, !(note?.floating ?? true)) } label: { Image(systemName: (note?.floating ?? true) ? "pin.fill" : "pin") }.buttonStyle(.borderless).help(store.tr("Keep on top"))
                Menu { ForEach(["Yellow","Mint","Blue note","Pink note","Purple note","White"],id:\.self) { color in Button(store.tr(color)) { store.editNote(id) { $0.color = color } } } } label: { Image(systemName:"paintpalette") }.menuStyle(.borderlessButton).fixedSize().help(store.tr("Note color"))
            }
            Divider()
            if let data = note?.imageData, let image = NSImage(data:data) {
                Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:150).frame(maxWidth:.infinity)
            }
            TextEditor(text:textBinding).font(.system(size:14)).scrollContentBackground(.hidden).frame(minHeight:65).ocpSoftEditorEdges()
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
// Keep the native menu's target alive for the duration of menu tracking.
struct OCPRowCommand {
    let title:String?
    let enabled:Bool
    let destructive:Bool
    let action:()->Void
    init(_ title:String?,enabled:Bool=true,destructive:Bool=false,action:@escaping()->Void){
        self.title=title;self.enabled=enabled;self.destructive=destructive;self.action=action
    }
    static var separator:Self{.init(nil){}}
}
private final class OCPRowMenuItem:NSMenuItem{
    var run:(()->Void)?
    @objc func invoke(){run?()}
}
// Read modifiers from the mouse event itself, not from a delayed SwiftUI tap callback.
struct ClipRowClickTarget: NSViewRepresentable {
    let action: (NSEvent.ModifierFlags, Int) -> Void
    let commands:()->[OCPRowCommand]
    var rightOnly=false
    final class ClickView: NSView {
        var rightOnly=false
        override func hitTest(_ point:NSPoint)->NSView? {
            if rightOnly {
                guard let event=NSApp.currentEvent,event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) else{return nil}
            }
            return super.hitTest(point)
        }
        var action: ((NSEvent.ModifierFlags, Int) -> Void)?
        var commands:(()->[OCPRowCommand])?
        override func rightMouseDown(with event:NSEvent){
            guard let commands else{super.rightMouseDown(with:event);return}
            let menu=NSMenu()
            menu.autoenablesItems=false
            for command in commands(){
                guard let title=command.title else{menu.addItem(.separator());continue}
                let item=OCPRowMenuItem(title:title,action:#selector(OCPRowMenuItem.invoke),keyEquivalent:"")
                item.run=command.action;item.target=item;item.isEnabled=command.enabled
                menu.addItem(item)
            }
            guard let window=window else{return}
            if !window.isKeyWindow {window.makeKey()}
            if let controller=NSApp.delegate as? Controller {
                controller.trackRowMenu {NSMenu.popUpContextMenu(menu,with:event,for:self)}
            }else{
                NSMenu.popUpContextMenu(menu,with:event,for:self)
            }
        }
        private var downFlags: NSEvent.ModifierFlags = []
        private var downClicks = 1
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) {rightMouseDown(with:event);downClicks=0;return}
            downFlags=event.modifierFlags;downClicks=event.clickCount
        }
        override func mouseUp(with event: NSEvent) {
            guard downClicks>0,bounds.contains(convert(event.locationInWindow,from:nil)) else { return }
            action?(downFlags,downClicks)
        }
    }
    func makeNSView(context: Context) -> ClickView { let v=ClickView();v.action=action;v.commands=commands;v.rightOnly=rightOnly;return v }
    func updateNSView(_ nsView: ClickView, context: Context) { nsView.action=action;nsView.commands=commands;nsView.rightOnly=rightOnly }
}
struct ClipInteractiveRow: View {
    let clip: Clip
    @ObservedObject var store: Store
    let onClick: (NSEvent.ModifierFlags, Int) -> Void
    let commands:()->[OCPRowCommand]
    @ClipboardViewState private var hovering = false
    var body: some View {
        HStack(spacing: 5) {
            ClipRow(clip: clip, size: store.rowSize, fontSize: store.fontSize, kindLabel: store.tr(clip.kind), language: store.language)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .overlay { ClipRowClickTarget(action:onClick,commands:commands) }
            VStack(alignment:.trailing,spacing:2) {
                TimelineView(.periodic(from: Date(), by: 60)) { context in
                    Text(ClipRow(clip:clip,size:store.rowSize,fontSize:store.fontSize,kindLabel:store.tr(clip.kind),language:store.language).age(context.date)).font(.system(size:10)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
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
                .overlay {ClipRowClickTarget(action:{_,_ in},commands:commands,rightOnly:true)}
        }.contentShape(Rectangle()).onHover { hovering = $0 }
    }
}
struct ClipEditView: View {
    let clip: Clip
    @ObservedObject var store: Store
    let onClose:()->Void
    @ClipboardViewState private var content: String = ""
    @ClipboardViewState private var failed = false
    init(clip: Clip, store: Store,onClose:@escaping()->Void) {
        self.clip = clip; self.store = store;self.onClose=onClose
        _content = ClipboardViewState(initialValue: clip.text)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.tr("Edit clipping")).font(.headline)
            TextEditor(text: $content).font(.system(size: store.fontSize)).scrollContentBackground(.hidden).frame(minHeight:180).background(Color.secondary.opacity(0.06),in:RoundedRectangle(cornerRadius:10,style:.continuous)).ocpSoftEditorEdges()
            if clip.kind == "Rich text" { Text(store.tr("Editing saves plain text; original formatting will be removed.")).font(.caption).foregroundStyle(.secondary) }
            if failed { Text(store.tr("Unable to save edited content; it may duplicate another item.")).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(store.tr("Cancel")) { onClose() }.keyboardShortcut(.cancelAction)
                Button(store.tr("Save")) { if store.editText(clip.id, content) { onClose() } else { failed = true } }.disabled(content.isEmpty)
            }
        }.padding(20).frame(minWidth: 400, minHeight: 300).tint(store.themeAccent)
    }
}
struct ClipRow: View {
    let clip: Clip; let size: Double; let fontSize: Double; let kindLabel: String; let language: String
    func age(_ now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(clip.date) / 60))
        if minutes == 0 { return language == "vi" ? "Vừa xong" : "Just now" }
        if minutes < 60 { return language == "vi" ? "\(minutes) phút" : "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return language == "vi" ? "\(hours) giờ" : "\(hours)h" }
        return language == "vi" ? "\(hours / 24) ngày" : "\(hours / 24)d"
    }
    var sourceIcon: NSImage? { guard !clip.bundle.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: clip.bundle) else { return nil }; return NSWorkspace.shared.icon(forFile: url.path) }
    var body: some View {
        HStack(spacing: 11) {
            Group { if clip.kind == "Image" { if let image = ClipboardThumbnailCache.shared.thumbnail(clip) { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) } else { Image(systemName: "photo").font(.system(size:24)).foregroundStyle(.secondary) } } else if let file = clip.files.first { OCPFilePreviewIcon(url:file).id(file) } else if let icon = sourceIcon { Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit) } else { Image(systemName: clip.kind == "Text" ? "doc.text" : "clipboard").font(.system(size: 24)).foregroundStyle(.secondary) } }.frame(width: 43, height: 43).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) { HStack { Text(kindLabel.uppercased()).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary); if clip.favorite { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.yellow) }; Spacer(minLength: 0) }; Text(clip.summary).font(.system(size: fontSize)).lineLimit(2).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading); Text(clip.app + (clip.kind == "Text" ? "  •  \(clip.text.count) chars" : "")).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
        }.padding(.vertical, 4).frame(minHeight: size).accessibilityElement(children: .combine)
    }
}
struct PreviewView: View {
    let clip: Clip; @ObservedObject var store: Store; let onClose:()->Void
    var body: some View { VStack(alignment: .leading, spacing: 14) { HStack { VStack(alignment: .leading) { Text(clip.title.isEmpty ? store.tr(clip.kind) : clip.title).font(.title2.bold()); Text(clip.app + "  •  " + clip.date.formatted()).font(.caption).foregroundStyle(.secondary) }; Spacer(); Button(store.tr("Done")) { onClose() }.keyboardShortcut(.cancelAction) }; Divider(); if let image = clip.image { Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity) } else if !clip.files.isEmpty { List(clip.files, id: \.self) { file in HStack { Text(file.path).textSelection(.enabled); Spacer(); Button(store.tr("Reveal")) { NSWorkspace.shared.activateFileViewerSelecting([file]) }; Button(store.tr("Open")) { NSWorkspace.shared.open(file) } } }.scrollContentBackground(.hidden).ocpSoftScrollEdges() } else if !clip.text.isEmpty { ScrollView { Text(clip.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.ocpSoftScrollEdges() } else { Text("Stored formats: " + clip.items.flatMap { $0.formats.keys }.joined(separator: ", ")).textSelection(.enabled) }; Spacer(); HStack { Button(store.tr("Copy")) { store.copy(clip); onClose() }; Button(store.tr("Paste")) { onClose(); store.paste(clip) }; Spacer() } }.padding(20).frame(width: 560, height: 420) }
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
                OCPFlatMenu(title:store.local("Chọn phím","Choose key"),selection:$chosenCode,options:keyChoices.map{($0.code,$0.key)},accent:store.themeAccent).frame(width:145)
            }
            HStack(spacing: 12) {
                Toggle("⌘ Cmd", isOn: $command)
                Toggle("⌃ Ctrl", isOn: $control)
                Toggle("⌥ Opt", isOn: $option)
                Toggle("⇧ Shift", isOn: $shift)
            }.toggleStyle(OCPFlatToggle(accent:store.themeAccent))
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
                    .buttonStyle(OCPFlatButton(accent:store.themeAccent,compact:true)).disabled(store.disabledShortcuts.contains(name) || store.globalShortcuts[name] == nil).help(store.language == "vi" ? "Bỏ phím tắt" : "Remove shortcut")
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
                    row("pause",store.local("Tạm dừng / tiếp tục ghi","Pause / resume capture"))
                    row("settings",store.local("Mở cài đặt","Open settings"))
                    row("note",store.local("Tạo ghi chú nổi","New floating note"))
                    row("copyLatest",store.local("Sao chép mục mới nhất","Copy newest item"))
                    row("pasteLatest",store.local("Dán mục mới nhất","Paste newest item"))
                    row("pastePlainLatest",store.local("Dán văn bản thuần mới nhất","Paste newest plain text"))
                    row("queueMode",store.local("Bật / tắt dán hàng đợi","Toggle queue paste mode"))
                    row("phone",store.local("Quản lý qua điện thoại (QR)","Phone manager (QR)"))
                    Divider()
                    Toggle(store.tr("Enable 20 quick-paste shortcuts"), isOn: $store.quickKeys).disabled(recording != nil)
                    if store.quickKeys {
                        Text(store.language == "vi" ? "Mục gần đây" : "Recent items").font(.headline)
                        ForEach(0..<10, id: \.self) { i in row("recent\(i)", store.language == "vi" ? "Dán mục gần đây \(i+1)" : "Paste recent \(i+1)") }
                        Divider()
                        Text(store.local("Mục yêu thích","Favorites")).font(.headline)
                        ForEach(0..<10, id: \.self) { i in row("favorite\(i)", store.language == "vi" ? "Dán mục yêu thích \(i+1)" : "Paste favorite \(i+1)") }
                    }

                }.padding(.trailing, 6)
            }.ocpSettingsScroll()
        }.onDisappear { finish() }
    }
}
// Keep native color-panel tracking local to this small view. Publishing Store
// changes for every mouse movement used to rebuild all clipboard rows and settings.
struct SmoothAccentPicker: View {
    let store: Store
    let current: Color
    let title: String
    @ClipboardViewState private var draft: Color = .clear
    @ClipboardViewState private var pending: [Double]? = nil
    @ClipboardViewState private var commitTask: Task<Void,Never>? = nil
    init(store:Store,current:Color,title:String) {
        self.store=store;self.current=current;self.title=title
        _draft=ClipboardViewState(initialValue:current)
    }
    private func commit() {
        commitTask?.cancel();commitTask=nil
        guard let rgb=pending else{return}
        pending=nil
        store.applyCustomAccent(rgb)
    }
    var body: some View {
        ColorPicker(title,selection:Binding(get:{draft},set:{color in
            guard let c=NSColor(color).usingColorSpace(.sRGB) else{return}
            let rgb=[Double(c.redComponent),Double(c.greenComponent),Double(c.blueComponent)].map{ min(1,max(0,$0)) }
            guard rgb != pending else{return}
            draft=color;pending=rgb
            commitTask?.cancel()
            commitTask=Task { @MainActor in
                try? await Task.sleep(nanoseconds:150_000_000)
                guard !Task.isCancelled else{return}
                commit()
            }
        }),supportsOpacity:false)
        .onChange(of:current){color in if pending==nil && draft != color {draft=color}}
        .onDisappear{commit()}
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
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.setValue("no-cache, no-store, max-age=0",forHTTPHeaderField:"Cache-Control")
        request.setValue("no-cache",forHTTPHeaderField:"Pragma")
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session=URLSession(configuration:config)
        defer {session.finishTasksAndInvalidate()}
        let (data,response)=try await session.data(for:request)
        guard let http=response as? HTTPURLResponse,http.statusCode==200 else{throw fail("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0): \(url.host ?? "")")}
        return try JSONDecoder().decode(type,from:data)
    }
    struct Release:Decodable {
        struct Asset:Decodable {let name:String;let digest:String?;let browser_download_url:String}
        let tag_name:String;let draft:Bool;let prerelease:Bool;let assets:[Asset]
    }
    struct Revision:Decodable {let sha:String}
    struct Preview:Decodable {let version:String;let sha256:String;let source_sha:String;let build:Int;var run_id:Int64? = nil;var run_attempt:Int? = nil;var architecture:String? = nil}
    struct Branch:Decodable {let commit:Revision}
    struct CIRun:Decodable {let path:String;let head_sha:String;let head_branch:String;let status:String;let conclusion:String?;let run_number:Int;let run_attempt:Int}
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
        return OCPUpdateChoice(id:revision,label:"v\(p.version) • build \(p.build) • \(p.source_sha.prefix(7))",version:p.version,build:String(p.build),commit:String(p.source_sha.prefix(7)),digest:p.sha256,url:url)
    }
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        func parts(_ value: String) -> [Int]? {
            let fields = value.split(separator: ".", omittingEmptySubsequences: false)
            let numbers = fields.compactMap { Int($0) }
            return fields.count == 3 && numbers.count == 3 && numbers.allSatisfy { $0 >= 0 } ? numbers : nil
        }
        guard let a = parts(candidate), let b = parts(installed) else { return false }
        return b.lexicographicallyPrecedes(a)
    }
    static func newerBuild(version:String, build:Int, source:String, installedVersion:String, installedBuild:String, installedSource:String) -> Bool {
        if isNewer(version, than: installedVersion) { return true }
        guard version == installedVersion else { return false }
        return installedSource == "local" || build > (Int(installedBuild) ?? 0)
    }
    // Only existing published DMGs are offered. Every CI candidate (including
    // historical builds) must match a completed successful macOS run.
    static func verifiedPreview(_ revision:String) async throws -> OCPUpdateChoice {
        guard validHash(revision,40) else { throw fail("Invalid CI revision") }
        let p = try await json(URL(string:"https://raw.githubusercontent.com/\(repo)/\(revision)/macos/latest.json")!,as:Preview.self)
        guard let choice = previewChoice(p,revision:revision), let id = p.run_id, id > 0,
              let attempt = p.run_attempt, attempt > 0 else { throw fail("Invalid CI metadata") }
        let run = try await json(URL(string:"https://api.github.com/repos/\(repo)/actions/runs/\(id)")!,as:CIRun.self)
        let validWorkflow = (run.path == ".github/workflows/clipboard-lab.yml" || run.path == ".github/workflows/ocp-experimental-transfer.yml")
        let validBranch = (run.head_branch == "main" || run.head_branch == "lab" || run.head_branch == "experiment/ocp-double-buffering")
        guard validWorkflow,validBranch,run.head_sha == p.source_sha,
              run.status == "completed",run.conclusion == "success",
              run.run_number == p.build,run.run_attempt == attempt else { throw fail("CI build has not passed verification") }
        return choice
    }
    // This pointer is written by a separate workflow only after the producing
    // macOS workflow has completed successfully; it pins the immutable DMG.
    struct VerifiedPointer:Decodable {let schema:Int;let revision:String;let preview:Preview}
    static func pointerURL(_ channel:String)->URL {
        var url=URLComponents(string:"https://raw.githubusercontent.com/\(repo)/updates/\(channel)/verified-update.json")!
        url.queryItems=[URLQueryItem(name:"refresh",value:UUID().uuidString)]
        return url.url!
    }
    static func freshPointer(_ channel:String) async throws -> VerifiedPointer {
        // Resolve the moving branch through GitHub REST, then read the immutable commit.
        // Raw branch URLs may remain stale at the CDN even with a random query.
        var endpoint=URLComponents(string:"https://api.github.com/repos/\(repo)/git/ref/heads/updates/\(channel)")!
        endpoint.queryItems=[URLQueryItem(name:"refresh",value:UUID().uuidString)]
        struct RefObject:Decodable { let object:Revision }
        let ref:RefObject
        do { ref=try await json(endpoint.url!,as:RefObject.self) }
        catch { return try await json(pointerURL(channel),as:VerifiedPointer.self) }
        guard validHash(ref.object.sha,40) else {throw fail("Invalid verified pointer revision")}
        return try await json(URL(string:"https://raw.githubusercontent.com/\(repo)/\(ref.object.sha)/verified-update.json")!,as:VerifiedPointer.self)
    }
    static func staticVerifiedPreview() async throws -> OCPUpdateChoice {
        try await retryVerified { try await loadVerifiedPreview() }
    }
    static func retryVerified<T>(_ load:() async throws -> T) async throws -> T {
        for attempt in 0..<3 {
            try Task.checkCancellation()
            do { return try await load() }
            catch {
                if attempt==2 { throw error }
                try await Task.sleep(nanoseconds:UInt64(attempt+1)*350_000_000)
            }
        }
        throw fail("Update verification failed")
    }
    static func loadVerifiedPreview() async throws -> OCPUpdateChoice {
        let pointer = try await freshPointer("ocp-verified")
        guard pointer.schema==1, validHash(pointer.revision,40),
              let choice=previewChoice(pointer.preview,revision:pointer.revision),
              let run=pointer.preview.run_id,run>0,let attempt=pointer.preview.run_attempt,attempt>0 else {throw fail("Invalid verified update pointer")}
        let p=try await json(URL(string:"https://raw.githubusercontent.com/\(repo)/\(pointer.revision)/macos/latest.json")!,as:Preview.self)
        guard p.version==pointer.preview.version,p.build==pointer.preview.build,p.sha256==pointer.preview.sha256,
              p.source_sha==pointer.preview.source_sha,p.run_id==run,p.run_attempt==attempt else {throw fail("Verified pointer does not match immutable manifest")}
        return choice
    }
    static var supportsARM64:Bool {
        #if arch(arm64)
        return true
        #else
        var value:Int32=0
        var size=MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64",&value,&size,nil,0)==0 && value==1
        #endif
    }
    static func arm64Choice(_ p:Preview,revision:String)->OCPUpdateChoice? {
        guard supportsARM64,p.architecture=="arm64",validHash(revision,40),validHash(p.source_sha,40),validHash(p.sha256),
              p.build>0,p.version.range(of:"^[0-9]+\\.[0-9]+\\.[0-9]+$",options:.regularExpression) != nil,
              let url=URL(string:"https://raw.githubusercontent.com/\(repo)/\(revision)/macos-arm64/OpenClipboardPro-arm64.dmg") else{return nil}
        return OCPUpdateChoice(id:revision,label:"v\(p.version) • ARM64 • build \(p.build)",version:p.version,build:String(p.build),commit:String(p.source_sha.prefix(7)),digest:p.sha256,url:url)
    }
    // Published only after the native ARM64 DMG passes signing, checksum and real
    // clipboard smoke. Intel/Windows are intentionally not part of this gate.
    static func staticVerifiedARM64() async throws -> OCPUpdateChoice {
        try await retryVerified { try await loadVerifiedARM64() }
    }
    static func loadVerifiedARM64() async throws -> OCPUpdateChoice {
        let pointer=try await freshPointer("ocp-arm64")
        guard pointer.schema==1,let choice=arm64Choice(pointer.preview,revision:pointer.revision),
              let run=pointer.preview.run_id,run>0,let attempt=pointer.preview.run_attempt,attempt>0 else{throw fail("Invalid ARM64 update pointer")}
        let p=try await json(URL(string:"https://raw.githubusercontent.com/\(repo)/\(pointer.revision)/macos-arm64/latest.json")!,as:Preview.self)
        guard p.architecture=="arm64",p.version==pointer.preview.version,p.build==pointer.preview.build,p.sha256==pointer.preview.sha256,p.source_sha==pointer.preview.source_sha,p.run_id==run,p.run_attempt==attempt else{throw fail("ARM64 manifest mismatch")}
        return choice
    }
    // Native and universal DMGs can have different hashes for the same build.
    // Keep one row per installed identity; prefer the native artifact on ties.
    static func normalizedCatalog(_ choices:[OCPUpdateChoice])->[OCPUpdateChoice] {
        let sorted=choices.sorted {
            if $0.version != $1.version { return isNewer($0.version,than:$1.version) }
            let a=Int($0.build) ?? 0,b=Int($1.build) ?? 0
            if a != b { return a>b }
            let nativeA=$0.url.path.contains("/macos-arm64/"),nativeB=$1.url.path.contains("/macos-arm64/")
            if nativeA != nativeB { return nativeA }
            if $0.commit != $1.commit { return $0.commit<$1.commit }
            return $0.id<$1.id
        }
        var identities=Set<String>(),digests=Set<String>()
        return sorted.filter { c in
            let key=c.build.isEmpty || c.commit.isEmpty ? "digest:"+c.digest : c.version+"/"+c.build+"/"+c.commit
            guard !identities.contains(key),!digests.contains(c.digest) else {return false}
            identities.insert(key);digests.insert(c.digest);return true
        }
    }
    enum Channel: String, CaseIterable {
        case lab
        case stable
    }
    static func latestStableRelease() async throws -> OCPUpdateChoice {
        var endpoint=URLComponents()
        endpoint.scheme="https"
        endpoint.host="api.github.com"
        endpoint.path="/repos/\(repo)/releases/latest"
        endpoint.queryItems=[URLQueryItem(name:"refresh",value:UUID().uuidString)]
        let r=try await json(endpoint.url!,as:Release.self)
        guard let choice=releaseChoice(r) else { throw fail("No verified Stable DMG found") }
        return choice
    }
    static func scanLatest(channel:Channel) async throws -> UpdateScan {
        switch channel {
        case .lab: return try await scanLatest()
        case .stable: return UpdateScan(choice:try await latestStableRelease(),warnings:[])
        }
    }
    struct UpdateScan {
        let choice:OCPUpdateChoice
        let warnings:[String]
    }
    struct ChannelScan {
        let choice:OCPUpdateChoice?
        let warning:String?
    }
    static func scanChannel(_ name:String,load:() async throws -> OCPUpdateChoice) async -> ChannelScan {
        do { return ChannelScan(choice:try await load(),warning:nil) }
        catch { return ChannelScan(choice:nil,warning:name+": "+error.localizedDescription) }
    }
    static func scanNative() async -> ChannelScan {
        guard supportsARM64 else { return ChannelScan(choice:nil,warning:nil) }
        return await scanChannel("ARM64") { try await staticVerifiedARM64() }
    }
    static func scanLatest() async throws -> UpdateScan {
        async let arm = scanNative()
        async let universal = scanChannel("Universal") { try await staticVerifiedPreview() }
        let (nativeScan,universalScan) = await (arm,universal)
        let scans = [nativeScan,universalScan]
        let candidates=scans.compactMap { $0.choice }
        let warnings=scans.compactMap { $0.warning }
        guard warnings.isEmpty else { throw fail(("Cannot establish latest verified build; refusing older fallback. "+warnings.joined(separator:"; "))) }
        guard let first=normalizedCatalog(candidates).first else { throw fail("No verified DMG available") }
        return UpdateScan(choice:first,warnings:warnings)
    }
    static func latestPublishedCI() async throws -> OCPUpdateChoice {
        try await scanLatest().choice
    }
    static func latestCI() async throws -> OCPUpdateChoice? {
        let choice = try await latestPublishedCI()
        guard newerBuild(version:choice.version,build:Int(choice.build) ?? 0,source:choice.commit,
                         installedVersion:BuildInfo.version,installedBuild:BuildInfo.build,installedSource:BuildInfo.commit) else { return nil }
        return choice
    }
    static func isInstalled(_ choice:OCPUpdateChoice)->Bool {
        choice.version == BuildInfo.version && choice.build == BuildInfo.build && choice.commit == BuildInfo.commit
    }
    static func isDowngrade(_ choice:OCPUpdateChoice)->Bool {
        isNewer(BuildInfo.version,than:choice.version) ||
        (choice.version == BuildInfo.version && BuildInfo.commit != "local" && (Int(choice.build) ?? 0) < (Int(BuildInfo.build) ?? 0))
    }
    static func catalog(limit:Int = 10) async -> ([OCPUpdateChoice],[String]) {
        var result:[OCPUpdateChoice]=[],errors:[String]=[]
        if supportsARM64,let arm=try? await staticVerifiedARM64(){result.append(arm)}
        do {
            let revisions=try await json(URL(string:"https://api.github.com/repos/\(repo)/commits?sha=preview-builds&path=macos%2Flatest.json&per_page=\(max(1,min(limit,20)))")!,as:[Revision].self)
            let verified = await withTaskGroup(of: OCPUpdateChoice?.self, returning: [OCPUpdateChoice].self) { group in
                for revision in revisions where validHash(revision.sha,40) {
                    group.addTask { try? await verifiedPreview(revision.sha) }
                }
                var items:[OCPUpdateChoice]=[]
                for await item in group { if let item=item { items.append(item) } }
                return items
            }
            result.append(contentsOf:verified)
            if verified.isEmpty { errors.append("No completed verified DMG found. Check GitHub connection or rate limit.") }
        } catch {errors.append("DMG: "+error.localizedDescription)}
        if !result.contains(where: {!$0.url.path.contains("/macos-arm64/")}) {
            do {result.append(try await staticVerifiedPreview());errors=[]}
            catch {errors.append("Verified update pointer: "+error.localizedDescription)}
        }
        return (normalizedCatalog(result),errors)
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
  local native=x86_64
  if [[ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 ]]; then native=arm64; fi
  /usr/bin/lipo "$app/Contents/MacOS/OpenClipboardPro" -verify_arch "$native"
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
        if [[ "$new_dr" == "$prior_dr" ]] && /usr/bin/codesign --verify --strict -R="$new_dr" "$old" 2>/dev/null; then
          info=$(/usr/bin/codesign -dv --verbose=4 "$new" 2>&1) || return 1
          if printf '%s\n' "$info" | grep -q '^Authority=' && ! printf '%s\n' "$info" | grep -q '^Signature=adhoc$'; then
            echo 'OCP_SIGNING_IDENTITY_PRESERVED (same designated requirement)'
            return 0
          fi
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
    # For first installation or one-time migration, use a unique valid Apple
    # development/distribution identity already present in the user's Keychain.
    # Never create trust settings, access private key bytes, or modify TCC.
    identities=$(/usr/bin/security find-identity -v -p codesigning) || return 1
    local candidates="" count=0
    candidates=$(printf '%s\n' "$identities" | awk '/"(Apple Development|Developer ID Application|Apple Distribution|Mac Developer): / && $2 ~ /^[0-9A-Fa-f]+$/ && length($2)==40 {print toupper($2)}' | sort -u)
    count=$(printf '%s\n' "$candidates" | awk 'NF{n++} END{print n+0}')
    if [[ "$count" == 1 ]]; then
      identity="$candidates"
      echo "OCP_SELECTED_EXISTING_APPLE_SIGNING_IDENTITY"
    elif [[ "$count" -gt 1 ]]; then
      echo 'Multiple valid Apple signing identities. Set OCP_SIGN_IDENTITY to the fingerprint of your preferred certificate. Existing app retained.' >&2
      return 1
    else
      echo 'No valid Apple code-signing identity found. Installation stopped; no ad-hoc application will be installed.' >&2
      return 1
    fi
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
  info=$(/usr/bin/codesign -dv --verbose=4 "$new" 2>&1) || return 1
  if printf '%s\n' "$info" | grep -q '^Signature=adhoc$' || ! printf '%s\n' "$info" | grep -q '^Authority='; then
    echo 'Refusing non-certificate-signed installation.' >&2; return 1
  fi
  new_dr=$(/usr/bin/codesign -d -r- "$new" 2>&1 | sed -n 's/^designated => //p')
  [[ -n "$new_dr" ]] || return 1
  if [[ -n "$prior_dr" ]]; then
    [[ "$prior_dr" == "$new_dr" ]] || { echo 'Designated requirement changed; refusing update.' >&2; return 1; }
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
  if [[ "${OCP_REQUIRE_PERSISTENT_IDENTITY:-0}" == 1 ]]; then
    current_info=$(/usr/bin/codesign -dv --verbose=4 "$dest" 2>&1)
    if printf '%s\n' "$current_info" | grep -q '^Signature=adhoc$'; then
      echo "Update stopped: establish persistent signing identity with the Terminal installer first." >&2; exit 1
    fi
  fi
  ocp_preserve_signing "$dest" "$stage/new.app" "$stage"
  /usr/bin/hdiutil detach "$stage/mount"
  mounted=0
  /bin/rm -f "$dmg"
  [[ ! -e "$dmg" ]]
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
# Match only the executable inside this installation, owned by the current user.
ocp_target_pids() {
  local executable="$1/Contents/MacOS/OpenClipboardPro" owner
  owner=$(/usr/bin/id -u)
  /bin/ps -axww -o pid=,uid=,comm= | /usr/bin/awk -v owner="$owner" -v executable="$executable" '{
    pid=$1; uid=$2; sub(/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+/,"")
    if(uid==owner && $0==executable) print pid
  }'
}
ocp_stop_for_update() {
  local target="$1" only_pid="${2:-}" pid signal i helper_pid
  local pids
  pids=$(ocp_target_pids "$target") || return 1
  if [[ -n "$only_pid" ]]; then
    pids=$(printf '%s\n' "$pids" | /usr/bin/awk -v pid="$only_pid" '$0==pid')
  fi
  [[ -n "$pids" ]] || return 0
  # Request a normal quit through AppKit, not Apple Events (no Automation prompt).
  if [[ -z "$only_pid" ]]; then
    /usr/bin/osascript -l JavaScript - "$target" <<'JXA' >/dev/null 2>&1 &
ObjC.import('AppKit');
function run(a) {
  const apps=$.NSRunningApplication.runningApplicationsWithBundleIdentifier('com.openclipboardpro.mac');
  for(let i=0;i<Number(apps.count);i++){
    const app=apps.objectAtIndex(i);
    if(ObjC.unwrap(app.bundleURL.path)===a[0]) app.terminate;
  }
}
JXA
    helper_pid=$!
  fi
  for ((i=0;i<40;i++)); do
    local remaining
    remaining=$(ocp_target_pids "$target") || return 1
    if [[ -n "$only_pid" ]]; then remaining=$(printf '%s\n' "$remaining" | /usr/bin/awk -v pid="$only_pid" '$0==pid'); fi
    if [[ -z "$remaining" ]]; then
      if [[ -n "${helper_pid:-}" ]]; then /bin/kill "$helper_pid" 2>/dev/null || true; wait "$helper_pid" 2>/dev/null || true; fi
      return 0
    fi
    /bin/sleep .2
  done
  if [[ -n "${helper_pid:-}" ]]; then /bin/kill "$helper_pid" 2>/dev/null || true; wait "$helper_pid" 2>/dev/null || true; fi
  for signal in TERM KILL; do
    echo "Open Clipboard Pro did not quit; stopping the installed process ($signal)."
    for pid in $pids; do
      # Revalidate owner and executable immediately before signaling.
      if ocp_target_pids "$target" | /usr/bin/grep -Fxq "$pid"; then /bin/kill "-$signal" "$pid" 2>/dev/null || true; fi
    done
    for ((i=0;i<25;i++)); do
      local remaining
      remaining=$(ocp_target_pids "$target") || return 1
      if [[ -n "$only_pid" ]]; then remaining=$(printf '%s\n' "$remaining" | /usr/bin/awk -v pid="$only_pid" '$0==pid'); fi
      [[ -n "$remaining" ]] || return 0
      /bin/sleep .2
    done
  done
  return 1
}
trap cleanup EXIT
# The app already flushed its data and requested termination before handoff.
ocp_stop_for_update "$dest" "$pid"
# Do not stop an independently reopened instance.
! /usr/bin/pgrep -u "$(/usr/bin/id -u)" -x OpenClipboardPro >/dev/null
check_app "$dest"
check_app "$stage/new.app"
# Recheck identity at handoff, in case the installation changed during staging.
old_info=$(/usr/bin/codesign -dv --verbose=4 "$dest" 2>&1)
new_info=$(/usr/bin/codesign -dv --verbose=4 "$stage/new.app" 2>&1)
if printf '%s\n' "$new_info" | grep -q '^Signature=adhoc$' || ! printf '%s\n' "$new_info" | grep -q '^Authority='; then
  echo 'Refusing ad-hoc replacement; previous application retained.' >&2; exit 1
fi
if printf '%s\n' "$old_info" | grep -q '^Signature=adhoc$'; then
  echo "Existing signing identity is ad-hoc; refusing in-app replacement." >&2; exit 1
else
  old_dr=$(/usr/bin/codesign -d -r- "$dest" 2>&1 | sed -n 's/^designated => //p')
  new_dr=$(/usr/bin/codesign -d -r- "$stage/new.app" 2>&1 | sed -n 's/^designated => //p')
  [[ -n "$old_dr" && "$old_dr" == "$new_dr" ]]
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
    static func prepare(_ choice:OCPUpdateChoice, local:URL?, destination:URL, requirePersistentIdentity:Bool = true) async throws -> URL {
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
            if requirePersistentIdentity {
                var env = ProcessInfo.processInfo.environment
                env["OCP_REQUIRE_PERSISTENT_IDENTITY"] = "1"
                process.environment = env
            }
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
    @ClipboardViewState private var channel:OCPUpdater.Channel = OCPUpdater.Channel(rawValue: UserDefaults.standard.string(forKey: "ocp.update.channel") ?? "") ?? .lab
    @ClipboardViewState private var choices:[OCPUpdateChoice]=[]
    @ClipboardViewState private var selected:String=""
    @ClipboardViewState private var busy=false
    @ClipboardViewState private var loadingList=false
    @ClipboardViewState private var notice=""
    @ClipboardViewState private var scanWarning=""
    @ClipboardViewState private var lastScan:Date? = nil
    @ClipboardViewState private var pendingChoice:OCPUpdateChoice? = nil
    @ClipboardViewState private var localDMG:URL? = nil
    @ClipboardViewState private var confirm=false
    private var choice:OCPUpdateChoice?{choices.first{$0.id==selected}}
    private var locked:Bool { busy || store.updateInProgress }
    private var upToDate:Bool {
        guard !loadingList,notice.isEmpty,scanWarning.isEmpty,lastScan != nil,let newest=choices.first else{return false}
        return OCPUpdater.isInstalled(newest) || OCPUpdater.isDowngrade(newest)
    }
    private func mergeChoices(_ items:[OCPUpdateChoice], preserveExisting:Bool=true){
        let previous=choice
        choices=OCPUpdater.normalizedCatalog(items+(preserveExisting ? choices:[]))
        if let p=previous,let same=choices.first(where:{$0.version==p.version && $0.build==p.build && $0.commit==p.commit}){selected=same.id}
        else if !choices.contains(where:{$0.id==selected}){selected=choices.first?.id ?? ""}
    }
    private func switchChannel(_ next:OCPUpdater.Channel) {
        guard !locked else { return }
        channel=next
        UserDefaults.standard.set(next.rawValue,forKey:"ocp.update.channel")
        choices=[]
        selected=""
        scanWarning=""
        notice=""
        check(refreshHistory:next == .lab)
    }
    private func check(refreshHistory:Bool=true){
        guard !loadingList,!locked else { return }
        let activeChannel=channel
        loadingList=true
        notice=activeChannel == .lab ? store.local("Đang quét bản Lab mới nhất…","Scanning latest Lab build…") : store.local("Đang quét bản Stable mới nhất…","Scanning latest Stable release…")
        Task { @MainActor in
            do {
                let scan=try await OCPUpdater.scanLatest(channel:activeChannel)
                guard self.channel == activeChannel else { loadingList=false; return }
                scanWarning=scan.warnings.joined(separator:"; ")
                lastScan=Date()
                mergeChoices([scan.choice],preserveExisting:activeChannel == .lab && !refreshHistory)
                if refreshHistory || selected.isEmpty { selected=choices.first?.id ?? "" }
                notice=scanWarning.isEmpty ? "" : scanWarning
                loadingList=false
                if activeChannel == .lab && refreshHistory {
                    let (items,_)=await OCPUpdater.catalog()
                    if !locked,!loadingList,self.channel == .lab { mergeChoices(items) }
                }
            } catch {
                guard self.channel == activeChannel else { loadingList=false; return }
                scanWarning=error.localizedDescription
                lastScan=Date()
                notice=scanWarning
                loadingList=false
            }
        }
    }
    private func latest(){
        guard !locked else { return }
        let activeChannel=channel
        busy=true
        notice=activeChannel == .lab ? store.local("Đang lấy bản Lab mới nhất…","Finding latest Lab DMG…") : store.local("Đang lấy bản Stable mới nhất…","Finding latest Stable DMG…")
        Task { @MainActor in
            do {
                let scan=try await OCPUpdater.scanLatest(channel:activeChannel)
                guard self.channel == activeChannel else { busy=false; return }
                scanWarning=scan.warnings.joined(separator:"; ")
                lastScan=Date()
                let c=scan.choice
                mergeChoices([c],preserveExisting:activeChannel == .lab)
                selected=choices.first(where:{$0.version==c.version && $0.build==c.build && $0.commit==c.commit})?.id ?? c.id
                busy=false
                if activeChannel == .stable {
                    if OCPUpdater.isInstalled(c) {
                        notice=store.local("Bạn đang dùng bản Stable mới nhất.","You are already on the latest Stable release.")
                    } else {
                        selectForInstall(c,local:nil)
                    }
                } else if OCPUpdater.isInstalled(c) || OCPUpdater.isDowngrade(c) {
                    notice=scanWarning.isEmpty ? store.local("Bạn đang dùng bản mới nhất hoặc mới hơn DMG hiện có.","You are already on the latest available build or newer.") : store.local("Chưa xác minh được tất cả kênh cập nhật. Bấm làm mới để thử lại.","Not all update channels were verified. Refresh to retry.")
                } else { selectForInstall(c,local:nil) }
            } catch { scanWarning=error.localizedDescription;lastScan=Date();notice="";busy=false }
        }
    }
    private func selectForInstall(_ c:OCPUpdateChoice,local:URL?){
        guard !locked,!OCPUpdater.isInstalled(c) else { return }
        if OCPUpdater.isDowngrade(c) {
            pendingChoice=c;localDMG=local;confirm=true
        } else { install(c,local:local) }
    }
    private func install(_ c:OCPUpdateChoice,local:URL?){
        guard !locked else { return }
        guard let destination=OCPUpdater.installDestination() else{
            notice=store.local("Chỉ giữ một bản cài trong Applications hoặc ~/Applications và bảo đảm có quyền ghi.","Keep a single writable installation in Applications or ~/Applications.");return
        }
        store.updateInProgress=true
        busy=true;notice=store.local("Đang tải DMG, xác minh và giữ nguyên chữ ký…","Downloading DMG, verifying and preserving signing identity…")
        Task { @MainActor in
            var staged:URL? = nil
            let automaticBefore=store.automaticUpdates
            do {
                let stage=try await Task.detached(priority:.userInitiated){
                    try await OCPUpdater.prepare(c,local:local,destination:destination,requirePersistentIdentity:true)
                }.value
                staged=stage
                notice=store.local("Đã xác minh. Tự thoát, cài đặt và mở lại…","Verified. Quitting, installing and relaunching…")
                // An intentional downgrade must not immediately auto-upgrade.
                if OCPUpdater.isDowngrade(c) { store.automaticUpdates=false }
                store.queuePasteMode=false;store.flush();store.flushNotes();store.saveQueues()
                try OCPUpdater.handoff(stage,destination:destination)
                NSApp.terminate(nil)
            } catch {
                if let stage=staged { try? FileManager.default.removeItem(at:stage) }
                store.automaticUpdates=automaticBefore
                notice=error.localizedDescription;busy=false;store.updateInProgress=false
            }
        }
    }
    private func versionRow(_ c:OCPUpdateChoice,index:Int)->some View {
        let installed=OCPUpdater.isInstalled(c)
        return Button {
            selected=c.id
        } label: {
            HStack(spacing:9) {
                Image(systemName:selected==c.id ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected==c.id ? store.themeAccent : Color.secondary)
                VStack(alignment:.leading,spacing:3) {
                    Text("v"+c.version).font(.system(size:13,weight:.semibold))
                    Text(c.build.isEmpty ? c.label : ("Build "+c.build+" · "+c.commit)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength:4)
                if installed { Text(store.local("Đang dùng","Installed")).font(.caption).foregroundStyle(.green) }
                else if index==0 { Text(scanWarning.isEmpty ? store.local("Mới nhất","Latest") : store.local("Đã xác minh","Verified")).font(.caption).foregroundStyle(store.themeAccent) }
            }.padding(9).frame(maxWidth:.infinity,alignment:.leading)
                .background(Color.secondary.opacity(selected==c.id ? 0.18 : 0.07),in:RoundedRectangle(cornerRadius:8))
        }.buttonStyle(.plain).disabled(locked)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                VStack(alignment:.leading,spacing:3) {
                    Text(store.local("Phiên bản hiện tại","Installed version")).font(.system(size:13,weight:.semibold))
                    Text("v"+BuildInfo.version+" · build "+BuildInfo.build+(BuildInfo.commit == "local" ? " · local" : "")).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                Button { check() } label: { Image(systemName:"arrow.clockwise").font(.system(size:16)) }
                    .help(store.local("Làm mới","Refresh")).disabled(loadingList || locked)
            }
            HStack(spacing:8) {
                Button { switchChannel(.lab) } label: {
                    Label(store.local("Bản Lab mới nhất","Latest Lab"), systemImage:"flask")
                        .frame(maxWidth:.infinity)
                }.buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:channel == .lab)).disabled(locked || loadingList)
                Button { switchChannel(.stable) } label: {
                    Label(store.local("Bản Stable mới nhất","Latest Stable"), systemImage:"checkmark.seal")
                        .frame(maxWidth:.infinity)
                }.buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:channel == .stable)).disabled(locked || loadingList)
            }
            Button { latest() } label: {
                Label(upToDate
                      ? (channel == .lab ? store.local("Kiểm tra lại bản Lab","Check again for Lab") : store.local("Kiểm tra lại bản Stable","Check again for Stable"))
                      : (channel == .lab ? store.local("Cập nhật bản Lab mới nhất","Update latest Lab") : store.local("Cập nhật bản Stable mới nhất","Update latest Stable")),
                      systemImage:upToDate ? "checkmark.circle" : "arrow.down.circle.fill")
                    .frame(maxWidth:.infinity)
            }.buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:true)).controlSize(.regular).disabled(locked || loadingList)
            Toggle(store.local("Tự động cập nhật","Auto update"),isOn:$store.automaticUpdates)
            Divider()
            HStack {
                Text(store.local("Các phiên bản","Versions")).font(.headline)
                Spacer()
                if loadingList { ProgressView().controlSize(.small); Text(store.local("Đang tải…","Loading…")).font(.caption).foregroundStyle(.secondary) }
            }
            ScrollView {
                LazyVStack(spacing:6) {
                    ForEach(Array(choices.enumerated()),id:\.element.id) { i,c in versionRow(c,index:i) }
                    if choices.isEmpty && !loadingList {
                        Text(store.local("Chưa có danh sách. Bấm làm mới.","No builds. Refresh to retry.")).font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.trailing,2)
            }.frame(minHeight:80,maxHeight:.infinity).ocpSettingsScroll()
            if let c=choice {
                HStack {
                    Button(OCPUpdater.isInstalled(c) ? store.local("Đang dùng","Installed") : store.local("Cài bản đã chọn","Install selected")){selectForInstall(c,local:nil)}
                        .buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:true)).disabled(locked || OCPUpdater.isInstalled(c))
                    Spacer()
                }
            }
            if busy || store.updateInProgress { ProgressView().controlSize(.small) }
            if let last=lastScan { Text(store.local("Quét gần nhất: ","Last checked: ")+last.formatted(date:.omitted,time:.standard)).font(.caption).foregroundStyle(.secondary) }
            if !scanWarning.isEmpty { Text(store.local("Chưa quét đủ kênh: ","Incomplete update scan: ")+scanWarning).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(4) }
            if !notice.isEmpty { Text(notice).font(.caption).textSelection(.enabled).lineLimit(4) }
            if !store.autoUpdateStatus.isEmpty && notice.isEmpty { Text(store.autoUpdateStatus).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            Label(store.local("Tự mở lại · giữ chữ ký · tự dọn bộ cài","Relaunch · preserve signing · clean up installer"),systemImage:"checkmark.shield")
                .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).padding(12)
        .task {
            if !Task.isCancelled { check() }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds:30_000_000_000) } catch { break }
                if !Task.isCancelled,notice.isEmpty,!confirm { check(refreshHistory:false) }
            }
        }
        .alert(store.local("Cài phiên bản cũ hơn?","Install older version?"),isPresented:$confirm){
            Button(store.tr("Cancel"),role:.cancel){pendingChoice=nil;localDMG=nil}
            Button(store.local("Cài bản cũ","Install older build")){
                if let c=pendingChoice { let file=localDMG;pendingChoice=nil;localDMG=nil;install(c,local:file) }
            }
        }message:{Text((pendingChoice?.label ?? "")+"\n"+store.local("Bản cũ có thể không đọc được dữ liệu mới. Hãy sao lưu trước. Tự động cập nhật sẽ tắt.","Older builds may not read newer data. Back up first. Automatic updates will be disabled."))}
    }
}

// Shared permission controls in General and Privacy. Status is read from
// macOS rather than inferred from the presence of a System Settings entry.
struct OCPPermissionSettings: View {
    @ObservedObject var store: Store
    var detailed = false
    @ClipboardViewState private var lastCheck: Date? = nil
    @ClipboardViewState private var permissionStatus: [Bool]? = nil
    @ClipboardViewState private var checking = false
    private func readPermissions() {
        guard !checking else{return}
        checking=true
        DispatchQueue.global(qos:.utility).async {
            let values=[AXIsProcessTrusted(),CGPreflightPostEventAccess(),CGPreflightListenEventAccess()]
            DispatchQueue.main.async {
                if permissionStatus != values { permissionStatus=values }
                checking=false
            }
        }
    }

    private func statusRow(_ label: String, granted: Bool?) -> some View {
        HStack {
            Image(systemName: granted == nil ? "minus.circle" : (granted == true ? "checkmark.circle.fill" : "exclamationmark.circle"))
                .foregroundStyle(granted == nil ? Color.secondary : (granted == true ? Color.green : Color.orange))
            Text(label)
            Spacer(minLength: 4)
            Text(granted == nil ? store.local("Đang kiểm tra","Checking") : (granted == true ? store.local("Đã cấp","Granted") : store.local("Chưa cấp","Missing")))
                .font(.system(size:12)).foregroundStyle(granted == nil ? Color.secondary : (granted == true ? Color.green : Color.orange))
        }.font(.system(size:13))
    }
    private func check() {
        store.controller?.refreshPasteAccess()
        store.controller?.configurePasteMonitor()
        lastCheck = Date();readPermissions()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(store.local("Quyền macOS","macOS permissions"), systemImage: "checkmark.shield").font(.headline)
            Group {
                let ax = permissionStatus?[0]
                let post = permissionStatus?[1]
                let input = permissionStatus?[2]
                VStack(alignment: .leading, spacing: 5) {
                    statusRow(store.local("Trợ năng","Accessibility"), granted: ax)
                    statusRow(store.local("Gửi thao tác dán","Post paste events"), granted: post)
                    statusRow(store.local("Giám sát đầu vào","Input Monitoring"), granted: input)
                    if let checked = lastCheck {
                        HStack(spacing: 4) {
                            Text(store.local("Đã kiểm tra lúc","Checked at"))
                            Text(checked, style: .time)
                        }.font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 8) {
                Button { check() } label: {
                    Label(store.local("Kiểm tra quyền","Check permissions"), systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(OCPFlatButton(accent:store.themeAccent)).controlSize(.regular)
                Button {
                    store.controller?.requestPasteAccess(includeInput: true, explicit: true)
                    lastCheck = Date();readPermissions()
                } label: {
                    Label(store.local("Cấp quyền","Grant access"), systemImage: "lock.open")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:true)).controlSize(.regular)
            }
            if detailed {
                HStack {
                    Button(store.local("Mở Trợ năng","Open Accessibility")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
                    }
                    Button(store.local("Mở Giám sát đầu vào","Open Input Monitoring")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") { NSWorkspace.shared.open(url) }
                    }
                }
            }
            Text(store.local("Nếu còn thiếu quyền, bấm Cấp quyền để mở trang tương ứng và bật quyền cho Open Clipboard Pro. Sau đó quay lại kiểm tra.","If access is missing, Grant access opens the relevant settings pane. Enable access for Open Clipboard Pro, then check again."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { readPermissions() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in readPermissions()}
    }
}
// Avoid Form's label-column alignment for full-width cards in a narrow sheet.
struct OCPGeneralSettings: View {
    @ObservedObject var store: Store
    @ClipboardViewState private var login: Bool? = nil
    @ClipboardViewState private var customLimitMode = false
    @ClipboardViewState private var customLimitText = ""
    private static let limitPresets: [Int] = [50, 100, 250, 500, 1000, 5000, 0]
    private var limitMenuSelection: Binding<Int> {
        Binding(
            get: { (customLimitMode || !Self.limitPresets.contains(store.limit)) ? -1 : store.limit },
            set: { value in
                if value == -1 {
                    customLimitMode = true
                    customLimitText = store.limit > 0 ? String(store.limit) : "200"
                } else {
                    customLimitMode = false
                    store.limit = value
                }
            }
        )
    }
    private func applyCustomLimit() {
        let trimmed = customLimitText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value >= 1 else { return }
        let clamped = min(value, 100_000)
        store.limit = clamped
        customLimitText = String(clamped)
        customLimitMode = !Self.limitPresets.contains(clamped)
    }
    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                OCPPermissionSettings(store: store, detailed: true)
                Divider()
                HStack {
                    Text(store.tr("Language"))
                    Spacer(minLength: 8)
                    OCPFlatMenu(title:store.tr("Language"),selection:$store.language,options:Store.localeNames.map{($0.0,$0.1)},accent:store.themeAccent).frame(maxWidth:200)
                }
                HStack {
                    Text(store.tr("History limit"))
                    Spacer(minLength: 8)
                    OCPFlatMenu(title:store.tr("History limit"),selection:limitMenuSelection,options:[(50,"50"),(100,"100"),(250,"250"),(500,"500"),(1000,"1,000"),(5000,"5,000"),(0,store.tr("Unlimited")),(-1,store.local("Tùy chọn…","Custom…"))],accent:store.themeAccent).frame(maxWidth:200)
                }
                if customLimitMode || !Self.limitPresets.contains(store.limit) {
                    HStack(spacing: 8) {
                        Text(store.local("Số lượng tùy chọn","Custom count")).font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        TextField("200", text: $customLimitText).ocpField().frame(width: 90).onSubmit { applyCustomLimit() }
                        Button(store.local("Áp dụng","Apply")) { applyCustomLimit() }
                            .disabled((Int(customLimitText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) < 1)
                    }.onAppear {
                        if customLimitText.isEmpty { customLimitText = store.limit > 0 ? String(store.limit) : "200" }
                    }
                }
                Divider()
                Toggle(store.tr("Paste text without formatting"), isOn: $store.plain)
                Toggle(store.local("Bấm một lần để dán trực tiếp","Single click to paste directly"), isOn: $store.singleClickPaste)
                Text(store.singleClickPaste ?
                     store.local("Bấm một lần hoặc bấm đúp: dán trực tiếp. Giữ Command hoặc Shift để chọn nhiều mục.","Single or double click: paste directly. Hold Command or Shift to select multiple items.") :
                     store.local("Bấm một lần: sao chép. Bấm đúp: dán trực tiếp.","Click once to copy. Double-click to paste."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Divider()
                Toggle(store.tr("Launch at login"), isOn: Binding(get:{login ?? false},set:{v in
                    do {
                        if v { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                    } catch { store.status = "Login item: \(error.localizedDescription)" }
                    login = SMAppService.mainApp.status == .enabled
                })).disabled(login == nil)
                Text(store.local("Khi đăng nhập macOS, ứng dụng chạy nền và không mở cửa sổ. Mở bằng icon hoặc phím tắt.","At macOS login, the app runs in the background without opening a window. Reopen from the icon or shortcut."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Toggle(store.tr("Keep window on top"), isOn: $store.floating)
                Toggle(store.local("Hiện icon trên thanh menu","Show menu bar icon"), isOn:$store.showMenuBarIcon)
                Text(store.local("Khi ẩn icon, ứng dụng vẫn chạy; mở lại bằng phím tắt hoặc icon Dock.","When hidden, the app keeps running; reopen with the shortcut or Dock icon."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Text(store.tr("Favorites do not count against the history limit."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity).ocpSettingsScroll()
        .task {
            guard login == nil else{return}
            await Task.yield()
            guard !Task.isCancelled else{return}
            login = SMAppService.mainApp.status == .enabled
        }
    }
}
struct SettingsView: View {
    @ObservedObject var store: Store
    var onClose: () -> Void
    @ClipboardViewState private var selectedTab = "General"
    private let tabs:[(String,String)]=[
        ("General","slider.horizontal.3"),
        ("Appearance","paintpalette"),
        ("Sounds","speaker.wave.2"),
        ("Shortcuts","keyboard"),
        ("Privacy","lock.shield"),
        ("Data","externaldrive"),
        ("Updates","arrow.triangle.2.circlepath"),
        ("About","info.circle")
    ]
    private func tabTitle(_ key:String)->String {
        key=="About" ? store.local("Giới thiệu & ứng dụng","About & Apps") : key=="Updates" ? store.local("Cập nhật","Updates"):store.tr(key)
    }
    private var settingsNavigation: some View {
        ScrollView(.vertical,showsIndicators:true){
            VStack(alignment:.leading,spacing:5) {
                ForEach(tabs.indices,id:\.self){index in
                    let tab=tabs[index]
                    let active=selectedTab==tab.0
                    let title=tabTitle(tab.0)
                    Button {
                        if selectedTab != tab.0 {selectedTab=tab.0}
                    } label: {
                        HStack(spacing:10){
                            Image(systemName:tab.1).font(.system(size:15,weight:.medium)).frame(width:20)
                            Text(title).font(.system(size:13,weight:active ? .semibold:.regular))
                                .lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength:0)
                        }.padding(.horizontal,10).frame(height:38)
                        .foregroundStyle(active ? store.themeAccent:Color.primary)
                        .background(active ? store.themeAccent.opacity(0.19):Color.clear,in:RoundedRectangle(cornerRadius:8))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).help(title)
                        .accessibilityLabel(title)
                        .accessibilityAddTraits(active ? .isSelected:[])
                }
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
        }.ocpSettingsScroll().frame(width:206)
            .frame(maxHeight:.infinity,alignment:.top)
            .background(Color.primary.opacity(0.035))
    }
    private var header: some View {
        HStack {
            Image(systemName:"gearshape").font(.system(size:18,weight:.medium)).foregroundStyle(store.themeAccent)
            Text(store.tr("Settings")).font(.system(size:18,weight:.semibold))
            Spacer()
            Button(store.tr("Done")) { onClose() }.buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:true)).keyboardShortcut(.cancelAction)
        }.padding(.horizontal,18).frame(height:58)
    }
    private var selectedPage: AnyView {
        switch selectedTab {
        case "General": return AnyView(OCPGeneralSettings(store:store))
        case "Appearance": return AnyView(OCPAppearanceSettings(store:store))
        case "Sounds": return AnyView(OCPSoundSettings(store:store))
        case "Shortcuts": return AnyView(ShortcutSettings(store:store).padding(16))
        case "Privacy": return AnyView(OCPPrivacySettings(store:store))
        case "Updates": return AnyView(OCPUpdateView(store:store))
        case "About": return AnyView(OCPAboutSettings(store:store))
        default: return AnyView(OCPDataSettings(store:store))
        }
    }
    private var detail: some View {
        VStack(alignment:.leading,spacing:0){
            if selectedTab != "Appearance" {
                Text(tabTitle(selectedTab)).font(.system(size:16,weight:.semibold))
                    .padding(.horizontal,16).padding(.top,16).padding(.bottom,4)
            }
            selectedPage.id(selectedTab).frame(maxWidth:.infinity,maxHeight:.infinity)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    private var footer: some View {
        Text("Open Clipboard Pro " + BuildInfo.label + " • Native macOS")
            .font(.system(size:11)).foregroundStyle(.secondary)
            .padding(.horizontal,18).frame(height:28)
    }
    private var layout: some View {
        VStack(alignment:.leading,spacing:0) {
            header
            Divider()
            HStack(spacing:0) {
                settingsNavigation
                Divider()
                detail
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            Divider()
            footer
        }.frame(width:760,height:500,alignment:.topLeading)
    }
    var body: some View {
        let palette = store.appearancePalette(light:NSApp.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua)
        return layout.font(.system(size:13)).controlSize(.regular)
            .background(palette.canvas).preferredColorScheme(OCPTheme.scheme(store.theme))
            .tint(store.themeAccent)
            .ocpControls(store.themeAccent)
            .transaction { transaction in
                transaction.animation=nil
                transaction.disablesAnimations=true
            }
    }
}


private struct OCPAboutSettings: View {
    @ObservedObject var store: Store
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Text("Open Clipboard Pro").font(.headline)
                Text("Trisanghy · MIT · " + BuildInfo.label).foregroundStyle(.secondary)
                Text("Swift · SwiftUI · AppKit · C++ · Win32").font(.caption).foregroundStyle(.secondary)
                Link(store.local("Giấy phép","License"),destination:URL(string:"https://github.com/trisanghy/open-clipboard-pro/blob/main/LICENSE")!)
                Divider()
                TrisanghyEcosystemCredits(vietnamese:store.local("vi","en") == "vi")
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}
private struct OCPApplicationColorEditor: View {
    let store:Store
    let onSave:([Double])->Void
    let onCancel:()->Void
    @ClipboardViewState private var hue:Double
    @ClipboardViewState private var saturation:Double
    @ClipboardViewState private var brightness:Double
    init(store:Store,initial:Color,onSave:@escaping([Double])->Void,onCancel:@escaping()->Void){
        self.store=store
        self.onSave=onSave
        self.onCancel=onCancel
        let c=NSColor(initial).usingColorSpace(.deviceRGB) ?? NSColor.systemPurple.usingColorSpace(.deviceRGB)!
        _hue=ClipboardViewState(wrappedValue:Double(c.hueComponent))
        _saturation=ClipboardViewState(wrappedValue:Double(c.saturationComponent))
        _brightness=ClipboardViewState(wrappedValue:Double(c.brightnessComponent))
    }
    private var draft:Color {Color(hue:hue,saturation:saturation,brightness:brightness)}
    private func pick(_ point:CGPoint,size:CGSize) {
        let radius=Double(min(size.width,size.height)/2)
        guard radius>0 else{return}
        let dx=Double(point.x-size.width/2),dy=Double(point.y-size.height/2)
        let angle=atan2(dy,dx)/(2*Double.pi)
        hue=angle<0 ? angle+1:angle
        saturation=min(1,hypot(dx,dy)/radius)
    }
    private func save(){
        let color=NSColor(hue:CGFloat(hue),saturation:CGFloat(saturation),brightness:CGFloat(brightness),alpha:1)
        guard let rgb=color.usingColorSpace(.sRGB) else{return}
        onSave([Double(rgb.redComponent),Double(rgb.greenComponent),Double(rgb.blueComponent)].map{min(1,max(0,$0))})
    }
    private var wheel:some View {
        GeometryReader{geo in
            let radius=Double(min(geo.size.width,geo.size.height)/2)
            ZStack{
                Circle().fill(AngularGradient(gradient:Gradient(colors:[.red,.yellow,.green,.cyan,.blue,Color(red:1,green:0,blue:1),.red]),center:.center,startAngle:.degrees(0),endAngle:.degrees(360)))
                Circle().fill(RadialGradient(gradient:Gradient(colors:[.white,.white.opacity(0)]),center:.center,startRadius:0,endRadius:CGFloat(radius)))
                Circle().fill(Color.black.opacity(1-brightness))
                Circle().strokeBorder(Color.white,lineWidth:2).frame(width:12,height:12)
                    .shadow(color:.black.opacity(0.6),radius:1)
                    .position(x:geo.size.width/2+CGFloat(cos(hue*2*Double.pi)*saturation*radius),
                              y:geo.size.height/2+CGFloat(sin(hue*2*Double.pi)*saturation*radius))
            }.contentShape(Circle())
                .gesture(DragGesture(minimumDistance:0).onChanged{pick($0.location,size:geo.size)})
        }.frame(width:132,height:132)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:16){
                wheel
                VStack(alignment:.leading,spacing:9){
                    RoundedRectangle(cornerRadius:8).fill(draft).frame(height:32)
                    Slider(value:$brightness,in:0...1)
                    Text(store.local("Độ sáng","Brightness")).font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity)
            }
            HStack{
                Spacer()
                Button(action:onCancel){Text(store.local("Hủy","Cancel"))}
                Button(action:save){Text(store.local("Lưu","Save"))}
                    .buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:true))
            }
        }.padding(12).background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:10))
    }
}
private struct OCPAppearanceSettings: View {
    @ObservedObject var store: Store
    @ClipboardViewState private var colorEditor:String? = nil
    private let accentNames=["Theme","Blue","Teal","Green","Orange","Pink","Gray"]
    private let accentHex:[String:UInt32]=["Blue":0x6599E5,"Teal":0x60B4AE,"Green":0x7EB981,"Orange":0xDEA367,"Pink":0xD187AB,"Gray":0x969BA5]
    private var extraThemes:[String]{OCPTheme.names.filter{!["Light","Dark","System","AMOLED"].contains($0)}}
    private func swatch(_ color:Color,active:Bool,label:String,action:@escaping()->Void)->some View {
        Button(action:action){
            Circle().fill(color).frame(width:16,height:16)
                .overlay{if active {Image(systemName:"checkmark").font(.system(size:9,weight:.bold)).foregroundStyle(Color.black.opacity(0.8))}}
                .padding(3).background(active ? color.opacity(0.20):Color.clear,in:Circle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
            .accessibilityAddTraits(active ? .isSelected:[])
    }
    private func accentDot(_ name:String)->some View{
        let color=name=="Theme" ? store.appearancePalette(light:OCPTheme.systemIsLight()).accent : OCPTheme.color(accentHex[name] ?? 0xBA9CFF)
        return swatch(color,active:store.accentName==name,label:store.tr(name)){
            store.accentName=name;colorEditor=nil
        }
    }
    private func paletteDot(_ name:String)->some View{
        let p=OCPTheme.palette(name)
        return swatch(p.accent,active:store.theme==name,label:store.tr(name)){
            store.theme=name;colorEditor=nil
        }
    }
    private func customDot(_ target:String)->some View{
        let active=target=="accent" ? store.accentName=="Custom":store.theme=="Custom"
        let color=target=="accent" ? store.themeAccent:store.appearancePalette().accent
        return Button{colorEditor=colorEditor==target ? nil:target}label:{
            Circle().fill(active ? color:Color.primary.opacity(0.08)).frame(width:16,height:16)
                .overlay(Image(systemName:"plus").font(.system(size:10,weight:.medium)).foregroundStyle(active ? Color.black:Color.secondary))
                .padding(3).background(active ? color.opacity(0.20):Color.clear,in:Circle())
        }.buttonStyle(.plain).help(store.local("Màu tùy chọn","Custom color"))
            .accessibilityLabel(store.local("Màu tùy chọn","Custom color"))
            .accessibilityAddTraits(active ? .isSelected:[])
    }
    private func editor(_ target:String)->some View{
        OCPApplicationColorEditor(store:store,initial:target=="accent" ? store.themeAccent:store.appearancePalette().accent,onSave:{rgb in
            if target=="accent" {store.applyCustomAccent(rgb)} else {store.applyCustomTheme(rgb)}
            colorEditor=nil
        },onCancel:{colorEditor=nil}).id(target)
    }
    private var appearanceCard:some View{
        VStack(alignment:.leading,spacing:18){
            HStack(spacing:9){
                Image(systemName:"paintpalette").font(.system(size:19))
                VStack(alignment:.leading,spacing:4){
                    Text(store.local("Giao diện","Appearance")).font(.system(size:20,weight:.semibold))
                    Text(store.local("Cá nhân hóa không gian làm việc","Personalize your workspace")).font(.system(size:12)).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                Button{store.theme="System";store.accentName="Theme";colorEditor=nil}label:{
                    Label(store.local("Đặt lại","Reset"),systemImage:"arrow.counterclockwise")
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Divider().opacity(0.45)
            Text(store.local("Chế độ hiển thị","Display mode")).font(.system(size:16,weight:.semibold))
            OCPThemeGrid(store:store,names:["Light","Dark","System","AMOLED"])
            Divider().opacity(0.45)
            VStack(alignment:.leading,spacing:8){
                Text(store.local("Màu nhấn","Accent color")).font(.system(size:16,weight:.semibold))
                HStack(spacing:4){
                    ForEach(accentNames,id:\.self){name in accentDot(name)}
                    customDot("accent")
                }
                if colorEditor=="accent" {editor("accent")}
            }
            VStack(alignment:.leading,spacing:8){
                Text(store.local("Màu ứng dụng","Application color")).font(.system(size:16,weight:.semibold))
                HStack(spacing:4){
                    ForEach(extraThemes,id:\.self){name in paletteDot(name)}
                    customDot("application")
                }
                if colorEditor=="application" {editor("application")}
            }
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(store.appearancePalette(light:OCPTheme.systemIsLight()).canvas,in:RoundedRectangle(cornerRadius:16))
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14){
                appearanceCard
                VStack(alignment:.leading,spacing:10){
                    Text(store.local("Hình nền cá nhân","Personal wallpaper")).font(.headline)
                    HStack {Button(store.local("Chọn ảnh…","Choose image…")){store.chooseWallpaper()};Button(store.local("Xóa ảnh","Remove image")){store.removeWallpaper()}.disabled(store.wallpaperImage==nil)}
                    ResponsiveSettingSlider(value:$store.wallpaperOpacity,in:0...0.65,step:0.05){v in store.local("Độ hiện hình nền: ","Wallpaper visibility: ")+String(Int((v*100).rounded()))+"%"}
                    if let image=store.wallpaperImage{Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:100)}
                    Divider()
                    ResponsiveSettingSlider(value:$store.fontSize,in:11...20,step:1){v in store.local("Cỡ chữ: ","Text size: ")+String(Int(v))}
                    ResponsiveSettingSlider(value:$store.rowSize,in:52...110,step:2){v in store.tr("Row height")+": "+String(Int(v))}
                    ResponsiveSettingSlider(value:$store.opacity,in:0.6...1,step:0.05){v in store.tr("Window opacity")+": "+String(Int((v*100).rounded()))+"%"}
                }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
        }.ocpSettingsScroll()
    }
}
private struct OCPSoundSettings: View {
    @ObservedObject var store: Store
    var body: some View {
        ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Toggle(store.tr("Enable sounds"),isOn:$store.soundEnabled)
                    HStack { Text(store.tr("Sound theme")); OCPFlatMenu(title:store.tr("Sound theme"),selection:$store.soundTheme,options:ClipboardSound.themes.map{($0,store.tr($0))},accent:store.themeAccent) }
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
            }.ocpSettingsScroll()
    }
}
private struct OCPDataSettings: View {
    @ObservedObject var store: Store
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 12) { LANPairView(store:store); Divider(); Text(store.tr("Backup & optional folder sync")).font(.headline); HStack { Button(store.tr("Export backup")) { store.exportArchive() }; Button(store.tr("Import backup")) { store.importArchive() } }; Divider(); Text(store.tr("Select a folder in iCloud Drive or another trusted file-sync service on each Mac. Favorites only by default. No automatic upload without choosing a folder.")).font(.caption); Text(store.syncPath.isEmpty ? store.tr("Sync disabled") : store.syncPath).font(.caption).textSelection(.enabled); Toggle(store.tr("Sync entire history (including potentially sensitive contents)"), isOn: $store.syncAll); HStack { Button(store.tr("Choose folder…")) { store.chooseSync() }; Button(store.tr("Sync now")) { store.sync(force:true) }.disabled(store.syncPath.isEmpty); Button(store.tr("Disable")) { store.syncPath = "" }.disabled(store.syncPath.isEmpty) }; }.frame(maxWidth: .infinity, alignment: .leading).padding(16) }.ocpSettingsScroll()
    }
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
                TextField("5",text:$limitText).ocpField().frame(width:110).onSubmit{saveLimit()}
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
            if !store.livePaired && [0,3,10].contains(state) { HStack { TextField(tr("IP nội bộ của máy kia","Peer local IP"),text:$ip).ocpField();Button(tr("Kết nối","Connect")){start(false)}.disabled(ip.isEmpty) } }
            if state==1 {Text(tr("Đang chờ máy kia quét và chọn thiết bị. Còn \(info) lượt kết nối.","Waiting for peer to scan and connect. \(info) connection attempts left."))}
            if state==2 {ProgressView(tr("Đang quét…","Scanning…"))}
            if state==4 || state==8 {ProgressView(tr("Đang kết nối / trao đổi…","Connecting / exchanging…"))}
            if state==5 || state==7 {Text(code).font(.system(size:32,weight:.semibold,design:.monospaced)).textSelection(.disabled);Text(tr("Nhập mã này trên máy kia. Chỉ chấp nhận thiết bị bạn đang thao tác.","Enter this code on the other device. Only approve the device you are operating."))}
            if state==6 {HStack {TextField(tr("Mã 6 số","6-digit code"),text:$entered).ocpField().onChange(of:entered){entered=String($0.filter{$0.isASCII && $0.isNumber}.prefix(6))};Button(tr("Xác nhận mã","Confirm code")){_ = entered.withCString { ocp_lan_submit($0) };entered=""}.disabled(entered.count != 6)};if !info.isEmpty {Text(tr("Sai mã. Còn \(info) lần.","Wrong code. \(info) attempts left.")).foregroundStyle(.orange)}}
            if state==7 {Button(tr("Đồng ý trao đổi mục yêu thích","Approve favorite exchange")){_=ocp_lan_approve()}.buttonStyle(OCPFlatButton(accent:store.themeAccent,primary:true))}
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
    let scrollFixture=NSScrollView(frame:NSRect(x:0,y:0,width:200,height:100))
    scrollFixture.scrollerStyle = .legacy
    scrollFixture.borderType = .bezelBorder
    scrollFixture.hasVerticalScroller=true
    scrollFixture.hasHorizontalScroller=true
    scrollFixture.documentView=NSView(frame:NSRect(x:0,y:0,width:400,height:400))
    OCPNativeScrollChrome.strip(in:scrollFixture)
    try verify(scrollFixture.borderType == .noBorder && scrollFixture.scrollerStyle == .overlay && scrollFixture.hasVerticalScroller && scrollFixture.hasHorizontalScroller && !scrollFixture.drawsBackground && !scrollFixture.contentView.drawsBackground,"borderless overlay scrollers preserve both enabled axes")
    try verify(scrollFixture.verticalScroller?.controlSize == .small && scrollFixture.horizontalScroller?.controlSize == .small,"small native scroll thumbs")
    scrollFixture.hasHorizontalScroller=false
    OCPNativeScrollChrome.strip(in:scrollFixture)
    try verify(scrollFixture.hasVerticalScroller && !scrollFixture.hasHorizontalScroller,"overlay styling does not add unwanted scroll axes")
    scrollFixture.contentView.scroll(to:NSPoint(x:0,y:50))
    try verify(scrollFixture.contentView.bounds.origin.y > 0,"settings borderless scroll remains functional")
    let phonePlain=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.string.rawValue:Data("phone".utf8)])],app:"Test",bundle:"")
    let phoneRich=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.string.rawValue:Data("rich".utf8),NSPasteboard.PasteboardType.rtf.rawValue:Data("{\\rtf1 rich}".utf8)])],app:"Test",bundle:"")
    let phoneCustom=Clip(items:[Payload(formats:["com.example.custom":Data([0,1,255])])],app:"Test",bundle:"")
    try verify(ocpPhoneSelectionSelfTest(),"phone selection of 5000 items, filtered scope and retained selections")
    let wire=Data("3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n".utf8)
    if case .complete(let decoded,let consumed)=OCPHTTPBody.chunked(wire,limit:5){try verify(decoded==Data("abcde".utf8) && consumed==wire.count,"phone HTTP chunked data")}else{throw CocoaError(.fileReadCorruptFile)}
    if case .incomplete=OCPHTTPBody.chunked(Data(wire.dropLast()),limit:5){}else{throw CocoaError(.fileReadCorruptFile)}
    if case .tooLarge=OCPHTTPBody.chunked(wire,limit:4){}else{throw CocoaError(.fileReadCorruptFile)}
    if case .invalid=OCPHTTPBody.chunked(Data("2\r\nabXX0\r\n\r\n".utf8),limit:5){}else{throw CocoaError(.fileReadCorruptFile)}
    try verify(ocpPhoneTunnelSelfTest(),"phone HTTPS probe validates session, status and URL")
    try verify(OCPPhoneTransfer.eligible(phoneRich) && OCPPhoneTransfer.eligible(phoneCustom) && OCPPhoneTransfer.editable(phonePlain) && !OCPPhoneTransfer.editable(phoneRich),"phone multi-format scope and safe editing")
    let previewImage=NSImage(size:NSSize(width:1000,height:800),flipped:false){ rect in NSColor.systemBlue.setFill();NSBezierPath(rect:rect).fill();return true }
    let previewBytes=previewImage.tiffRepresentation!
    let previewClip=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.tiff.rawValue:previewBytes])],app:"Test",bundle:"")
    let previewAsset=OCPPhoneTransfer.snapshot(previewClip).assets.first!
    let previewPNG=OCPPhoneTransfer.thumbnail(previewAsset)
    try verify(previewAsset.mediaKind=="image" && previewPNG?.prefix(8)==Data([137,80,78,71,13,10,26,10]),"phone automatic image thumbnail raster")
    let fileThumbnailFixture=root.appendingPathComponent("received-thumbnail.png")
    try previewPNG!.write(to:fileThumbnailFixture)
    let receivedPreview=OCPFilePreviewCache.raster(fileThumbnailFixture)
    try verify(receivedPreview != nil && (receivedPreview?.size.width ?? 0)<=128 && (receivedPreview?.size.height ?? 0)<=128,"received file bounded raster thumbnail")
    let receivedClip=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.fileURL.rawValue:Data(fileThumbnailFixture.absoluteString.utf8)])],app:"Open Clipboard Phone",bundle:"")
    try verify(receivedClip.kind=="Files" && receivedClip.files.first==fileThumbnailFixture,"thumbnail preserves file payload")
    try FileManager.default.removeItem(at:fileThumbnailFixture)
    try verify(OCPFilePreviewCache.raster(fileThumbnailFixture)==nil,"missing received file thumbnail fallback")
    let videoFixture=root.appendingPathComponent("video.mp4")
    try Data([0]).write(to:videoFixture)
    let videoClip=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.fileURL.rawValue:Data(videoFixture.absoluteString.utf8)])],app:"Test",bundle:"")
    let videoAsset=OCPPhoneTransfer.snapshot(videoClip).assets.first!
    try verify(videoAsset.mediaKind=="video" && videoAsset.preview && OCPPhoneTransfer.thumbnail(videoAsset)==nil,"phone video thumbnail classification and corrupt media fallback")
    try verify(OCPPhoneTransfer.snapshot(phoneCustom).assets.first?.data==Data([0,1,255]),"phone raw format byte preservation")
    try verify(Controller.historyLevel(floating:false) == .normal && Controller.historyLevel(floating:true) == .floating,"history floating level")
    let historyFrame=NSRect(x:100,y:100,width:300,height:300)
    let auxiliaryFrame=NSRect(x:500,y:100,width:200,height:200)
    try verify(Controller.shouldDismissHistoryOnOutsideClick(visible:true,blocked:false,point:NSPoint(x:10,y:10),protectedFrames:[historyFrame,auxiliaryFrame]),"outside click dismisses floating history")
    try verify(!Controller.shouldDismissHistoryOnOutsideClick(visible:true,blocked:false,point:NSPoint(x:150,y:150),protectedFrames:[historyFrame,auxiliaryFrame]),"history click stays open")
    try verify(!Controller.shouldDismissHistoryOnOutsideClick(visible:true,blocked:false,point:NSPoint(x:550,y:150),protectedFrames:[historyFrame,auxiliaryFrame]),"auxiliary click stays open")
    try verify(!Controller.shouldDismissHistoryOnOutsideClick(visible:true,blocked:true,point:NSPoint(x:10,y:10),protectedFrames:[]),"modal and context menu protect history")
    try verify(!Controller.shouldDismissHistoryOnOutsideClick(visible:false,blocked:false,point:NSPoint(x:10,y:10),protectedFrames:[]),"hidden history stays hidden")
    try verify(!Controller.shouldDismissHistoryOnOutsideClick(visible:true,blocked:false,point:NSPoint(x:250,y:350),protectedFrames:[historyFrame]),"click within history upper edge stays open")
    try verify(Controller.historySpaceBehavior(floating:false) == Controller.clipboardSpaceBehavior && Controller.historySpaceBehavior(floating:true) == Controller.clipboardSpaceBehavior,"stable fullscreen Space membership regardless of floating preference")
    try verify([Controller.historyWindowStyle,Controller.auxiliaryWindowStyle,Controller.noteWindowStyle].allSatisfy{$0.contains(.nonactivatingPanel)},"all OCP panel classes use nonactivating style at creation")
    let phoneFile=root.appendingPathComponent("fixture.bin")
    try Data([1,2,3]).write(to:phoneFile)
    let phoneFileClip=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.fileURL.rawValue:Data(phoneFile.absoluteString.utf8)])],app:"Test",bundle:"")
    let fileAsset=OCPPhoneTransfer.snapshot(phoneFileClip).assets.first
    let originalHandle=fileAsset?.file?.openHandle()
    let originalBytes=try originalHandle?.read(upToCount:3)
    try originalHandle?.close()
    try verify(originalBytes==Data([1,2,3]),"phone original file bytes via disk")
    let largeFile=root.appendingPathComponent("large-transfer.bin")
    _=FileManager.default.createFile(atPath:largeFile.path,contents:nil)
    let largeHandle=try FileHandle(forWritingTo:largeFile)
    try largeHandle.truncate(atOffset:128*1024*1024)
    try largeHandle.close()
    let largeClip=Clip(items:[Payload(formats:[NSPasteboard.PasteboardType.fileURL.rawValue:Data(largeFile.absoluteString.utf8)])],app:"Test",bundle:"")
    let large=OCPPhoneTransfer.snapshot(largeClip).assets.first
    try verify(large?.size==128*1024*1024 && large?.data==nil,"phone snapshot exceeds former 50 MB file and 96 MB session caps without loading RAM")
    let chunk=Data(repeating:0x5a,count:OCPPhoneTransfer.chunkSize)
    let upload=try OCPPhoneUpload(name:"large.bin",size:Int64(chunk.count*5),root:root)
    var invalidOffsetRejected=false
    do{try upload.append(chunk,offset:1)}catch{invalidOffsetRejected=true}
    try verify(invalidOffsetRejected && upload.received==0,"phone upload rejects out of order chunks")
    for i in 0..<5{try upload.append(chunk,offset:Int64(i*chunk.count))}
    try verify(upload.acknowledges(chunk,offset:Int64(4*chunk.count)) && !upload.acknowledges(Data(repeating:0,count:chunk.count),offset:Int64(4*chunk.count)),"phone retry only acknowledges identical committed bytes")
    try upload.finish()
    try verify(upload.received==Int64(chunk.count*5),"phone upload accepts the raised bounded chunk size")
    let stagedHandle=try FileHandle(forReadingFrom:upload.file)
    let firstChunk=try stagedHandle.read(upToCount:chunk.count)
    try stagedHandle.close()
    try verify(firstChunk==chunk,"phone staged bytes preserved")
    // Exercise the exact mobile regression boundaries with varying bytes and a short tail.
    let mobileBytes=Data((0..<(1536*1024+17)).map{UInt8(truncatingIfNeeded:$0 ^ ($0>>8))})
    let mobileUpload=try OCPPhoneUpload(name:"mobile.mov",size:Int64(mobileBytes.count),root:root)
    var mobileOffset=0
    while mobileOffset<mobileBytes.count {
        let end=min(mobileOffset+256*1024,mobileBytes.count),part=mobileBytes.subdata(in:mobileOffset..<end)
        try mobileUpload.append(part,offset:Int64(mobileOffset))
        try verify(mobileUpload.acknowledges(part,offset:Int64(mobileOffset)),"exact mobile chunk acknowledgement")
        mobileOffset=end
    }
    try mobileUpload.finish()
    let receivedMobile=try Data(contentsOf:mobileUpload.file)
    try verify(receivedMobile==mobileBytes,"mobile upload crosses 512 KiB and 1 MiB with exact bytes")
    let emptyMobile=try OCPPhoneUpload(name:"empty.txt",size:0,root:root)
    try emptyMobile.finish()
    try verify(emptyMobile.received==0,"empty phone upload")
    let symlink=root.appendingPathComponent("phone-link")
    try FileManager.default.createSymbolicLink(at:symlink,withDestinationURL:phoneFile)
    try verify(OCPPhoneTransfer.FileAsset.capture(symlink)==nil && OCPPhoneTransfer.FileAsset.capture(root)==nil,"phone refuses symlinks and directories")
    let testKey = Data(repeating: 0, count: 32)
    let testPacket = Data([79,67,80,49,0,0,0,0,0,0,0,0,0,0,0,0,150,167,41,61,35,96,75,110,100,78,173,211,90,243,242,24,182,107,31,91,253,244,158,143,1,177,68,33,137,67,192,71])
    let testPlain = try PortableSync.open(testPacket, key:testKey)
    try verify(String(data:testPlain, encoding:.utf16LittleEndian) == "Xin chào", "portable AES known answer")
    let encoded = try PortableSync.encode(["Xin chào","hello"])
    let decoded = try PortableSync.decode(PortableSync.open(PortableSync.seal(encoded,key:testKey),key:testKey))
    try verify(decoded == ["Xin chào","hello"], "portable round trip")
    var tampered = testPacket; tampered[tampered.count-1] ^= 1
    try verify((try? PortableSync.open(tampered,key:testKey)) == nil, "portable tamper rejection")
    let store = Store(directory: root)
    defer { store.timer?.invalidate(); store.syncTimer?.invalidate() }
    let priorLimit=store.limit
    store.limit=1;store.phoneSharingActive=true
    let phoneID=store.addPhoneText("Ako regression")
    let samePhoneID=store.addPhoneText("Ako regression")
    let otherPhoneID=store.addPhoneText("Second phone import")
    try verify(phoneID != nil && phoneID==samePhoneID && otherPhoneID != nil && store.clips.count==2,"phone duplicate text succeeds and shared items survive history pruning")
    let stagedPhoneFile=root.appendingPathComponent("phone-import-regression.bin")
    try Data([1,2,3]).write(to:stagedPhoneFile)
    let phoneImportID=store.addPhoneFile("phone-import.bin",staged:stagedPhoneFile)
    try verify(phoneImportID != nil && store.clips.count==3 && store.phoneSharedIDs.count==3,"phone file import survives history limit")
    store.phoneSharingActive=false;store.phoneSharedIDs.removeAll();store.clips=[];store.rebuildIndex();store.limit=priorLimit;store.save();store.flush()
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
    precondition(OCPUpdater.isNewer("0.2.10", than: "0.2.9") && !OCPUpdater.isNewer("0.2.9", than: "0.2.9") && !OCPUpdater.isNewer("0.2.8", than: "0.2.9") && !OCPUpdater.isNewer("invalid", than: "0.2.9"))
    precondition(Set(OCPTheme.names).count == 20 && OCPTheme.scheme("System") == nil && OCPTheme.scheme("Ivory") == .light && OCPTheme.scheme("UE Violet") == .dark)
    try verify(OCPUpdater.newerBuild(version:"0.2.70",build:163,source:"694740b",installedVersion:"0.2.70",installedBuild:"65",installedSource:"local"), "local install can update to verified CI")
    try verify(OCPUpdater.newerBuild(version:"0.2.70",build:163,source:"694740b",installedVersion:"0.2.70",installedBuild:"999",installedSource:"local"), "local and CI build counters are independent")
    try verify(!OCPUpdater.newerBuild(version:"0.2.69",build:164,source:"694740b",installedVersion:"0.2.70",installedBuild:"65",installedSource:"local"), "local newer semantic version cannot auto downgrade")
    try verify(OCPUpdater.newerBuild(version:"0.2.10",build:74,source:"abcdef0123",installedVersion:"0.2.10",installedBuild:"73",installedSource:"1111111"), "new CI build on same version")
    try verify(!OCPUpdater.newerBuild(version:"0.2.10",build:74,source:"abcdef0123",installedVersion:"0.2.10",installedBuild:"74",installedSource:"abcdef0"), "skip installed CI source")
    try verify(!OCPUpdater.newerBuild(version:"0.2.9",build:99,source:"abcdef0123",installedVersion:"0.2.10",installedBuild:"74",installedSource:"1111111"), "reject version downgrade")
    try verify(OCPUpdater.newerBuild(version:"0.2.19",build:83,source:"abcdef0123",installedVersion:"0.2.19",installedBuild:"82",installedSource:"abcdef0"), "new build number even at same source")
    let catalogNative=OCPUpdateChoice(id:"native",label:"native",version:"0.2.62",build:"149",commit:"3ae8448",digest:"a",url:URL(string:"https://example.com/macos-arm64/app.dmg")!)
    let catalogUniversal=OCPUpdateChoice(id:"universal",label:"universal",version:"0.2.62",build:"149",commit:"3ae8448",digest:"b",url:URL(string:"https://example.com/macos/app.dmg")!)
    let catalogNewer=OCPUpdateChoice(id:"newer",label:"newer",version:"0.2.62",build:"150",commit:"3ae8448",digest:"c",url:URL(string:"https://example.com/macos/app.dmg")!)
    let catalogOlder=OCPUpdateChoice(id:"older",label:"older",version:"0.2.61",build:"147",commit:"50b882a",digest:"d",url:URL(string:"https://example.com/macos/app.dmg")!)
    try verify(OCPUpdater.normalizedCatalog([catalogUniversal,catalogOlder,catalogNative,catalogNewer]).map(\.id)==["newer","native","older"], "deduplicate build identities, prefer native on ties, retain distinct builds")
    try verify(OCPUpdater.normalizedCatalog([catalogNative,catalogUniversal]).map(\.id)==["native"], "catalog merge never duplicates installed build")
    let updatePreview=OCPUpdater.Preview(version:"0.2.7",sha256:String(repeating:"a",count:64),source_sha:String(repeating:"b",count:40),build:60)
    let pinned=OCPUpdater.previewChoice(updatePreview,revision:String(repeating:"c",count:40))
    try verify(pinned?.build=="60" && pinned?.url.absoluteString.contains(String(repeating:"c",count:40))==true, "updater immutable preview selection")
    try verify(OCPUpdater.previewChoice(updatePreview,revision:"preview-builds")==nil, "updater refuses mutable preview reference")
    var armPreview=updatePreview
    armPreview.architecture="arm64"
    if OCPUpdater.supportsARM64 {
        try verify(OCPUpdater.arm64Choice(armPreview,revision:String(repeating:"c",count:40))?.url.lastPathComponent=="OpenClipboardPro-arm64.dmg","Apple Silicon selects native DMG")
    } else {
        try verify(OCPUpdater.arm64Choice(armPreview,revision:String(repeating:"c",count:40))==nil,"Intel rejects ARM64 update")
    }
    try verify(OCPUpdater.pointerURL("ocp-arm64").path.hasSuffix("/updates/ocp-arm64/verified-update.json"),"native verified pointer path")
    try verify(OCPUpdater.arm64Choice(updatePreview,revision:String(repeating:"c",count:40))==nil,"ARM64 channel rejects missing architecture")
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
    try verify(Controller.clipboardSpaceBehavior.contains(.canJoinAllSpaces) && Controller.clipboardSpaceBehavior.contains(.fullScreenAuxiliary) && !Controller.clipboardSpaceBehavior.contains(.moveToActiveSpace), "clipboard presentation joins active fullscreen Space")
    try verify(OCPAdaptiveToolbar.columns(396) == 4 && OCPAdaptiveToolbar.columns(777) == 4 && OCPAdaptiveToolbar.columns(778) == 8 && OCPAdaptiveToolbar.columns(800) == 8, "adaptive toolbar column breakpoints")
    try verify(OCPAdaptiveToolbar.cellWidth(396) == 94 && OCPAdaptiveToolbar.cellWidth(496) == 112 && OCPAdaptiveToolbar.height(396) == 86 && OCPAdaptiveToolbar.height(778) == 40, "adaptive toolbar equal widths and row heights")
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
