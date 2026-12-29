import AppKit
import SwiftUI
import Network
import CoreImage
import CryptoKit
import Security
import Darwin
import Combine
import UniformTypeIdentifiers
import ImageIO
import AVFoundation

extension Notification.Name {
    static let ocpOpenPhoneManager = Notification.Name("ocpOpenPhoneManager")
}

// Names and icons, not raw bundle identifiers. Existing exclusions are preserved.
private struct OCPExcludedApp: Identifiable {
    let id:String
    let name:String
    let url:URL?
}
private final class OCPPrivacyModel: ObservableObject {
    @Published var search=""
    @Published var apps:[OCPExcludedApp]=[]
    @Published private(set) var loading=false
    private static var cached:[OCPExcludedApp]=[]
    private static var cachedAt=Date.distantPast
    func reload(_ store:Store,force:Bool=false) {
        guard !loading else{return}
        // Capture only plain metadata on the main thread; filesystem and bundle
        // enumeration run outside SwiftUI's layout/render cycle.
        var known:[String:OCPExcludedApp]=[:]
        for app in NSWorkspace.shared.runningApplications {
            if let id=app.bundleIdentifier,let name=app.localizedName,app.activationPolicy == .regular {
                known[id]=OCPExcludedApp(id:id,name:name,url:app.bundleURL)
            }
        }
        for clip in store.clips where !clip.bundle.isEmpty && known[clip.bundle]==nil {
            known[clip.bundle]=OCPExcludedApp(id:clip.bundle,name:clip.app,url:nil)
        }
        for id in Self.ids(store) where known[id]==nil {
            known[id]=OCPExcludedApp(id:id,name:id.split(separator:".").last.map(String.init) ?? id,url:nil)
        }
        let seed=known
        func merged(_ installed:[OCPExcludedApp])->[OCPExcludedApp]{
            var map=Dictionary(uniqueKeysWithValues:installed.map{($0.id,$0)})
            for (id,app) in seed where map[id]==nil || app.url != nil {map[id]=app}
            return map.values.sorted{$0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending}
        }
        if !force,Date().timeIntervalSince(Self.cachedAt)<120 {
            apps=merged(Self.cached);return
        }
        apps=merged(Self.cached)
        loading=true
        DispatchQueue.global(qos:.utility).async{[weak self] in
            var map:[String:OCPExcludedApp]=[:]
            let fm=FileManager.default
            let folders=["/Applications","/Applications/Utilities","/System/Applications","/System/Applications/Utilities",fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
            for folder in folders{
                for url in (try? fm.contentsOfDirectory(at:URL(fileURLWithPath:folder),includingPropertiesForKeys:nil,options:[.skipsHiddenFiles])) ?? [] where url.pathExtension.lowercased()=="app" {
                    guard let bundle=Bundle(url:url),let id=bundle.bundleIdentifier else{continue}
                    let name=(bundle.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String) ?? (bundle.object(forInfoDictionaryKey:"CFBundleName") as? String) ?? url.deletingPathExtension().lastPathComponent
                    map[id]=OCPExcludedApp(id:id,name:name,url:url)
                }
            }
            let installed=Array(map.values)
            DispatchQueue.main.async{[weak self] in
                Self.cached=installed;Self.cachedAt=Date()
                self?.apps=merged(installed);self?.loading=false
            }
        }
    }
    static func ids(_ store:Store)->Set<String> {
        Set(store.ignored.split(whereSeparator:{$0=="," || $0=="\n"}).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty})
    }
    static func binding(_ store:Store,_ id:String)->Binding<Bool> {
        Binding(get:{ids(store).contains(where:{$0.caseInsensitiveCompare(id) == .orderedSame})},set:{ enabled in
            var values=ids(store)
            values=Set(values.filter{$0.caseInsensitiveCompare(id) != .orderedSame})
            if enabled { values.insert(id) }
            store.ignored=values.sorted().joined(separator:",")
        })
    }
}
struct OCPPrivacySettings: View {
    @ObservedObject var store:Store
    @StateObject private var model=OCPPrivacyModel()
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Toggle(store.tr("Ignore concealed, transient and Handoff data"),isOn:$store.skipPrivate)
            Toggle(store.local("Bỏ qua app đồ họa (Illustrator, Photoshop…)","Skip creative apps (Illustrator, Photoshop…)"),isOn:$store.skipCreativeApps)
            Toggle(store.local("Chờ rời app / 1,8s mới chụp ảnh từ app đồ họa","Defer heavy image capture from creative apps"),isOn:$store.deferCreativeCapture)
            Toggle(store.local("Lưu thêm định dạng vector gốc (PDF/AI)","Keep native vector formats (PDF/AI)"),isOn:$store.preserveCreativeVectors)
            Divider()
            Text(store.local("Không ghi clipboard từ các app này","Ignore clipboard from these apps")).font(.headline)
            HStack {
                TextField(store.local("Tìm tên ứng dụng…","Find app…"),text:$model.search).ocpField()
                Button { model.reload(store,force:true) } label:{Image(systemName:"arrow.clockwise")}.disabled(model.loading)
            }
            if model.loading {Text(store.local("Đang tải danh sách ứng dụng…","Loading apps…")).font(.system(size:11)).foregroundStyle(.secondary)}
            ScrollView {
                LazyVStack(alignment:.leading,spacing:5) {
                    ForEach(model.apps.filter{model.search.isEmpty || $0.name.localizedCaseInsensitiveContains(model.search)}) { app in
                        HStack {
                            Toggle(app.name,isOn:OCPPrivacyModel.binding(store,app.id)).toggleStyle(OCPFlatToggle(accent:store.themeAccent)).lineLimit(1)
                            Spacer()
                        }.padding(.vertical,4).help(app.id)
                    }
                }
            }.ocpSettingsScroll()
            Text(store.local("Đã tích: \(OCPPrivacyModel.ids(store).count) app. Dữ liệu bí mật có thể không được đánh dấu tự động.","Excluded: \(OCPPrivacyModel.ids(store).count) apps. Sensitive content may not be marked automatically.")).font(.caption).foregroundStyle(.secondary)
        }.padding(12).onAppear{model.reload(store)}
    }
}

// No history is exposed by default. Only explicit selections and new text
// are in scope. LAN HTTP needs trusted-network consent; the Internet mode
// uses a temporary HTTPS tunnel and a random bearer issued after explicit Mac consent.
private enum OCPPhoneMode: String, CaseIterable, Identifiable {
    case auto, local, internet
    var id:String { rawValue }
    static func resolve(_ mode:Self,localIP:String?)->Self {
        if mode != .auto {return mode}
        return localIP == nil ? .internet : .local
    }
}
private enum OCPCloudStage { case checking, downloading, verifying, installing, connecting }

// A dedicated download delegate reports real transferred bytes. The download
// is cancellable, never installed until the pinned archive hash is verified.
private final class OCPCloudDownload:NSObject,URLSessionDownloadDelegate,@unchecked Sendable {
    private let destination:URL
    private let progress:@Sendable (Int64,Int64)->Void
    private let lock=NSLock()
    private var cancelled=false
    private var task:URLSessionDownloadTask?
    private var continuation:CheckedContinuation<HTTPURLResponse,Error>?
    // The session's serial delegate queue owns this result.
    private var result:Result<HTTPURLResponse,Error>?
    init(destination:URL,progress:@escaping @Sendable (Int64,Int64)->Void){
        self.destination=destination;self.progress=progress
    }
    func run(_ request:URLRequest) async throws -> HTTPURLResponse {
        try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation{continuation in
                let config=URLSessionConfiguration.ephemeral
                config.timeoutIntervalForRequest=45
                config.timeoutIntervalForResource=300
                let session=URLSession(configuration:config,delegate:self,delegateQueue:nil)
                let task=session.downloadTask(with:request)
                self.lock.lock()
                if self.cancelled {
                    self.lock.unlock();session.invalidateAndCancel()
                    continuation.resume(throwing:CancellationError());return
                }
                self.continuation=continuation;self.task=task
                self.lock.unlock();task.resume()
            }
        },onCancel:{
            self.lock.lock();self.cancelled=true;let task=self.task;self.lock.unlock()
            task?.cancel()
        })
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didWriteData bytesWritten:Int64,totalBytesWritten:Int64,totalBytesExpectedToWrite:Int64){
        progress(totalBytesWritten,totalBytesExpectedToWrite)
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didFinishDownloadingTo location:URL){
        do {
            guard let response=downloadTask.response as? HTTPURLResponse,response.statusCode==200 else{
                throw OCPQuickTunnel.error("Cloudflared download failed (HTTP \((downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0)).")
            }
            try FileManager.default.moveItem(at:location,to:destination)
            result = .success(response)
        }catch{result = .failure(error)}
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
        lock.lock();let pending=continuation;continuation=nil;self.task=nil;lock.unlock()
        let outcome:Result<HTTPURLResponse,Error> = error.map{.failure($0)} ?? result ?? .failure(OCPQuickTunnel.error("Cloudflared download did not complete."))
        pending?.resume(with:outcome)
        session.finishTasksAndInvalidate()
    }
}

private enum OCPQuickTunnel {
    static let version="2026.12.0"
    #if arch(arm64)
    static let architecture="arm64"
    static let digest="898c3fbb9660b56c1badc03e9cb978e9c503c206dc9ce611126da681de726d60"
    #else
    static let architecture="amd64"
    static let digest="09d1bf18ac1659e14d008e4111be2e312b0227173ace39f96219c8e1fa3bf5a7"
    #endif
    static func error(_ text:String)->NSError {
        NSError(domain:"OCPQuickTunnel",code:1,userInfo:[NSLocalizedDescriptionKey:text])
    }
    static var archiveName:String {"cloudflared-darwin-\(architecture).tgz"}
    static var downloadSizeLabel:String {architecture=="arm64" ? "20 MB" : "22 MB"}
    static var cacheDirectory:URL {
        FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("Open Clipboard Pro/Tunnel",isDirectory:true)
    }
    static var archiveURL:URL {cacheDirectory.appendingPathComponent("\(version)-\(archiveName)")}
    static func valid(_ url:URL)->Bool {
        guard let values=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              values.isRegularFile==true,values.isSymbolicLink != true,
              let size=values.fileSize,size>0,size<80_000_000,
              let data=try? Data(contentsOf:url,options:.mappedIfSafe) else{return false}
        return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()==digest
    }
    static var bundledArchive:URL? {
        Bundle.main.resourceURL?.appendingPathComponent("cloudflared/\(version)/\(archiveName)")
    }
    static func hasVerifiedArchive()->Bool {valid(archiveURL) || bundledArchive.map{valid($0)} == true}
    static func prepare(_ directory:URL,allowDownload:Bool,
                        stage:@escaping @MainActor (OCPCloudStage)->Void,
                        progress:@escaping @Sendable (Int64,Int64)->Void) async throws -> URL {
        let fm=FileManager.default
        let cache=cacheDirectory
        try fm.createDirectory(at:cache,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let name=archiveName
        let archive=archiveURL
        await stage(.checking)
        // Copy the verified archive into a private session directory, then
        // verify that copy again before extracting the executable.
        if !valid(archive),let bundled=bundledArchive,valid(bundled){
            try Data(contentsOf:bundled,options:.mappedIfSafe).write(to:archive,options:.atomic)
        }
        if !valid(archive) {
            guard allowDownload else{throw error("Cần tải Cloudflared. Nhấn Tạo mã QR để xác nhận tải. / Download requires approval.")}
            await stage(.downloading)
            let remote=URL(string:"https://github.com/cloudflare/cloudflared/releases/download/\(version)/\(name)")!
            var request=URLRequest(url:remote,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:45)
            request.setValue("application/octet-stream",forHTTPHeaderField:"Accept")
            let temp=directory.appendingPathComponent("download.tgz")
            defer{try? fm.removeItem(at:temp)}
            _ = try await OCPCloudDownload(destination:temp,progress:progress).run(request)
            try Task.checkCancellation()
            await stage(.verifying)
            guard valid(temp) else {throw error("Cloudflared SHA-256 mismatch. Download rejected.")}
            let data=try Data(contentsOf:temp)
            try data.write(to:archive,options:.atomic)
        }
        try Task.checkCancellation()
        await stage(.verifying)
        let copy=directory.appendingPathComponent("verified.tgz")
        try fm.copyItem(at:archive,to:copy)
        guard valid(copy) else {throw error("Cloudflared SHA-256 verification failed.")}
        try Task.checkCancellation()
        await stage(.installing)
        let executable=directory.appendingPathComponent("cloudflared")
        guard fm.createFile(atPath:executable.path,contents:nil,attributes:[.posixPermissions:0o700]) else {throw error("Cannot stage Cloudflared.")}
        let output=try FileHandle(forWritingTo:executable)
        defer{try? output.close();try? fm.removeItem(at:copy)}
        let extract=Process()
        extract.executableURL=URL(fileURLWithPath:"/usr/bin/tar")
        extract.arguments=["-xOf",copy.path,"cloudflared"]
        extract.standardOutput=output;extract.standardError=FileHandle.nullDevice
        try extract.run();extract.waitUntilExit()
        try output.synchronize()
        guard extract.terminationStatus==0,
              (try executable.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)>100000 else {throw error("Cannot extract verified Cloudflared.")}
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:executable.path)
        try Task.checkCancellation()
        return executable
    }
    // The opt-in LAN fallback retains its 15-second contract. Internet-only
    // sessions have a longer DNS budget, not a minimum wait.
    static let readyTimeout:TimeInterval=15
    static let internetTimeout:TimeInterval=75
    static let transportGrace:TimeInterval=8
    static let probeTimeout:TimeInterval=3
    static let preferredTransportKey="ocp.phone.lastSuccessfulTransport.v1"
    static func connectionBudget(allowed:Bool,localIP:String?)->TimeInterval {
        mayFallback(allowed:allowed,localIP:localIP) ? readyTimeout : internetTimeout
    }
    static func transports(preferred:String?)->[String] {
        preferred=="quic" ? ["quic","http2"] : ["http2","quic"]
    }
    static func registered(_ log:String)->Bool {
        log.components(separatedBy:.newlines).contains{$0.lowercased().contains("registered tunnel connection")}
    }
    static func dnsFailure(_ code:Int?)->Bool {
        code == NSURLErrorCannotFindHost || code == NSURLErrorDNSLookupFailed
    }
    static func shouldSwitchTransport(elapsed:TimeInterval,registered:Bool,hasURL:Bool,dnsPending:Bool,hasAlternative:Bool)->Bool {
        guard hasAlternative,!registered else{return false}
        // A minted hostname with a DNS error needs propagation time, not a
        // new hostname. If no edge registration follows, retry the transport.
        return elapsed >= (hasURL && dnsPending ? readyTimeout : transportGrace)
    }
    // Public DNS is a readiness hint, not a replacement for the system resolver
    // or the authenticated HTTPS origin check. Only the generated hostname is sent.
    enum PublicDNS:Equatable {case ready,pending,unavailable}
    static func parsePublicDNS(_ data:Data)->PublicDNS {
        guard let object=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
              let status=object["Status"] as? Int else{return .unavailable}
        if status==3{return .pending}
        guard status==0 else{return .unavailable}
        let answers=object["Answer"] as? [[String:Any]] ?? []
        return answers.contains{record in
            guard let type=record["type"] as? Int, type==1 || type==28,
                  let value=record["data"] as? String,!value.isEmpty else{return false}
            return true
        } ? .ready : .pending
    }
    static func parsePublicDNSIP(_ data:Data)->String? {
        guard let object=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
              (object["Status"] as? Int)==0,
              let answers=object["Answer"] as? [[String:Any]] else{return nil}
        for record in answers {
            guard (record["type"] as? Int)==1,
                  let value=record["data"] as? String,
                  value.range(of:#"^\d{1,3}(\.\d{1,3}){3}$"#,options:.regularExpression) != nil else{continue}
            return value
        }
        return nil
    }
    static func publicDNSResult(_ host:String,session:URLSession) async -> (PublicDNS,String?) {
        guard var components=URLComponents(string:"https://cloudflare-dns.com/dns-query") else{return (.unavailable,nil)}
        components.queryItems=[URLQueryItem(name:"name",value:host),URLQueryItem(name:"type",value:"A")]
        guard let url=components.url else{return (.unavailable,nil)}
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:2)
        request.setValue("application/dns-json",forHTTPHeaderField:"Accept")
        do {
            let (data,response)=try await session.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode==200,response.url==url else{return (.unavailable,nil)}
            let state=parsePublicDNS(data)
            return (state,state == .ready ? parsePublicDNSIP(data) : nil)
        } catch {return (.unavailable,nil)}
    }
    static func publicDNS(_ host:String,session:URLSession) async -> PublicDNS {
        await publicDNSResult(host,session:session).0
    }
    // End-to-end TLS + SNI verified health probe via Cloudflare DoH IPv4 when
    // the local ISP/system DNS resolver lags behind or caches NXDOMAIN (-1003).
    static func probeViaResolvedIP(probe:URL,host:String,ip:String,id:UUID) async -> Bool {
        guard host.range(of:#"^[a-z0-9-]+\.trycloudflare\.com$"#,options:.regularExpression) != nil,
              ip.range(of:#"^\d{1,3}(\.\d{1,3}){3}$"#,options:.regularExpression) != nil else{return false}
        let expected=healthBody(id)
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos:.userInitiated).async {
                let p=Process()
                p.executableURL=URL(fileURLWithPath:"/usr/bin/curl")
                p.arguments=["-fsS","--connect-timeout","2","--max-time","3","--proto","=https","--proto-redir","=https","--resolve","\(host):443:\(ip)","-H","Cache-Control: no-cache, no-store",probe.absoluteString]
                let out=Pipe()
                p.standardOutput=out;p.standardError=FileHandle.nullDevice
                do {
                    try p.run()
                    let body=out.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    continuation.resume(returning:p.terminationStatus==0 && body==expected)
                } catch {
                    continuation.resume(returning:false)
                }
            }
        }
    }
    static func waitForPublicDNS(_ state:PublicDNS,elapsed:TimeInterval)->Bool {
        state == .pending && elapsed<6
    }
    static func shouldRefreshHostname(publicDNS:PublicDNS,systemDNSFailureFor:TimeInterval,hasAlternative:Bool)->Bool {
        hasAlternative && publicDNS == .ready && systemDNSFailureFor>=10
    }
    static func mayFallback(allowed:Bool,localIP:String?)->Bool { allowed && localIP != nil }
    static func probeSession()->URLSession {
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=probeTimeout
        config.timeoutIntervalForResource=probeTimeout
        config.waitsForConnectivity=false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration:config)
    }
    static func healthPath(_ id:UUID)->String{"/ocp-health/"+id.uuidString}
    static func healthBody(_ id:UUID)->Data{Data(("OCP ready "+id.uuidString).utf8)}
    static func isReady(_ body:Data,_ response:URLResponse,expected:URL,id:UUID)->Bool{
        (response as? HTTPURLResponse)?.statusCode==200 && response.url==expected && body==healthBody(id)
    }
    static func failureReason(_ file:URL,vietnamese:Bool,timedOut:Bool=false)->String{
        func local(_ vi:String,_ en:String)->String{vietnamese ? vi : en}
        let lower=(try? Data(contentsOf:file)).flatMap{String(data:$0.suffix(64000),encoding:.utf8)}?.lowercased() ?? ""
        if lower.contains("429") || lower.contains("rate limit"){return local("Cloudflare đang giới hạn yêu cầu. Thử lại sau hoặc chọn Nội bộ.","Cloudflare rate limit. Try again later or use Local.")}
        if lower.contains("x509") || lower.contains("certificate verify failed"){return local("Lỗi xác minh chứng chỉ HTTPS. Kiểm tra ngày giờ và mạng.","HTTPS certificate verification failed. Check time and network.")}
        if lower.contains("connection refused") || lower.contains("failed to dial") || lower.contains("i/o timeout"){return local("Không kết nối được Cloudflare. Kiểm tra mạng và cổng TCP/UDP 7844, hoặc chọn Nội bộ.","Cannot reach Cloudflare. Check network and TCP/UDP port 7844, or use Local.")}
        if timedOut{return local("HTTPS chưa sẵn sàng trong thời gian cho phép. Kiểm tra mạng hoặc thử lại.","HTTPS did not become ready within the connection deadline. Check network or retry.")}
        return local("Kết nối Cloudflare đã ngắt. Thử lại Internet hoặc chọn Nội bộ.","Cloudflare disconnected. Retry Internet or use Local.")
    }
    static func publicURL(_ log:String)->URL? {
        // Accept only the actual boxed quick-tunnel URL (or a standalone URL).
        // API/error log URLs such as api.trycloudflare.com/tunnel are not origins.
        for line in log.components(separatedBy:.newlines).reversed() {
            let fields=line.components(separatedBy:"|")
            let candidate=(fields.count==3 ? fields[1] : line).trimmingCharacters(in:.whitespacesAndNewlines)
            guard candidate.range(of:#"^https://[a-z0-9-]+\.trycloudflare\.com$"#,options:.regularExpression) != nil,
                  let url=URL(string:candidate),let host=url.host,
                  host != "api.trycloudflare.com",host != "www.trycloudflare.com",
                  url.scheme=="https",url.user==nil,url.password==nil,url.port==nil else{continue}
            return url
        }
        return nil
    }
    // A session child, never a persistent background service. If the app is force-quit,
    // the watchdog closes this child when its parent disappears.
    static let watchdog = #"""
set -eu
parent="$1"; exe="$2"; origin="$3"; protocol="$4"
"$exe" tunnel --no-autoupdate --protocol "$protocol" --url "$origin" &
child=$!
cleanup() { kill -TERM "$child" 2>/dev/null || true; for i in 1 2 3 4 5; do kill -0 "$child" 2>/dev/null || break; sleep .2; done; kill -KILL "$child" 2>/dev/null || true; wait "$child" 2>/dev/null || true; }
trap cleanup EXIT
trap 'exit 0' TERM INT HUP
while kill -0 "$parent" 2>/dev/null && kill -0 "$child" 2>/dev/null; do sleep 1; done
"""#
}

// A session exposes only explicitly selected assets. Never serve a path
// supplied by the browser or render untrusted HTML/SVG as web content.
enum OCPPhoneTransfer {
    // Transport chunks bound RAM use, not total file or session size.
    static let chunkSize=8*1024*1024
    static let maxAssets=80
    struct FileAsset {
        let url:URL
        let info:stat
        var size:Int64 {info.st_size}
        static func capture(_ url:URL)->FileAsset? {
            guard url.isFileURL,url.host==nil || url.host=="" || url.host=="localhost" else{return nil}
            let fd=url.path.withCString{Darwin.open($0,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)}
            guard fd>=0 else{return nil}
            defer{Darwin.close(fd)}
            var st=stat()
            guard fstat(fd,&st)==0,(st.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG),st.st_size>=0 else{return nil}
            return FileAsset(url:url,info:st)
        }
        func matches(_ fd:Int32)->Bool {
            var st=stat()
            return fstat(fd,&st)==0 && (st.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG) &&
                st.st_dev==info.st_dev && st.st_ino==info.st_ino && st.st_size==info.st_size &&
                st.st_mtimespec.tv_sec==info.st_mtimespec.tv_sec && st.st_mtimespec.tv_nsec==info.st_mtimespec.tv_nsec &&
                st.st_ctimespec.tv_sec==info.st_ctimespec.tv_sec && st.st_ctimespec.tv_nsec==info.st_ctimespec.tv_nsec
        }
        func openHandle()->FileHandle? {
            let fd=url.path.withCString{Darwin.open($0,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)}
            guard fd>=0 else{return nil}
            guard matches(fd) else{Darwin.close(fd);return nil}
            return FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        }
    }
    struct Asset {
        let name:String
        let mime:String
        let format:String
        let data:Data?
        let file:FileAsset?
        var size:Int64 {file?.size ?? Int64(data?.count ?? 0)}
        var mediaKind:String? {
            let type = file.flatMap{UTType(filenameExtension:$0.url.pathExtension)} ?? UTType(format)
            if mime.hasPrefix("image/") || type?.conforms(to:.image)==true {return "image"}
            if file != nil && (mime.hasPrefix("video/") || type?.conforms(to:.movie)==true || type?.conforms(to:.video)==true) {return "video"}
            return nil
        }
        var preview:Bool {mediaKind != nil}
    }
    struct Snapshot {
        let updated:Date
        let revision:String
        let assets:[Asset]
        let omitted:Int
    }
    static func eligible(_ clip:Clip)->Bool {clip.items.contains{!$0.formats.isEmpty}}
    static func editable(_ clip:Clip)->Bool {
        clip.kind=="Text" && clip.items.count==1 && Set(clip.items[0].formats.keys)==Set([NSPasteboard.PasteboardType.string.rawValue]) && clip.text.utf8.count<=65536
    }
    static func safeName(_ value:String)->String {
        let cleaned=String(value.unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0) && $0.value != 47 && $0.value != 92}.prefix(160))
        let name=cleaned.trimmingCharacters(in:.whitespacesAndNewlines)
        return name.isEmpty || name=="." || name==".." ? "clipboard.bin" : name
    }
    static func snapshot(_ clip:Clip)->Snapshot {
        var assets:[Asset]=[],omitted=0
        for (n,item) in clip.items.enumerated() {
            for key in item.formats.keys.sorted() {
                guard let data=item.formats[key] else{continue}
                guard assets.count<maxAssets else{omitted+=1;continue}
                if key==NSPasteboard.PasteboardType.fileURL.rawValue {
                    guard let value=String(data:data,encoding:.utf8),let url=URL(string:value),
                          let file=FileAsset.capture(url) else{omitted+=1;continue}
                    let type=UTType(filenameExtension:url.pathExtension)
                    assets.append(Asset(name:safeName(url.lastPathComponent),mime:type?.preferredMIMEType ?? "application/octet-stream",format:"file",data:nil,file:file))
                } else {
                    let type=UTType(key)
                    let ext=type?.preferredFilenameExtension ?? "bin"
                    let name="clipboard-\(n+1)-\(safeName(key)).\(ext)"
                    assets.append(Asset(name:safeName(name),mime:type?.preferredMIMEType ?? "application/octet-stream",format:key,data:data,file:nil))
                }
            }
        }
        return Snapshot(updated:clip.updated,revision:"\(clip.updated.timeIntervalSince1970):\(clip.fingerprint)",assets:assets,omitted:omitted)
    }
    // Produce a bounded, decoded raster on the Mac, not the original file.
    // Never expose SVG/HTML or make the browser download a video to get its poster.
    static func thumbnail(_ asset:Asset)->Data? {
        guard let kind=asset.mediaKind else{return nil}
        let handle=asset.file?.openHandle()
        guard asset.file==nil || handle != nil else{return nil}
        defer{try? handle?.close()}
        let image:CGImage?
        if kind=="video",let file=asset.file {
            let movie=AVURLAsset(url:file.url)
            let generator=AVAssetImageGenerator(asset:movie)
            generator.appliesPreferredTrackTransform=true
            generator.maximumSize=CGSize(width:640,height:640)
            image=(try? generator.copyCGImage(at:CMTime(seconds:0.5,preferredTimescale:600),actualTime:nil)) ?? (try? generator.copyCGImage(at:.zero,actualTime:nil))
        }else{
            let options=[kCGImageSourceShouldCache:false] as CFDictionary
            let source:CGImageSource?
            if let file=asset.file {source=CGImageSourceCreateWithURL(file.url as CFURL,options)}
            else if let data=asset.data {source=CGImageSourceCreateWithData(data as CFData,options)}
            else{source=nil}
            guard let source else{return nil}
            image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:640,
                kCGImageSourceShouldCacheImmediately:true
            ] as CFDictionary)
        }
        if let file=asset.file,let handle {
            guard file.matches(handle.fileDescriptor),let current=file.openHandle() else{return nil}
            try? current.close()
        }
        guard let image,image.width>0,image.height>0,image.width<=640,image.height<=640 else{return nil}
        let buffer=NSMutableData()
        guard let destination=CGImageDestinationCreateWithData(buffer as CFMutableData,UTType.png.identifier as CFString,1,nil) else{return nil}
        CGImageDestinationAddImage(destination,image,nil)
        guard CGImageDestinationFinalize(destination) else{return nil}
        return buffer as Data
    }
    static func hex(_ color:Color)->String {
        guard let c=NSColor(color).usingColorSpace(.sRGB) else{return "#888888"}
        return String(format:"#%02X%02X%02X",Int((min(1,max(0,c.redComponent))*255).rounded()),Int((min(1,max(0,c.greenComponent))*255).rounded()),Int((min(1,max(0,c.blueComponent))*255).rounded()))
    }
}

enum OCPHTTPBody {
    enum Result {case incomplete,invalid,tooLarge,complete(Data,Int)}
    static func chunked(_ bytes:Data,limit:Int)->Result {
        let crlf=Data([13,10])
        var cursor=bytes.startIndex
        var decoded=Data()
        var count=0
        while true{
            guard count<8192 else{return .invalid}
            guard let line=bytes.range(of:crlf,in:cursor..<bytes.endIndex) else{return bytes.endIndex-cursor>128 ? .invalid:.incomplete}
            guard line.lowerBound-cursor<=128,let raw=String(data:bytes[cursor..<line.lowerBound],encoding:.ascii),
                  let hex=raw.split(separator:";",maxSplits:1,omittingEmptySubsequences:false).first,!hex.isEmpty,
                  hex.utf8.allSatisfy({(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}),
                  let n=Int(hex,radix:16) else{return .invalid}
            cursor=line.upperBound
            if n==0{
                if bytes.endIndex-cursor<2{return .incomplete}
                // Requests use no trailers; reject them rather than accepting ambiguous framing.
                guard bytes[cursor]==13,bytes[cursor+1]==10 else{return .invalid}
                return .complete(decoded,cursor+2-bytes.startIndex)
            }
            guard n<=limit-decoded.count else{return .tooLarge}
            guard bytes.endIndex-cursor>=n+2 else{return .incomplete}
            let end=cursor+n
            guard bytes[end]==13,bytes[end+1]==10 else{return .invalid}
            decoded.append(contentsOf:bytes[cursor..<end]);cursor=end+2;count+=1
        }
    }
}

// HTTP positional writer; writes verified individual segments directly into the destination-volume staging file.
final class OCPHTTPPositionalWriter {
    private let handle:FileHandle
    private let size:Int64
    private let lock=NSLock()
    private var closed=false
    init(file:URL,size:Int64)throws {
        guard size>=0 else{throw CocoaError(.fileWriteUnknown)}
        self.size=size
        self.handle=try FileHandle(forWritingTo:file)
    }
    // The caller owns checksum verification. This path performs exactly one
    // position-independent write; pwrite avoids a shared seek cursor and the
    // extra seek/write lock contention on the HTTP Parallel fast path.
    func writeVerified(_ data:Data,offset:Int64)throws {
        guard offset>=0,offset<=size,!data.isEmpty,data.count<=32*1024*1024,
              Int64(data.count)<=size-offset else{throw CocoaError(.fileWriteUnknown)}
        lock.lock();defer{lock.unlock()}
        guard !closed else{throw CocoaError(.fileWriteUnknown)}
        var written=0
        try data.withUnsafeBytes { raw in
            guard let base=raw.baseAddress else{throw CocoaError(.fileWriteUnknown)}
            while written<data.count {
                let result=Darwin.pwrite(handle.fileDescriptor,base.advanced(by:written),data.count-written,off_t(offset)+off_t(written))
                if result < 0 {
                    if errno == EINTR {continue}
                    throw CocoaError(.fileWriteUnknown)
                }
                guard result > 0 else{throw CocoaError(.fileWriteUnknown)}
                written += result
            }
        }
    }
    func close(){lock.lock();defer{lock.unlock()};guard !closed else{return};closed=true;try? handle.close()}
    deinit{close()}
}

// One upload at a time, sequential chunks, private temporary storage, atomic import.
final class OCPPhoneUpload {
    let id=UUID()
    let name:String
    let size:Int64
    // The authenticated browser/device that created this upload.  The bearer
    // token authenticates the QR session; this second identity prevents a
    // different paired device from reclaiming or replacing a stale upload.
    let ownerDeviceID:String?
    var recoveryProof:String?
    var selectionGeneration:Int64=0
    var selectionIdentity=""
    let folder:URL
    let file:URL
    private let handle:FileHandle
    private(set) var received:Int64=0
    private(set) var lastActivity=Date()
    func touchUpload(){lastActivity=Date()}
    private var closed=false
    let requestID:String?
    var safeForReplacement:Bool {!closed && activeSegments==0}
    func belongsToDevice(_ device:String?)->Bool {
        guard let ownerDeviceID,let device else{return false}
        return ownerDeviceID==device
    }
    func abandonForReplacement(){
        guard !closed else{return}
        closed=true
        let writer=parallelWriter;parallelWriter=nil
        // Retire immediately on main; drain only this upload's queued writes off-main.
        streamIO.async { [self] in
            writer?.close()
            try? handle.close()
            try? FileManager.default.removeItem(at:folder)
        }
    }
    static let receiverBufferLimit:Int64 = ProcessInfo.processInfo.physicalMemory>=8*1024*1024*1024 ? 128*1024*1024 : 64*1024*1024
    static let maxLanes=Int(receiverBufferLimit/(4*1024*1024))
    private var activeSegments=0
    private var bufferedBytes:Int64=0
    private var peakBufferedBytes:Int64=0
    private var finalTime:TimeInterval?
    private var backpressureCount=0
    var parallel=false
    var streaming=false
    var saveDestination="clipboard"
    // Kept as a compatibility mirror for existing diagnostics and older callers.
    var saveToDownloads=false
    private var segments:[Int64:Int]=[:]
    private var inFlight=Set<Int64>()
    private var segmentPendingData:[Int64:Data]=[:]
    private var segmentCompletions:[Int64:[(Int)->Void]]=[:]
    private var payloadReceived:Int64=0
    private var parallelDiskWriteNanos:Double=0
    private var parallelDiskWriteBytes:Int64=0
    private var parallelWriter:OCPHTTPPositionalWriter?
    private var payloadConnections=Set<UUID>()
    func activePayloadConnectionCount(_ live:Set<UUID>)->Int {payloadConnections.intersection(live).count}
    private var speedSamples:[(TimeInterval,Int64)]=[]
    private var firstPayloadTime:TimeInterval?
    private var lastSampleTime:TimeInterval=0
    private var peakReceiveRate:Double=0
    func recordPayload(_ count:Int,connection:UUID?=nil){
        let now=ProcessInfo.processInfo.systemUptime
        if firstPayloadTime==nil{firstPayloadTime=now;lastSampleTime=now;speedSamples.append((now,0))}
        payloadReceived+=Int64(count)
        if let connection=connection{payloadConnections.insert(connection)}
        if now-lastSampleTime>=0.05{
            lastSampleTime=now;lastActivity=Date()
            speedSamples.append((now,payloadReceived))
            _=receiveRate(now)
        }
    }
    private func receiveRate(_ now:TimeInterval)->Double{
        while speedSamples.count>1 && speedSamples[1].0<=now-2{speedSamples.removeFirst()}
        guard let first=speedSamples.first,now-first.0>=0.5 else{return 0}
        let rate=Double(payloadReceived-first.1)/max(0.5,now-first.0)/1_000_000
        peakReceiveRate=max(peakReceiveRate,rate)
        return rate
    }
    func transferReport(activeConnectionCount:Int?=nil)->[String:Any]{
        let now=finalTime ?? ProcessInfo.processInfo.systemUptime
        let rate=receiveRate(now)
        let diskNanos=parallelDiskWriteNanos
        let diskBytes=parallelDiskWriteBytes
        let diskSeconds=max(0.000001,diskNanos/1_000_000_000)
        return [
            "transport":streaming ? "http-streaming" : (parallel ? "http-parallel":"legacy-compatibility"),
            "active":!closed,
            // Keep all four counters in one receiver snapshot. `submitted` is
            // bytes accepted from the network, `received` is verified payload,
            // `written` is committed writer data and `acknowledged` is the session
            // cumulative offset (not a per-socket counter).
            "submittedBytes":payloadReceived,
            "receivedBytes":received,
            "writtenBytes":received,
            "acknowledgedBytes":received,
            "receiveMBps":rate,
            "averageReceiveMBps":Double(payloadReceived)/max(0.001,now-(firstPayloadTime ?? now))/1_000_000,
            "peakReceiveMBps":peakReceiveRate,
            // Distinguish connections currently held by the session from
            // the total unique payload connections observed during this upload.
            "tcpConnections":payloadConnections.count,
            "activeTCPConnections":activeConnectionCount ?? payloadConnections.count,
            "totalTCPConnections":payloadConnections.count,
            "receiverQueueDepth":activeSegments,
            "bufferedBytes":bufferedBytes,
            "peakBufferedBytes":peakBufferedBytes,
            "bufferLimitBytes":Self.receiverBufferLimit,
            "checksumBytes":Int64(0),
            "checksumMBps":0.0,
            "checksumProcessingMs":0.0,
            "diskWriteBytes":diskBytes,
            "diskWriteMBps":Double(diskBytes)/diskSeconds/1_000_000,
            "diskWriteLatencyMs":diskNanos/1_000_000,
            "backpressureCount":backpressureCount
        ]
    }
    let segmentBytes:Int64
    enum StreamSegmentStart {
        case stream(OCPHTTPPositionalWriter)
        case duplicate
        case reject(Int)
    }
    func beginStreamSegment(offset:Int64,length:Int)->StreamSegmentStart{
        guard !closed,offset>=0,offset<size,offset%segmentBytes==0,Int64(length)==min(segmentBytes,size-offset) else{return .reject(400)}
        if let previous=segments[offset]{return previous==length ? .duplicate : .reject(409)}
        if inFlight.contains(offset){return .reject(409)}
        guard activeSegments<Self.maxLanes else{backpressureCount+=1;return .reject(429)}
        if parallelWriter==nil{
            do{parallelWriter=try OCPHTTPPositionalWriter(file:file,size:size)}
            catch{return .reject(507)}
        }
        guard let writer=parallelWriter else{return .reject(507)}
        activeSegments+=1;inFlight.insert(offset);lastActivity=Date()
        return .stream(writer)
    }
    func writeStreamSlice(_ writer:OCPHTTPPositionalWriter,data:Data,offset:Int64,onError:@escaping ()->Void){
        guard !data.isEmpty else{return}
        bufferedBytes+=Int64(data.count);peakBufferedBytes=max(peakBufferedBytes,bufferedBytes)
        streamIO.async { [self] in
            let started=ProcessInfo.processInfo.systemUptime
            let ok:Bool
            do{try writer.writeVerified(data,offset:offset);ok=true}catch{ok=false}
            let elapsed=ProcessInfo.processInfo.systemUptime-started
            DispatchQueue.main.async { [self] in
                bufferedBytes=max(0,bufferedBytes-Int64(data.count))
                if ok && !closed {
                    parallelDiskWriteNanos+=elapsed*1_000_000_000;parallelDiskWriteBytes+=Int64(data.count)
                }else{onError()}
            }
        }
    }
    func finishStreamSegment(offset:Int64,length:Int,failed:Bool,completion:@escaping (Int)->Void){
        streamIO.async { [self] in
            DispatchQueue.main.async { [self] in
                guard inFlight.remove(offset) != nil else{completion(409);return}
                activeSegments=max(0,activeSegments-1)
                if !failed && !closed {
                    segments[offset]=length;received+=Int64(length);lastActivity=Date()
                    completion(200)
                }else{completion(closed ? 409:507)}
            }
        }
    }
    func abortStreamSegment(offset:Int64){
        guard inFlight.remove(offset) != nil else{return}
        activeSegments=max(0,activeSegments-1)
    }
    func verifyDuplicateSegment(_ data:Data,offset:Int64,completion:@escaping (Int)->Void){
        guard !closed,let previous=segments[offset],previous==data.count else{completion(409);return}
        streamIO.async { [self] in
            let identical=committedBytesMatch(data,offset:offset)
            DispatchQueue.main.async { [self] in
                completion(!closed && identical ? 200:409)
            }
        }
    }
    private func committedBytesMatch(_ data:Data,offset:Int64)->Bool{
        do{
            let reader=try FileHandle(forReadingFrom:file)
            defer{try? reader.close()}
            try reader.seek(toOffset:UInt64(offset))
            return try reader.read(upToCount:data.count)==data
        }catch{return false}
    }
    func appendSegment(_ data:Data,offset:Int64,completion:@escaping (Int)->Void){
        guard !closed,offset>=0,offset<size,offset%segmentBytes==0,Int64(data.count)==min(segmentBytes,size-offset) else{completion(400);return}
        guard parallel || offset<=received else{completion(409);return}
        guard activeSegments<Self.maxLanes,bufferedBytes+Int64(data.count)<=Self.receiverBufferLimit else{backpressureCount+=1;completion(429);return}
        if parallelWriter==nil {
            do{parallelWriter=try OCPHTTPPositionalWriter(file:file,size:size)}
            catch{completion(507);return}
        }
        activeSegments+=1;bufferedBytes+=Int64(data.count);peakBufferedBytes=max(peakBufferedBytes,bufferedBytes);lastActivity=Date()
        func release(_ status:Int){
            activeSegments-=1;bufferedBytes-=Int64(data.count);completion(status)
        }
        if let previous=segments[offset]{
            guard previous==data.count else{release(409);return}
            streamIO.async { [self] in
                let identical=committedBytesMatch(data,offset:offset)
                DispatchQueue.main.async { [self] in
                    release(!closed && identical ? 200:409)
                }
            }
            return
        }
        if inFlight.contains(offset){
            guard segmentPendingData[offset]==data else{release(409);return}
            segmentCompletions[offset,default:[]].append(release);return
        }
        guard parallel || offset==received else{release(409);return}
        inFlight.insert(offset);segmentPendingData[offset]=data;segmentCompletions[offset]=[release]
        let writer=parallelWriter
        streamIO.async { [self] in
            let started=ProcessInfo.processInfo.systemUptime
            let ok:Bool
            do{guard let writer else{throw CocoaError(.fileWriteUnknown)};try writer.writeVerified(data,offset:offset);ok=true}catch{ok=false}
            let elapsed=ProcessInfo.processInfo.systemUptime-started
            DispatchQueue.main.async { [self] in
                if ok && !closed {
                    parallelDiskWriteNanos+=elapsed*1_000_000_000;parallelDiskWriteBytes+=Int64(data.count)
                    segments[offset]=data.count;received+=Int64(data.count);lastActivity=Date()
                }
                inFlight.remove(offset);segmentPendingData.removeValue(forKey:offset)
                let callbacks=segmentCompletions.removeValue(forKey:offset) ?? []
                for callback in callbacks {callback(ok && !closed ? 200:507)}
            }
        }
    }
    private let streamIO=DispatchQueue(label:"ocp.phone.upload.io",qos:.userInitiated)
    private var lastChunkOffset:Int64 = -1
    private var lastChunkLength:Int?
    func acknowledges(_ data:Data,offset:Int64)->Bool{
        guard offset>=0,offset==lastChunkOffset,lastChunkLength==data.count,!data.isEmpty,Int64(data.count)==received-offset else{return false}
        // Legacy retry only: compare already committed bytes directly, without
        // hashing normal uploads or delaying the first successful write ACK.
        do{
            let reader=try FileHandle(forReadingFrom:file)
            defer{try? reader.close()}
            try reader.seek(toOffset:UInt64(offset))
            return try reader.read(upToCount:data.count)==data
        }catch{return false}
    }
    init(name:String,size:Int64,segmentBytes:Int64=4*1024*1024,ownerDeviceID:String?=nil,requestID:String?=nil,root:URL=FileManager.default.temporaryDirectory)throws{
        let allowed:[Int64]=[256*1024,512*1024,1024*1024,2*1024*1024,4*1024*1024,8*1024*1024,16*1024*1024,32*1024*1024]
        guard size>=0,allowed.contains(segmentBytes) else{throw CocoaError(.fileWriteUnknown)}
        self.name=OCPPhoneTransfer.safeName(name);self.size=size;self.segmentBytes=segmentBytes;self.ownerDeviceID=ownerDeviceID;self.requestID=requestID
        let folder=root.appendingPathComponent(".ocp-phone-upload-"+UUID().uuidString,isDirectory:true)
        let file=folder.appendingPathComponent("payload")
        self.folder=folder;self.file=file
        let fm=FileManager.default
        try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        do{
            guard fm.createFile(atPath:file.path,contents:nil,attributes:[.posixPermissions:0o600]) else{throw CocoaError(.fileWriteUnknown)}
            self.handle=try FileHandle(forWritingTo:file)
        }catch{try? fm.removeItem(at:folder);throw error}
    }
    func append(_ data:Data,offset:Int64,streaming:Bool=false)throws {
        guard !closed,offset==received,!data.isEmpty,data.count<=OCPPhoneTransfer.chunkSize,Int64(data.count)<=size-received else{throw CocoaError(.fileWriteUnknown)}
        let diskStart=ProcessInfo.processInfo.systemUptime
        try handle.write(contentsOf:data)
        parallelDiskWriteNanos+=(ProcessInfo.processInfo.systemUptime-diskStart)*1_000_000_000;parallelDiskWriteBytes+=Int64(data.count)
        lastChunkOffset=streaming ? -1 : offset;lastChunkLength=streaming ? nil : data.count;received+=Int64(data.count);lastActivity=Date()
    }
    func finish()throws {
        guard !closed,inFlight.isEmpty,received==size else{throw CocoaError(.fileWriteUnknown)}
        parallelWriter?.close();parallelWriter=nil
        try handle.close()
        guard let actual=(try FileManager.default.attributesOfItem(atPath:file.path)[.size]) as? NSNumber,actual.int64Value==size else{throw CocoaError(.fileWriteUnknown)}
        finalTime=ProcessInfo.processInfo.systemUptime;closed=true
    }
    deinit{try? handle.close();try? FileManager.default.removeItem(at:folder)}
}

private final class OCPPhoneSession:ObservableObject {
    static let shared=OCPPhoneSession()
    @Published private(set) var durationMinutes: Int = {
        let defaults = UserDefaults.standard
        guard let value = defaults.object(forKey: "ocp.phone.lastDurationMinutes") as? Int, value >= 0 else { return 5 }
        return value
    }()
    @Published private(set) var expires:Date?=Date.distantPast
    private var expiryTimer:Timer?
    private var isUnexpired:Bool {expires.map{Date()<$0} ?? true}
    private var remainingSeconds:Double? {expires.map{max(0,ceil($0.timeIntervalSinceNow))}}
    func remainingLabel()->String {
        guard let seconds=remainingSeconds else{return "∞"}
        let minutes=floor(seconds/60), rest=seconds.truncatingRemainder(dividingBy:60)
        return String(format:"%.0f:%02.0f",minutes,rest)
    }
    private static func validDeviceIdentifier(_ value:String?)->String? {
        guard let value,value.range(of:"^[A-Za-z0-9._:-]{8,128}$",options:.regularExpression) != nil else{return nil}
        return value
    }
    private static func validUploadDestination(_ value:String?)->String? {
        guard let value,value=="clipboard" || value=="downloads" || value=="desktop" || value=="documents" || value=="movies" || value=="music" || value=="pictures" else{return nil}
        return value
    }
    private func destinationPreference(_ device:String?)->String? {
        guard let device=Self.validDeviceIdentifier(device) else{return nil}
        return Self.validUploadDestination(destinationPreferences[device])
    }
    @discardableResult private func setDestinationPreference(_ device:String?,_ destination:String?)->Bool {
        guard let device=Self.validDeviceIdentifier(device),let destination=Self.validUploadDestination(destination) else{return false}
        destinationPreferences[device]=destination
        UserDefaults.standard.set(destinationPreferences,forKey:destinationPreferenceKey)
        return true
    }
    private func uploadDirectory(_ destination:String,store:Store)throws->URL {
        let fm=FileManager.default
        if destination=="clipboard" {
            try fm.createDirectory(at:store.dir,withIntermediateDirectories:true)
            return store.dir
        }
        let key:FileManager.SearchPathDirectory = destination=="desktop" ? .desktopDirectory : destination=="documents" ? .documentDirectory : destination=="movies" ? .moviesDirectory : destination=="music" ? .musicDirectory : destination=="pictures" ? .picturesDirectory : .downloadsDirectory
        return try fm.url(for:key,in:.userDomainMask,appropriateFor:nil,create:true)
    }
    private func publishSavedFileURL(_ url:URL) {
        guard let store else{return}
        let board=NSPasteboard.general
        let item=NSPasteboardItem()
        guard item.setString(url.absoluteString,forType:.fileURL) else{return}
        _=item.setData(Data(),forType:NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        board.clearContents()
        if board.writeObjects([item]) { store.lastChange=board.changeCount;store.playCue(.copy) }
    }
    @discardableResult func setDuration(_ text:String)->Bool {
        guard let minutes=Int(text.trimmingCharacters(in:.whitespacesAndNewlines)),minutes>=0 else{return false}
        durationMinutes=minutes
        UserDefaults.standard.set(minutes, forKey: "ocp.phone.lastDurationMinutes")
        if active && !address.isEmpty {scheduleExpiry(generation)}
        return true
    }
    @Published var selected=Set<UUID>()
    @Published var search=""
    @Published var consent=false
    @Published var allowLocalFallback=false
    @Published private(set) var connectingSince:Date?
    @Published private(set) var connectionBudget:TimeInterval=OCPQuickTunnel.readyTimeout
    @Published private(set) var connectionFailed=false
    private var downloadAuthorized=false
    private var consentMode:OCPPhoneMode?
    func setConsent(_ value:Bool) {consent=value;consentMode=value ? suggestedMode : nil;if !value {allowLocalFallback=false}}
    @Published var mode:OCPPhoneMode = .auto
    @Published private(set) var effectiveMode:OCPPhoneMode = .local
    @Published private(set) var connected=false
    @Published private(set) var connectedDevices:[String]=[]
    private var connectedDeviceMap:[String:String]=[:]
    private var connectedDeviceLastSeen:[String:Date]=[:]
    private static let connectedDeviceTTL:TimeInterval=45
    private static func deviceLabel(from ua:String?)->String {
        let u=(ua ?? "")
        let device:String
        if u.contains("iPhone") { device="iPhone" }
        else if u.contains("iPad") { device="iPad" }
        else if u.contains("Android") { device="Android" }
        else if u.contains("Macintosh") || u.contains("Mac OS X") { device="Mac" }
        else if u.contains("Windows") { device="Windows" }
        else if u.contains("Linux") { device="Linux" }
        else { device="Web" }
        let browser:String
        if u.contains("Edg/") || u.contains("EdgiOS") || u.contains("EdgA") { browser="Edge" }
        else if u.contains("CriOS") || (u.contains("Chrome/") && !u.contains("OPR/")) { browser="Chrome" }
        else if u.contains("FxiOS") || u.contains("Firefox/") { browser="Firefox" }
        else if u.contains("OPR/") { browser="Opera" }
        else if u.contains("Safari/") { browser="Safari" }
        else { browser="" }
        return browser.isEmpty ? device : "\(device) (\(browser))"
    }
    private func recordConnectedDevice(_ headers:[String:String]) {
        let key=Self.validDeviceIdentifier(headers["x-ocp-device-id"]) ?? (headers["user-agent"] ?? "device")
        let label=Self.deviceLabel(from:headers["user-agent"])
        connectedDeviceLastSeen[key]=Date()
        if connectedDeviceMap[key] != label {
            connectedDeviceMap[key]=label
            connectedDevices=Array(connectedDeviceMap.values).sorted()
        }
        connected=true
    }
    private func pruneConnectedDevices(now:Date=Date()) {
        var changed=false
        for (key,lastSeen) in connectedDeviceLastSeen where now.timeIntervalSince(lastSeen) >= Self.connectedDeviceTTL {
            connectedDeviceLastSeen.removeValue(forKey:key)
            if connectedDeviceMap.removeValue(forKey:key) != nil { changed=true }
        }
        for key in Array(connectedDeviceMap.keys) where connectedDeviceLastSeen[key]==nil {
            connectedDeviceMap.removeValue(forKey:key)
            changed=true
        }
        if changed {
            connectedDevices=Array(connectedDeviceMap.values).sorted()
        }
        if connectedDeviceMap.isEmpty && connected {
            connected=false
        }
    }
    @Published private(set) var networkAvailable=false
    @Published private(set) var address=""
    @Published private(set) var active=false
    @Published private(set) var notice=""
    @Published private(set) var cloudStage:OCPCloudStage?
    @Published private(set) var downloadedBytes:Int64=0
    @Published private(set) var downloadTotal:Int64=0
    private var listener:NWListener?
    private var tunnel:Process?
    private var tunnelDirectory:URL?
    private var tunnelTask:Task<Void,Never>?
    private var monitor:NWPathMonitor?
    private var terminateObserver:Any?
    private var sleepObserver:Any?
    private var wakeObserver:Any?
    private var wakeCheckTask:Task<Void,Never>?
    private var lastTimerTick:Date?
    private var connections:[UUID:NWConnection]=[:]
    private var scope=Set<UUID>()
    private var token=""
    private var generation=UUID()
    private weak var store:Store?
    private let maxBody=OCPPhoneTransfer.chunkSize
    private var upload:OCPPhoneUpload?
    private var retiredSelectionFloor:Int64=0
    private var recoverySelectionFloor:[String:Int64]=[:]
    private var recoverySelectionOwner:[String:String]=[:]
    // Request IDs are single-use within the authenticated sharing session.
    private var seenUploadRequests=Set<String>()
    private var latestUploadSelection:[String:Int64]=[:]
    private var latestUploadSelectionID:[String:String]=[:]
    // Retain recent successful upload IDs so a lost finish response cannot import a file twice.
    private var completedUploads:[UUID]=[]
    private var completedUploadReports:[UUID:(owner:String?,report:[String:Any])]=[:]
    private func rememberCompletedUpload(_ pending:OCPPhoneUpload){
        completedUploads.append(pending.id)
        var report=pending.transferReport(activeConnectionCount:0)
        report["active"]=false
        completedUploadReports[pending.id]=(pending.ownerDeviceID,report)
        if completedUploads.count>64 {completedUploadReports.removeValue(forKey:completedUploads.removeFirst())}
    }
    // Persist only the destination, keyed by a stable browser/device identifier. The QR
    // bearer token is intentionally never stored in UserDefaults.
    private let destinationPreferenceKey="ocp.phone.destination.preferences"
    private var destinationPreferences:[String:String]=(UserDefaults.standard.dictionary(forKey:"ocp.phone.destination.preferences") as? [String:String]) ?? [:]
    private var lastActivity:[UUID:Date]=[:]
    private var continuedRequests=Set<UUID>()
    private var pendingHTTPBytes:[UUID:Data]=[:]
    private struct DownloadTicket {
        let clip:UUID
        let index:Int
        let revision:String
        let expires:Date
    }
    private var downloadTickets:[UUID:DownloadTicket]=[:]
    private let thumbnailQueue=DispatchQueue(label:"OCPPhoneThumbnails",qos:.utility)
    private let thumbnailCache=NSCache<NSString,NSData>()
    private var thumbnailGenerationCount=0
    private var snapshots:[UUID:OCPPhoneTransfer.Snapshot]=[:]
    private let maxText=65536

    struct AssetInfo:Codable {
        let index:Int
        let name:String
        let mime:String
        let format:String
        let size:Int64
        let preview:Bool
        let mediaKind:String?
    }
    struct Item:Codable {
        let id:UUID
        let title:String
        let kind:String
        let app:String
        let text:String
        let revision:String
        let editable:Bool
        let assets:[AssetInfo]
        let omitted:Int
    }
    struct WebTheme:Codable {
        let canvas:String
        let surface:String
        let accent:String
        let light:Bool
        let language:String
    }
    struct WebResponse:Codable {
        let items:[Item]
        let theme:WebTheme
        let seconds:Double?
        let minutes:String
        let destination:String?
    }
    struct SessionStatus:Codable {
        let seconds:Double?
        let minutes:String
        let destination:String?
    }
    struct Change:Decodable {
        let action:String
        let id:UUID?
        let text:String?
        let revision:String?
    }
    static func eligible(_ clip:Clip)->Bool {OCPPhoneTransfer.eligible(clip)}
    private func capture(_ clip:Clip){
        snapshots[clip.id]=OCPPhoneTransfer.snapshot(clip)
    }
    static func privateIP()->String? {
        var list:UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list)==0 else { return nil }
        defer { freeifaddrs(list) }
        var node=list
        var choices:[(String,String)]=[],ipv6Choices:[(String,String)]=[]
        while let current=node {
            defer { node=current.pointee.ifa_next }
            let entry=current.pointee
            guard let addr=entry.ifa_addr,[UInt8(AF_INET),UInt8(AF_INET6)].contains(addr.pointee.sa_family),
                  (entry.ifa_flags & UInt32(IFF_UP)) != 0 else { continue }
            let name=String(cString:entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var buffer=[CChar](repeating:0,count:Int(NI_MAXHOST))
            guard getnameinfo(addr,socklen_t(addr.pointee.sa_len),&buffer,socklen_t(buffer.count),nil,0,NI_NUMERICHOST)==0 else { continue }
            let ip=String(cString:buffer)
            if addr.pointee.sa_family==UInt8(AF_INET6) {
                // Unique-local IPv6 only; preserve the private-LAN consent boundary.
                if ip.lowercased().hasPrefix("fc") || ip.lowercased().hasPrefix("fd"){ipv6Choices.append((name,ip))}
                continue
            }
            let parts=ip.split(separator:".").compactMap{Int($0)}
            guard parts.count==4 else { continue }
            if parts[0]==10 || (parts[0]==192 && parts[1]==168) || (parts[0]==172 && (16...31).contains(parts[1])) { choices.append((name,ip)) }
        }
        return choices.sorted{$0.0<$1.0}.first?.1 ?? ipv6Choices.sorted{$0.0<$1.0}.first?.1
    }
    var suggestedMode:OCPPhoneMode { OCPPhoneMode.resolve(mode,localIP:Self.privateIP()) }
    func observeNetwork() {
        guard monitor==nil else{return}
        let pathMonitor=NWPathMonitor()
        pathMonitor.pathUpdateHandler={ [weak self] path in
            DispatchQueue.main.async {self?.networkAvailable = path.status == .satisfied}
        }
        monitor=pathMonitor;pathMonitor.start(queue:DispatchQueue(label:"OCPPhoneNetwork"))
        terminateObserver=NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main){[weak self] _ in self?.stop()}
        let wsCenter=NSWorkspace.shared.notificationCenter
        sleepObserver=wsCenter.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self] _ in self?.handleWillSleep()}
        wakeObserver=wsCenter.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main){[weak self] _ in self?.handleDidWake()}
    }
    func finish() {
        stop();monitor?.cancel();monitor=nil
        if let observer=terminateObserver {NotificationCenter.default.removeObserver(observer)}
        terminateObserver=nil
        let wsCenter=NSWorkspace.shared.notificationCenter
        if let observer=sleepObserver {wsCenter.removeObserver(observer)}
        sleepObserver=nil
        if let observer=wakeObserver {wsCenter.removeObserver(observer)}
        wakeObserver=nil
    }
    func refreshOnAppear() {
        pruneConnectedDevices()
        if active && !address.isEmpty {
            verifyActiveSessionAfterWake()
        }
    }
    private func handleWillSleep() {
        for connection in connections.values {connection.cancel()}
        connections.removeAll()
        lastActivity.removeAll()
        continuedRequests.removeAll()
        pendingHTTPBytes.removeAll()
    }
    private func handleDidWake() {
        pruneConnectedDevices()
        for connection in connections.values {connection.cancel()}
        connections.removeAll()
        lastActivity.removeAll()
        continuedRequests.removeAll()
        pendingHTTPBytes.removeAll()
        guard active else{return}
        verifyActiveSessionAfterWake()
    }
    private func verifyActiveSessionAfterWake() {
        guard active else{return}
        if !isUnexpired {
            stop()
            notice="Phiên đã hết hạn. / Session expired."
            return
        }
        guard !address.isEmpty else{return}
        let current=generation
        wakeCheckTask?.cancel()
        wakeCheckTask=Task { @MainActor [weak self] in
            guard let self else{return}
            defer { if !Task.isCancelled && self.generation==current {self.wakeCheckTask=nil} }
            let waitDeadline=Date().addingTimeInterval(10)
            while Date()<waitDeadline {
                let ready = self.effectiveMode == .local ? (self.networkAvailable && Self.privateIP() != nil) : self.networkAvailable
                if ready {break}
                try? await Task.sleep(nanoseconds:500_000_000)
                if Task.isCancelled {return}
                guard self.active,self.generation==current else{return}
                if !self.isUnexpired {self.stop();self.notice="Phiên đã hết hạn. / Session expired.";return}
            }
            if Task.isCancelled {return}
            guard self.active,self.generation==current else{return}
            if !self.isUnexpired {self.stop();self.notice="Phiên đã hết hạn. / Session expired.";return}
            if self.effectiveMode == .local {
                let currentIP=Self.privateIP()
                let addressHost=URL(string:self.address)?.host?.trimmingCharacters(in:CharacterSet(charactersIn:"[]"))
                if currentIP==nil || addressHost==nil || currentIP != addressHost || self.listener==nil {
                    self.restartActiveSession()
                }
                return
            }
            guard self.tunnel?.isRunning == true,
                  var components=URLComponents(string:self.address),
                  let host=components.host,!host.isEmpty else {
                self.restartActiveSession()
                return
            }
            components.fragment=nil
            components.query=nil
            components.path=OCPQuickTunnel.healthPath(current)
            guard let probe=components.url else {
                self.restartActiveSession()
                return
            }
            let probeSession=OCPQuickTunnel.probeSession()
            defer{probeSession.invalidateAndCancel()}
            var request=URLRequest(url:probe,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:OCPQuickTunnel.probeTimeout)
            request.httpMethod="GET"
            request.setValue("no-cache, no-store",forHTTPHeaderField:"Cache-Control")
            var healthy=false
            var lastProbeError:Int?
            do {
                let (body,response)=try await probeSession.data(for:request)
                healthy=OCPQuickTunnel.isReady(body,response,expected:probe,id:current)
            } catch {
                lastProbeError=(error as NSError).code
            }
            if Task.isCancelled {return}
            guard self.active,self.generation==current else{return}
            if !healthy,OCPQuickTunnel.dnsFailure(lastProbeError) {
                let (state,ip)=await OCPQuickTunnel.publicDNSResult(host,session:probeSession)
                if Task.isCancelled {return}
                guard self.active,self.generation==current else{return}
                if state == .ready,let ip {
                    healthy=await OCPQuickTunnel.probeViaResolvedIP(probe:probe,host:host,ip:ip,id:current)
                }
            }
            if Task.isCancelled {return}
            guard self.active,self.generation==current else{return}
            if !healthy {
                self.restartActiveSession()
            }
        }
    }
    private func restartActiveSession() {
        guard active,let owner=store else{return}
        let previousMode=effectiveMode
        let previousFallback=allowLocalFallback
        let previousDownload=downloadAuthorized
        stop()
        mode=previousMode
        setConsent(true)
        allowLocalFallback=previousFallback
        start(owner,allowDownload:previousDownload)
        if active {
            notice=owner.local("Đã tự động tạo lại mã QR sau khi máy thức dậy.","Automatically refreshed QR code after wake.")
        }
    }
    func chooseMode(_ value:OCPPhoneMode) {
        if let pending=upload {retiredSelectionFloor=max(retiredSelectionFloor,pending.selectionGeneration);pending.abandonForReplacement();upload=nil}
        if active || connectionFailed {stop()}
        mode=value;setConsent(false);notice=""
    }
    // Select all eligible visible items, retaining earlier eligible selections.
    static func addingSelection(_ existing:Set<UUID>,visible:[UUID],eligible:Set<UUID>)->Set<UUID>{
        return existing.union(visible).intersection(eligible)
    }
    func chooseAll(_ visible:[Clip],from clips:[Clip]){
        guard !active else{return}
        selected=Self.addingSelection(selected,visible:visible.map(\.id),eligible:Set(clips.filter{Self.eligible($0)}.map(\.id)))
    }
    func choose(_ id:UUID,_ value:Bool) {
        if value { selected.insert(id) }
        if !value { selected.remove(id) }
    }
    func start(_ store:Store,allowDownload:Bool=false) {
        guard consent,!active,store.canManagePhoneClips else { return }
        let localIP=Self.privateIP()
        let resolved=OCPPhoneMode.resolve(mode,localIP:localIP)
        if resolved == .local && localIP==nil {notice="Chưa có mạng nội bộ. Kết nối Wi-Fi/hotspot hoặc chọn Internet.";return}
        // Do not silently switch between consent categories when the network changes.
        guard resolved==consentMode else {setConsent(false);notice="Kết nối đã thay đổi. Xác nhận lại phương thức chia sẻ.";return}
        effectiveMode=resolved;downloadAuthorized=allowDownload;connectingSince=nil;connectionFailed=false
        let ip=resolved == .internet ? "127.0.0.1" : (localIP ?? "")
        connected=false;connectedDeviceMap.removeAll();connectedDeviceLastSeen.removeAll();connectedDevices=[]
        var bytes=[UInt8](repeating:0,count:32)
        guard bytes.withUnsafeMutableBytes({SecRandomCopyBytes(kSecRandomDefault,32,$0.baseAddress!)})==errSecSuccess else { notice="Cannot generate session key.";return }
        token=bytes.map{String(format:"%02x",$0)}.joined()
        let chosen=store.clips.filter{selected.contains($0.id) && Self.eligible($0)}
        scope=Set(chosen.map(\.id));snapshots.removeAll()
        for clip in chosen {capture(clip)}
        self.store=store;store.phoneSharingActive=true;store.phoneSharedIDs=scope
        expires=Date().addingTimeInterval(allowDownload ? 480 : 180)
        generation=UUID()
        let current=generation
        do {
            let tcpOptions=NWProtocolTCP.Options()
            tcpOptions.noDelay=true
            let parameters=NWParameters(tls:nil,tcp:tcpOptions)
            parameters.requiredLocalEndpoint = .hostPort(host:NWEndpoint.Host(ip),port:.any)
            let server=try NWListener(using:parameters)
            listener=server;active=true;notice=""
            server.stateUpdateHandler={ [weak self,weak server] state in
                guard let self=self,self.generation==current else {return}
                switch state {
                case .ready:
                    if let port=server?.port {
                        if self.effectiveMode == .internet { self.startTunnel(port:port.rawValue,current:current,allowDownload:allowDownload) }
                        else {let host=ip.contains(":") ? "[\(ip)]":ip;self.address="http://\(host):\(port.rawValue)/#\(self.token)";self.scheduleExpiry(current)}
                    }
                case .failed(let error):
                    if self.effectiveMode == .internet && self.address.isEmpty {self.internetFailed(error.localizedDescription,current:current)}
                    else {self.stop();self.notice=error.localizedDescription}
                default:break
                }
            }
            server.newConnectionHandler={ [weak self] c in
                guard let self=self,self.active,self.generation==current,self.connections.count<40 else {c.cancel();return}
                let id=UUID();self.connections[id]=c
                c.stateUpdateHandler={ [weak self] state in
                    switch state {case .failed, .cancelled:self?.close(id);default:break}
                }
                c.start(queue:.main)
                self.read(c,id,Data())
                self.lastActivity[id]=Date();self.checkIdle(id)
            }
            server.start(queue:.main)
            startExpiryTimer(current)
            // Bound listener setup independently from Cloudflared download.
            DispatchQueue.main.asyncAfter(deadline:.now()+8){[weak self] in
                guard let self,self.generation==current,self.active,self.address.isEmpty,self.cloudStage==nil else{return}
                let reason=store.local("Không khởi tạo được kết nối. Thử lại.","Connection setup timed out. Retry.")
                if self.effectiveMode == .internet {self.internetFailed(reason,current:current)}
                else {self.stop();self.notice=reason}
            }

        } catch {stop();notice=error.localizedDescription}
    }
    private func startExpiryTimer(_ current:UUID){
        expiryTimer?.invalidate()
        lastTimerTick=Date()
        let timer=Timer(timeInterval:1,repeats:true){[weak self] _ in
            guard let self,self.active,self.generation==current else{return}
            let now=Date()
            let gap=self.lastTimerTick.map{now.timeIntervalSince($0)} ?? 0
            self.lastTimerTick=now
            if !self.isUnexpired {self.stop();self.notice="Phiên đã hết hạn. / Session expired.";return}
            self.pruneConnectedDevices(now:now)
            if gap>=60 {
                self.handleDidWake()
                return
            }
            if let pending=self.upload,self.active,now.timeIntervalSince(pending.lastActivity)>=90 {
                pending.abandonForReplacement();self.upload=nil
            }
        }
        expiryTimer=timer;RunLoop.main.add(timer,forMode:.common)
    }
    private func scheduleExpiry(_ current:UUID){
        guard active,generation==current else{return}
        expires=durationMinutes==0 ? nil : Date().addingTimeInterval(Double(durationMinutes)*60)
        startExpiryTimer(current)
    }
    // A LAN fallback is a new sharing session with a fresh bearer and explicit
    // authorization for unencrypted local HTTP. Never silently widen exposure.
    private func internetFailed(_ reason:String,current:UUID) {
        guard generation==current,active,effectiveMode == .internet,address.isEmpty,let owner=store else{return}
        let fallback=OCPQuickTunnel.mayFallback(allowed:allowLocalFallback,localIP:Self.privateIP())
        stop()
        if fallback {
            mode = .local
            setConsent(false);setConsent(true)
            start(owner)
            if active {notice=reason+" · "+owner.local("Đang chuyển sang nội bộ.","Switching to local.")}
        } else {
            // Keep the selected Internet mode and consent; retry does not require
            // selecting every clipboard item or changing network permissions again.
            mode = .internet
            connectionFailed=true
            notice=reason
        }
    }
    func retryConnection(_ owner:Store) {
        // Repeated clicks must not discard a healthy tunnel awaiting DNS.
        guard address.isEmpty,!active,connectionFailed,consent else{return}
        let previous=effectiveMode,download=downloadAuthorized
        stop();mode=previous;setConsent(true);start(owner,allowDownload:download)
    }
    private func startTunnel(port:UInt16,current:UUID,allowDownload:Bool) {
        notice="";cloudStage = .checking;downloadedBytes=0;downloadTotal=0
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("ocp-tunnel-"+UUID().uuidString,isDirectory:true)
        do {try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])}
        catch {internetFailed(error.localizedDescription,current:current);return}
        tunnelDirectory=directory
        tunnelTask=Task { @MainActor [weak self] in
            guard let self=self else{return}
            do {
                let executable=try await OCPQuickTunnel.prepare(directory,allowDownload:allowDownload,stage:{[weak self] stage in
                    guard let self,self.generation==current,self.active else{return}
                    self.cloudStage=stage
                },progress:{[weak self] received,total in
                    DispatchQueue.main.async{
                        guard let self,self.generation==current,self.active,self.cloudStage == .downloading else{return}
                        self.downloadedBytes=received;self.downloadTotal=total
                    }
                })
                try Task.checkCancellation()
                guard self.active,self.generation==current else{return}
                let origin=URL(string:"http://127.0.0.1:\(port)")!
                let originProbe=origin.appendingPathComponent("ocp-health").appendingPathComponent(current.uuidString)
                let probeSession=OCPQuickTunnel.probeSession()
                defer{probeSession.invalidateAndCancel()}
                self.notice=self.store?.local("Đang kiểm tra máy chủ nội bộ…","Checking local origin…") ?? "Checking local origin…"
                let (originBody,originResponse)=try await probeSession.data(from:originProbe)
                guard OCPQuickTunnel.isReady(originBody,originResponse,expected:originProbe,id:current) else{
                    throw OCPQuickTunnel.error(self.store?.local("Máy chủ nội bộ không phản hồi đúng. Không mở đường hầm.","Local origin health check failed. Tunnel not opened.") ?? "Local origin health check failed.")
                }
                try Task.checkCancellation()
                guard self.active,self.generation==current else{return}
                self.cloudStage = .connecting
                self.connectingSince=Date()
                let budget=OCPQuickTunnel.connectionBudget(allowed:self.allowLocalFallback,localIP:Self.privateIP())
                self.connectionBudget=budget
                let totalDeadline=Date().addingTimeInterval(budget)
                var diagnostic=""
                let attempts=OCPQuickTunnel.transports(preferred:UserDefaults.standard.string(forKey:OCPQuickTunnel.preferredTransportKey))
                // This independent bound cancels the in-flight probe and process.
                DispatchQueue.main.asyncAfter(deadline:.now()+budget){[weak self] in
                    guard let self,self.generation==current,self.active,self.address.isEmpty else{return}
                    let message=self.store?.local("HTTPS chưa sẵn sàng sau \(Int(budget)) giây.","HTTPS not ready after \(Int(budget)) seconds.") ?? "HTTPS connection timed out."
                    self.internetFailed(message+" · "+self.notice,current:current)
                }
                for (index,transport) in attempts.enumerated() {
                    try Task.checkCancellation()
                    guard self.active,self.generation==current,Date()<totalDeadline else{break}
                    let log=directory.appendingPathComponent("tunnel-\(transport).log")
                    guard FileManager.default.createFile(atPath:log.path,contents:nil,attributes:[.posixPermissions:0o600]) else {throw OCPQuickTunnel.error("Cannot create tunnel log.")}
                    let handle=try FileHandle(forWritingTo:log)
                    let process=Process()
                    process.executableURL=URL(fileURLWithPath:"/bin/bash")
                    process.arguments=["-c",OCPQuickTunnel.watchdog,"ocp-tunnel",String(ProcessInfo.processInfo.processIdentifier),executable.path,origin.absoluteString,transport]
                    process.currentDirectoryURL=directory
                    // Do not reuse or modify the user's Cloudflare configuration.
                    var env=ProcessInfo.processInfo.environment
                    for key in Array(env.keys) where key.hasPrefix("TUNNEL_") || key.hasPrefix("CLOUDFLARED_") {env.removeValue(forKey:key)}
                    env["HOME"]=directory.path;env["XDG_CONFIG_HOME"]=directory.path
                    process.environment=env
                    process.standardOutput=handle;process.standardError=handle
                    process.terminationHandler={ [weak self] ended in
                        try? handle.close()
                        DispatchQueue.main.async {
                            guard let self=self,self.generation==current,self.active,self.tunnel === ended,!self.address.isEmpty else{return}
                            let reason=OCPQuickTunnel.failureReason(log,vietnamese:self.store?.language=="vi")
                            self.stop();self.notice=reason
                        }
                    }
                    do{try process.run()}catch{try? handle.close();throw error}
                    self.tunnel=process
                    let transportLabel=transport=="http2" ? "HTTP/2" : "QUIC"
                    let attemptStarted=Date()
                    let hasAlternative=index+1<attempts.count
                    self.notice=(self.store?.local("Đang tạo đường dẫn HTTPS…","Creating HTTPS link…") ?? "Creating HTTPS link…")+" · "+transportLabel
                    var discoveredURL:URL?
                    var lastProbeStatus:Int?
                    var lastProbeError:Int?
                    var edgeRegistered=false
                    var hostnameDiscoveredAt:Date?
                    var publicDNSState:OCPQuickTunnel.PublicDNS = .unavailable
                    var publicDNSIP:String?
                    var nextDNSCheck=Date.distantPast
                    var dnsFailureSince:Date?
                    var refreshHostname=false
                    while Date()<totalDeadline && process.isRunning {
                        try Task.checkCancellation()
                        guard self.generation==current,self.active else{return}
                        if (discoveredURL==nil || !edgeRegistered),
                           let data=try? Data(contentsOf:log,options:.mappedIfSafe),
                           let text=String(data:data.suffix(1_000_000),encoding:.utf8){
                            if discoveredURL==nil {
                                discoveredURL=OCPQuickTunnel.publicURL(text)
                                if discoveredURL != nil {hostnameDiscoveredAt=Date()}
                            }
                            edgeRegistered=edgeRegistered || OCPQuickTunnel.registered(text)
                        }
                        if OCPQuickTunnel.shouldSwitchTransport(elapsed:Date().timeIntervalSince(attemptStarted),registered:edgeRegistered,hasURL:discoveredURL != nil,dnsPending:OCPQuickTunnel.dnsFailure(lastProbeError),hasAlternative:hasAlternative){break}
                        if let publicURL=discoveredURL,let host=publicURL.host,let discoveredAt=hostnameDiscoveredAt {
                            let hostnameAge=Date().timeIntervalSince(discoveredAt)
                            // Do not ask the system resolver immediately after the hostname is minted.
                            if !edgeRegistered && hostnameAge<2 {
                                try await Task.sleep(nanoseconds:200_000_000)
                                continue
                            }
                            if (publicDNSState != .ready || publicDNSIP == nil) && Date()>=nextDNSCheck {
                                let (state,ip)=await OCPQuickTunnel.publicDNSResult(host,session:probeSession)
                                publicDNSState=state;if let ip{publicDNSIP=ip}
                                nextDNSCheck=Date().addingTimeInterval(1)
                                try Task.checkCancellation()
                                guard self.generation==current,self.active,process.isRunning,Date()<totalDeadline else{break}
                            }
                            if OCPQuickTunnel.waitForPublicDNS(publicDNSState,elapsed:Date().timeIntervalSince(discoveredAt)) {
                                self.notice=(self.store?.local("Đang chờ DNS công cộng sẵn sàng…","Waiting for public DNS…") ?? "Waiting for public DNS…")+" · "+transportLabel
                                try await Task.sleep(nanoseconds:350_000_000)
                                continue
                            }
                            let probe=publicURL.appendingPathComponent("ocp-health").appendingPathComponent(current.uuidString)
                            var request=URLRequest(url:probe,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:OCPQuickTunnel.probeTimeout)
                            request.httpMethod="GET"
                            request.setValue("no-cache, no-store",forHTTPHeaderField:"Cache-Control")
                            do {
                                let (body,response)=try await probeSession.data(for:request)
                                lastProbeStatus=(response as? HTTPURLResponse)?.statusCode
                                lastProbeError=nil;dnsFailureSince=nil
                                if OCPQuickTunnel.isReady(body,response,expected:probe,id:current) {
                                    guard self.generation==current,self.active,process.isRunning,Date()<totalDeadline else{return}
                                    UserDefaults.standard.set(transport,forKey:OCPQuickTunnel.preferredTransportKey)
                                    self.address=publicURL.absoluteString.trimmingCharacters(in:CharacterSet(charactersIn:"/"))+"/#"+self.token
                                    self.scheduleExpiry(current)
                                    self.cloudStage=nil;self.connectingSince=nil;self.notice="";return
                                }
                            } catch {lastProbeError=(error as NSError).code;lastProbeStatus=nil}
                            guard self.generation==current,self.active else{return}
                            if OCPQuickTunnel.dnsFailure(lastProbeError),publicDNSState == .ready,let ip=publicDNSIP,
                               await OCPQuickTunnel.probeViaResolvedIP(probe:probe,host:host,ip:ip,id:current) {
                                guard self.generation==current,self.active,process.isRunning,Date()<totalDeadline else{return}
                                UserDefaults.standard.set(transport,forKey:OCPQuickTunnel.preferredTransportKey)
                                self.address=publicURL.absoluteString.trimmingCharacters(in:CharacterSet(charactersIn:"/"))+"/#"+self.token
                                self.scheduleExpiry(current)
                                self.cloudStage=nil;self.connectingSince=nil;self.notice="";return
                            }
                            guard self.generation==current,self.active else{return}
                            let detail=lastProbeStatus.map{"HTTP \($0)"} ?? lastProbeError.map{"URLSession \($0)"} ?? "HTTPS"
                            if OCPQuickTunnel.dnsFailure(lastProbeError) {
                                if dnsFailureSince==nil {dnsFailureSince=Date()}
                                if publicDNSState == .ready {
                                    self.notice=(self.store?.local("DNS công cộng đã sẵn sàng; DNS hệ thống chưa phân giải được…","Public DNS ready; system DNS still cannot resolve…") ?? "System DNS pending…")+" · "+transportLabel+" · "+detail
                                    if OCPQuickTunnel.shouldRefreshHostname(publicDNS:publicDNSState,systemDNSFailureFor:Date().timeIntervalSince(dnsFailureSince ?? Date()),hasAlternative:hasAlternative) {
                                        refreshHostname=true;break
                                    }
                                } else {
                                    self.notice=(self.store?.local("Đang chờ DNS; chưa xác nhận được bản ghi công cộng…","Waiting for DNS; public record not confirmed…") ?? "Waiting for DNS…")+" · "+transportLabel+" · "+detail
                                }
                            } else {
                                dnsFailureSince=nil
                                self.notice=(self.store?.local("Đang xác minh kết nối HTTPS…","Verifying HTTPS connection…") ?? "Verifying HTTPS connection…")+" · "+transportLabel+" · "+detail
                            }
                        }
                        try await Task.sleep(nanoseconds:OCPQuickTunnel.dnsFailure(lastProbeError) ? 750_000_000 : 200_000_000)
                    }
                    guard self.generation==current,self.active else{return}
                    let reason=OCPQuickTunnel.failureReason(log,vietnamese:self.store?.language=="vi",timedOut:true)
                    let detail=lastProbeStatus.map{"HTTP \($0)"} ?? lastProbeError.map{"URLSession \($0)"} ?? (discoveredURL == nil ? "No tunnel URL" : "No health response")
                    diagnostic=reason+" · "+transportLabel+" · "+detail
                    // Retire this transport before the next one; its exit must not
                    // stop a replacement session. Keep the same local origin.
                    if self.tunnel === process {self.tunnel=nil}
                    if process.isRunning {process.terminate()}
                    if hasAlternative,Date()<totalDeadline {
                        let next=attempts[index+1]=="http2" ? "HTTP/2" : "QUIC"
                        let transition=refreshHostname
                            ? (self.store?.local("DNS hệ thống vẫn lỗi. Đang tạo địa chỉ mới…","System DNS still failing. Creating a new address…") ?? "Creating a new address…")
                            : (self.store?.local("Đường hầm chưa kết nối. Đang thử giao thức khác…","Tunnel not connected. Trying another transport…") ?? "Trying another transport…")
                        self.notice=transition+" · "+next+" · "+detail
                        // Do not leave two processes exposing the same origin.
                        let retireDeadline=Date().addingTimeInterval(2)
                        while process.isRunning && Date()<retireDeadline {
                            try await Task.sleep(nanoseconds:100_000_000)
                        }
                        if process.isRunning {self.tunnel=process;throw OCPQuickTunnel.error(diagnostic)}
                    }
                }
                throw OCPQuickTunnel.error(diagnostic.isEmpty ? "HTTPS connection timed out." : diagnostic)
            } catch {
                if self.generation==current {self.internetFailed(error.localizedDescription,current:current)}
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+(allowDownload ? 360 : 30)){[weak self] in
            guard let self,self.generation==current,self.address.isEmpty,self.active,self.cloudStage != .connecting else{return}
            let reason=self.store?.local("Chuẩn bị Cloudflared quá thời gian. Thử lại hoặc chọn Nội bộ.","Cloudflared preparation timed out. Retry or use Local.") ?? "Cloudflared preparation timed out."
            self.internetFailed(reason,current:current)
        }
    }
    func stop() {
        generation=UUID();cloudStage=nil;connectingSince=nil;connectionFailed=false;downloadedBytes=0;downloadTotal=0
        expiryTimer?.invalidate();expiryTimer=nil;expires=Date.distantPast
        listener?.cancel();listener=nil
        for connection in connections.values {connection.cancel()}
        store?.phoneSharingActive=false;store?.phoneSharedIDs.removeAll()
        upload?.abandonForReplacement()
        connections.removeAll();lastActivity.removeAll();continuedRequests.removeAll();pendingHTTPBytes.removeAll();downloadTickets.removeAll();thumbnailCache.removeAllObjects();upload=nil;retiredSelectionFloor=0;recoverySelectionFloor.removeAll();recoverySelectionOwner.removeAll();seenUploadRequests.removeAll();latestUploadSelection.removeAll();latestUploadSelectionID.removeAll();completedUploads.removeAll();completedUploadReports.removeAll();scope.removeAll();snapshots.removeAll();token="";address="";active=false;store=nil
        connected=false;connectedDeviceMap.removeAll();connectedDeviceLastSeen.removeAll();connectedDevices=[]
        wakeCheckTask?.cancel();wakeCheckTask=nil;lastTimerTick=nil
        tunnelTask?.cancel();tunnelTask=nil
        if let process=tunnel {
            if process.isRunning {process.terminate()}
            let directory=tunnelDirectory
            DispatchQueue.global(qos:.utility).async {
                process.waitUntilExit()
                if let directory=directory {try? FileManager.default.removeItem(at:directory)}
            }
        } else if let directory=tunnelDirectory {try? FileManager.default.removeItem(at:directory)}
        tunnel=nil;tunnelDirectory=nil
    }
    private func close(_ id:UUID) {
        guard let connection=connections.removeValue(forKey:id) else{return}
        continuedRequests.remove(id);pendingHTTPBytes.removeValue(forKey:id);lastActivity.removeValue(forKey:id);connection.cancel()
    }
    private func checkIdle(_ id:UUID){
        DispatchQueue.main.asyncAfter(deadline:.now()+30){[weak self] in
            guard let self,let last=self.lastActivity[id],self.connections[id] != nil else{return}
            if Date().timeIntervalSince(last)>=60{self.close(id)}else{self.checkIdle(id)}
        }
    }
    private func read(_ c:NWConnection,_ id:UUID,_ data:Data) {
        guard active,isUnexpired,connections[id] != nil else {close(id);return}
        if !data.isEmpty {parseHTTP(c,id,data);return}
        receiveHTTP(c,id,data)
    }
    private func receiveHTTP(_ c:NWConnection,_ id:UUID,_ data:Data){
        c.receive(minimumIncompleteLength:1,maximumLength:262144){[weak self] chunk,_,done,error in
            guard let self=self,self.connections[id] != nil else{return}
            var all=data
            if let chunk=chunk {all.append(chunk);self.lastActivity[id]=Date()}
            self.parseHTTP(c,id,all,ended:done || error != nil)
        }
    }

    private func parseHTTP(_ c:NWConnection,_ id:UUID,_ all:Data,ended:Bool=false){
            if all.count>self.maxBody+262144 {self.reply(c,id,413,"text/plain",Data());return}
            if let boundary=all.range(of:Data("\r\n\r\n".utf8)) {
                guard boundary.lowerBound<=16384,let head=String(data:all[..<boundary.lowerBound],encoding:.utf8) else {self.reply(c,id,400,"text/plain",Data());return}
                let lines=head.components(separatedBy:"\r\n")
                let request=(lines.first ?? "").split(separator:" ")
                guard request.count==3 else {self.reply(c,id,400,"text/plain",Data());return}
                var headers:[String:String]=[:]
                for line in lines.dropFirst(){
                    guard let colon=line.firstIndex(of:":") else {self.reply(c,id,400,"text/plain",Data());return}
                    let key=line[..<colon].lowercased()
                    let value=line[line.index(after:colon)...].trimmingCharacters(in:.whitespaces)
                    guard !key.isEmpty,key.utf8.allSatisfy({(97...122).contains($0)||(48...57).contains($0)||"!#$%&'*+-.^_`|~".utf8.contains($0)}),
                          !value.utf8.contains(where:{$0<32 && $0 != 9 || $0==127}) else{self.reply(c,id,400,"text/plain",Data());return}
                    guard headers[key]==nil else{self.reply(c,id,400,"text/plain",Data());return}
                    headers[key]=value
                }
                let transfer=headers["transfer-encoding"]?.lowercased()
                guard transfer==nil || (transfer=="chunked" && headers["content-length"]==nil) else{self.problem(c,id,400,"invalid_framing");return}
                let lengthText=headers["content-length"] ?? "0"
                guard !lengthText.isEmpty,lengthText.utf8.allSatisfy({(48...57).contains($0)}) else{self.problem(c,id,400,"invalid_framing");return}
                let length=Int(lengthText) ?? -1
                let method=String(request[0]),path=String(request[1])
                let pathParts=path.split(separator:"/")
                let streamingTarget:(OCPPhoneUpload,Int64)?
                if method=="POST",transfer==nil,pathParts.count==3,pathParts[0]=="upload",
                   let segOffset=Int64(pathParts[2]),segOffset>=0,
                   headers["authorization"]=="Bearer "+self.token,!self.token.isEmpty,
                   let pending=self.upload,pending.streaming,UUID(uuidString:String(pathParts[1]))==pending.id,
                   (pending.ownerDeviceID==nil || pending.belongsToDevice(Self.validDeviceIdentifier(headers["x-ocp-device-id"]))) {
                    streamingTarget=(pending,segOffset)
                }else{streamingTarget=nil}
                let bodyLimit=streamingTarget != nil ? 32*1024*1024 : self.maxBody
                guard length>=0,length<=bodyLimit else{self.problem(c,id,length>bodyLimit ? 413:400,"invalid_framing");return}
                if let expect=headers["expect"]{
                    guard expect.lowercased()=="100-continue",headers["authorization"]=="Bearer "+self.token,!self.token.isEmpty else{self.problem(c,id,417,"invalid_framing");return}
                    if self.continuedRequests.insert(id).inserted{
                        c.send(content:Data("HTTP/1.1 100 Continue\r\n\r\n".utf8),completion:.contentProcessed{[weak self] err in if err != nil{self?.close(id)}})
                    }
                }
                if transfer=="chunked"{
                    switch OCPHTTPBody.chunked(Data(all[boundary.upperBound...]),limit:self.maxBody){
                    case .complete(let body,let consumed):
                        let end=boundary.upperBound+consumed
                        if end<all.endIndex {self.pendingHTTPBytes[id]=Data(all[end...])}
                        self.route(c,id,method,path,headers,body);return
                    case .invalid:self.problem(c,id,400,"invalid_framing");return
                    case .tooLarge:self.problem(c,id,413,"invalid_framing");return
                    case .incomplete:break
                    }
                }else if all.count-boundary.upperBound>=length{
                    let end=boundary.upperBound+length
                    let body=Data(all[boundary.upperBound..<end])
                    if end<all.endIndex {self.pendingHTTPBytes[id]=Data(all[end...])}
                    self.route(c,id,method,path,headers,body);return
                }else{
                    guard !ended else{self.close(id);return}
                    if let (pending,segOffset)=streamingTarget{
                        self.receiveStreamingUploadBody(c,id,pending,segOffset,length,headers,Data(all[boundary.upperBound...]));return
                    }
                    self.receiveFixedHTTPBody(c,id,method,path,headers,Data(all[boundary.upperBound...]),length);return
                }
            } else if all.count>16384 {self.reply(c,id,400,"text/plain",Data());return}
            if ended {self.close(id)} else {self.receiveHTTP(c,id,all)}
    }
    // Direct streaming path for 16–32 MiB segments: writes every received TCP
    // chunk straight to positional pwrite off-main with zero full-segment RAM copy.
    private func receiveStreamingUploadBody(_ c:NWConnection,_ id:UUID,_ pending:OCPPhoneUpload,_ offset:Int64,_ length:Int,_ headers:[String:String],_ first:Data){
        switch pending.beginStreamSegment(offset:offset,length:length){
        case .reject(let status):
            self.problem(c,id,status,status==429 ? "receiver_busy":"segment_failed");return
        case .duplicate:
            self.receiveFixedHTTPBody(c,id,"POST","/upload/\(pending.id.uuidString)/\(offset)",headers,first,length);return
        case .stream(let writer):
            var written=0
            var writeFailed=false
            if !first.isEmpty{
                pending.recordPayload(first.count,connection:id)
                pending.writeStreamSlice(writer,data:first,offset:offset){writeFailed=true}
                written=first.count
            }
            func finish(){
                pending.finishStreamSegment(offset:offset,length:length,failed:writeFailed){[weak self] status in
                    guard let self,self.upload === pending,self.connections[id] != nil else{return}
                    if status==200 {self.reply(c,id,200,"text/plain",Data(String(offset+Int64(length)).utf8),keepAlive:headers["connection"]?.lowercased() != "close")}
                    else{self.problem(c,id,status,"segment_failed")}
                }
            }
            func pump(){
                guard self.connections[id] != nil,self.active,self.isUnexpired,self.upload === pending else{
                    pending.abortStreamSegment(offset:offset);self.close(id);return
                }
                let left=length-written
                if left==0 {finish();return}
                c.receive(minimumIncompleteLength:min(left,65536),maximumLength:min(left,1024*1024)){[weak self] chunk,_,done,error in
                    guard let self,self.connections[id] != nil,self.upload === pending else{
                        pending.abortStreamSegment(offset:offset);return
                    }
                    if let chunk,!chunk.isEmpty{
                        let sliceOffset=offset+Int64(written)
                        written+=chunk.count
                        self.lastActivity[id]=Date()
                        pending.recordPayload(chunk.count,connection:id)
                        if !writeFailed{pending.writeStreamSlice(writer,data:chunk,offset:sliceOffset){writeFailed=true}}
                    }
                    if written==length {finish();return}
                    guard !done,error==nil,written<length else{
                        pending.abortStreamSegment(offset:offset);self.close(id);return
                    }
                    pump()
                }
            }
            pump()
        }
    }
    // Header parsing is complete. Accumulate exactly the advertised body; TCP
    // bytes for a subsequent keep-alive request stay in Network.framework.
    private func receiveFixedHTTPBody(_ c:NWConnection,_ id:UUID,_ method:String,_ path:String,_ headers:[String:String],_ first:Data,_ length:Int){
        var body=Data()
        body.reserveCapacity(length)
        body.append(first)
        let parts=path.split(separator:"/")
        let measuring:OCPPhoneUpload?
        if method=="POST",parts.count==3,parts[0]=="upload",Int64(parts[2]) != nil,
           headers["authorization"]=="Bearer "+token,!token.isEmpty,
           let pending=upload,UUID(uuidString:String(parts[1]))==pending.id,
           (pending.ownerDeviceID==nil || pending.belongsToDevice(Self.validDeviceIdentifier(headers["x-ocp-device-id"]))) {
            measuring=pending;pending.recordPayload(first.count,connection:id)
        }else{measuring=nil}
        func pump(){
            guard self.connections[id] != nil,self.active,self.isUnexpired else{self.close(id);return}
            let left=length-body.count
            if left==0 {self.route(c,id,method,path,headers,body,payloadRecorded:measuring != nil);return}
            c.receive(minimumIncompleteLength:min(left,65536),maximumLength:min(left,1024*1024)){[weak self] chunk,_,done,error in
                guard let self,self.connections[id] != nil else{return}
                if let chunk{body.append(chunk);self.lastActivity[id]=Date();if let measuring,self.upload === measuring{measuring.recordPayload(chunk.count,connection:id)}}
                if body.count==length{self.route(c,id,method,path,headers,body,payloadRecorded:measuring != nil);return}
                guard !done,error==nil,body.count<length else{self.close(id);return}
                pump()
            }
        }
        pump()
    }
    private func list(_ store:Store)->[Item] {
        store.clips.compactMap{clip in
            guard scope.contains(clip.id),let snapshot=snapshots[clip.id],snapshot.updated==clip.updated else{return nil}
            let assets=snapshot.assets.enumerated().map{i,a in
                AssetInfo(index:i,name:a.name,mime:a.mime,format:a.format,size:a.size,preview:a.preview,mediaKind:a.mediaKind)
            }
            return Item(id:clip.id,title:String(clip.summary.prefix(180)),kind:clip.kind,app:clip.app,text:String(clip.text.prefix(maxText)),revision:snapshot.revision,editable:OCPPhoneTransfer.editable(clip),assets:assets,omitted:snapshot.omitted)
        }
    }
    private func problem(_ c:NWConnection,_ id:UUID,_ status:Int,_ code:String){
        let data=(try? JSONEncoder().encode(["code":code])) ?? Data()
        reply(c,id,status,"application/json",data)
    }
    private func route(_ c:NWConnection,_ id:UUID,_ method:String,_ path:String,_ headers:[String:String],_ body:Data,payloadRecorded:Bool=false) {
        guard active,isUnexpired,let store=store else {reply(c,id,403,"text/plain",Data());return}
        // Probe only this session's origin. No clipboard data, token, or approval state is exposed.
        if effectiveMode == .internet && method=="GET" && path==OCPQuickTunnel.healthPath(generation){
            reply(c,id,200,"text/plain",OCPQuickTunnel.healthBody(generation));return
        }
        if method=="GET" && path=="/" {reply(c,id,200,"text/html; charset=utf-8",Data(Self.page.utf8));return}
        // Browser downloads use short-lived one-time capabilities issued only
        // from the authenticated API, never the session token in a URL.
        if method=="GET",path.hasPrefix("/download/") {
            let parts=path.split(separator:"/")
            guard parts.count==2,let key=UUID(uuidString:String(parts[1])),
                  let ticket=downloadTickets.removeValue(forKey:key),Date()<ticket.expires,
                  let asset=sharedAsset(store,ticket.clip,ticket.index,revision:ticket.revision) else{reply(c,id,403,"text/plain",Data());return}
            replyAsset(c,id,asset,attachment:true);return
        }
        guard headers["authorization"]=="Bearer "+token,!token.isEmpty else{reply(c,id,403,"text/plain",Data());return}
        // The explicit start consent and valid per-session bearer authorize this request.
        connected=true;recordConnectedDevice(headers)
        if method=="GET",path=="/session" {
            guard let data=try? JSONEncoder().encode(SessionStatus(seconds:remainingSeconds,minutes:String(durationMinutes),destination:destinationPreference(headers["x-ocp-device-id"]))) else{reply(c,id,500,"text/plain",Data());return}
            reply(c,id,200,"application/json",data);return
        }
        if method=="GET",path.hasPrefix("/thumbnail/") {
            let parts=path.split(separator:"/")
            guard parts.count==3,let key=UUID(uuidString:String(parts[1])),let index=Int(parts[2]),
                  let asset=sharedAsset(store,key,index),asset.preview,let snapshot=snapshots[key] else{reply(c,id,404,"text/plain",Data());return}
            let cacheKey="\(generation.uuidString):\(key.uuidString):\(snapshot.revision):\(index)" as NSString
            if let cached=thumbnailCache.object(forKey:cacheKey){
                reply(c,id,200,"image/png",cached as Data);return
            }
            guard thumbnailGenerationCount<2 else{reply(c,id,503,"text/plain",Data());return}
            thumbnailGenerationCount+=1
            let current=generation,revision=snapshot.revision
            thumbnailCache.totalCostLimit=24*1024*1024
            thumbnailQueue.async{[weak self] in
                let data=autoreleasepool{OCPPhoneTransfer.thumbnail(asset)}
                DispatchQueue.main.async{[weak self] in
                    guard let self else{return}
                    self.thumbnailGenerationCount=max(0,self.thumbnailGenerationCount-1)
                    guard self.generation==current,self.active,self.isUnexpired,self.connections[id] != nil,
                          let store=self.store,self.sharedAsset(store,key,index,revision:revision) != nil else{self.close(id);return}
                    guard let data else{self.reply(c,id,404,"text/plain",Data());return}
                    self.thumbnailCache.setObject(data as NSData,forKey:cacheKey,cost:data.count)
                    self.reply(c,id,200,"image/png",data)
                }
            };return
        }
        if (method=="GET" || method=="POST"),path.hasPrefix("/asset/"){
            let parts=path.split(separator:"/")
            guard parts.count==3,let key=UUID(uuidString:String(parts[1])),let index=Int(parts[2]),
                  let asset=sharedAsset(store,key,index),let snapshot=snapshots[key] else{reply(c,id,404,"text/plain",Data());return}
            if method=="POST" {
                downloadTickets=downloadTickets.filter{$0.value.expires>Date()}
                guard downloadTickets.count<32 else{reply(c,id,409,"text/plain",Data());return}
                let ticket=UUID()
                downloadTickets[ticket]=DownloadTicket(clip:key,index:index,revision:snapshot.revision,expires:Date().addingTimeInterval(120))
                reply(c,id,200,"text/plain",Data(ticket.uuidString.utf8));return
            }
            replyAsset(c,id,asset,attachment:false);return
        }
        if method=="GET" && path.hasPrefix("/upload/") {
            let parts=path.split(separator:"/")
            guard parts.count==3,(parts[2]=="status" || parts[2]=="metrics"),let key=UUID(uuidString:String(parts[1])) else{reply(c,id,404,"text/plain",Data());return}
            let device=Self.validDeviceIdentifier(headers["x-ocp-device-id"])
            if parts[2]=="metrics",let completed=completedUploadReports[key] {
                guard completed.owner==nil || completed.owner==device else{problem(c,id,409,"session_conflict");return}
                reply(c,id,200,"application/json",(try? JSONSerialization.data(withJSONObject:completed.report)) ?? Data());return
            }
            guard let pending=upload,pending.id==key else{reply(c,id,404,"text/plain",Data());return}
            guard pending.ownerDeviceID==nil || pending.belongsToDevice(device) else{problem(c,id,409,"session_conflict");return}
            pending.touchUpload()
            if parts[2]=="metrics"{reply(c,id,200,"application/json",(try? JSONSerialization.data(withJSONObject:pending.transferReport(activeConnectionCount:pending.activePayloadConnectionCount(Set(connections.keys))))) ?? Data(),keepAlive:headers["connection"]?.lowercased() != "close");return}
            reply(c,id,200,"text/plain",Data(String(pending.received).utf8),keepAlive:headers["connection"]?.lowercased() != "close");return
        }
        if method=="POST" && path.hasPrefix("/upload/") {
            let parts=path.split(separator:"/")
            if parts.count==2 && parts[1]=="preference" {
                guard body.isEmpty,
                      let device=Self.validDeviceIdentifier(headers["x-ocp-device-id"]),
                      let destination=Self.validUploadDestination(headers["x-ocp-destination"]),
                      setDestinationPreference(device,destination) else{problem(c,id,400,"invalid_preference");return}
                reply(c,id,200,"text/plain",Data(destination.utf8));return
            }
            if parts.count==2 && parts[1]=="capabilities" {
                let capability:[String:Any]=["version":2,"parallelSegments":true,"streamingSegments":false,"streamChunkBytes":33554432,"iosStreamChunkBytes":16777216,"maxConnections":min(8,OCPPhoneUpload.maxLanes),"chunkBytes":4194304,"receiverBufferBytes":OCPPhoneUpload.receiverBufferLimit,"segmentIntegrity":false]
                reply(c,id,200,"application/json",(try? JSONSerialization.data(withJSONObject:capability)) ?? Data(),keepAlive:headers["connection"]?.lowercased() != "close");return
            }
            if parts.count==2 && parts[1]=="start" {
                if let issue=store.phoneWriteIssue{problem(c,id,409,issue);return}
                guard let encoded=headers["x-ocp-filename"],encoded.utf8.count<2048,let name=encoded.removingPercentEncoding,
                      let size=Int64(headers["x-ocp-size"] ?? ""),size>=0,body.isEmpty else{problem(c,id,400,"invalid_file");return}
                let requestDeviceID=Self.validDeviceIdentifier(headers["x-ocp-device-id"])
                guard let requestDeviceID,let requestID=Self.validDeviceIdentifier(headers["x-ocp-request-id"]) else{problem(c,id,400,"invalid_device");return}
                let requestKey=requestDeviceID+":"+requestID
                guard let selection=Int64(headers["x-ocp-selection-generation"] ?? ""),selection>0 else{problem(c,id,400,"invalid_selection");return}
                guard let selectionID=Self.validDeviceIdentifier(headers["x-ocp-selection-id"]) else{problem(c,id,400,"invalid_selection");return}
                let parallelHeader=headers["x-ocp-parallel"]
                let requestedStreaming=parallelHeader=="3"
                let requestedParallel=parallelHeader=="2" || requestedStreaming
                let requestedSegmentBytes:Int64
                if requestedStreaming {
                    let parsed=Int64(headers["x-ocp-segment-bytes"] ?? "") ?? 33554432
                    guard parsed==16777216 || parsed==33554432 else{problem(c,id,400,"invalid_file");return}
                    requestedSegmentBytes=parsed
                }else{requestedSegmentBytes=4*1024*1024}
                let latest=latestUploadSelection[requestDeviceID] ?? 0
                let latestID=latestUploadSelectionID[requestDeviceID] ?? ""
                let sameSelection=selection==latest && selectionID==latestID
                let newerSelection=selection>latest || (selection==latest && selectionID>latestID)
                guard sameSelection || newerSelection else{problem(c,id,409,"stale_request");return}
                if let pending=upload {
                    if pending.belongsToDevice(requestDeviceID),pending.requestID==requestID,sameSelection {
                        guard pending.name==OCPPhoneTransfer.safeName(name),pending.size==size,pending.parallel==requestedParallel,pending.streaming==requestedStreaming,pending.segmentBytes==requestedSegmentBytes else{problem(c,id,409,"session_conflict");return}
                        reply(c,id,200,"text/plain",Data(pending.id.uuidString.utf8));return
                    }
                    guard !seenUploadRequests.contains(requestKey) else{problem(c,id,409,"stale_request");return}
                    let restart=headers["x-ocp-restart"]=="1"
                    let exactRestart=restart && sameSelection && UUID(uuidString:headers["x-ocp-restart-session"] ?? "")==pending.id
                    // A fresh explicit selection from any authenticated sharing client wins.
                    // Retries and fallback requests cannot replace an unrelated upload.
                    let freshSelection = !restart && newerSelection && headers["x-ocp-new-selection"]=="1"
                    guard freshSelection || (pending.belongsToDevice(requestDeviceID) && exactRestart) else{problem(c,id,409,"stale_request");return}
                    if freshSelection,let oldDevice=pending.ownerDeviceID,oldDevice != requestDeviceID {
                        latestUploadSelection[oldDevice]=max(latestUploadSelection[oldDevice] ?? 0,pending.selectionGeneration)
                        latestUploadSelectionID[oldDevice]=pending.selectionIdentity
                    }
                    // Closing the writer and draining streamIO also handles active segments.
                    // Late completions are scoped to the old upload object.
                    pending.abandonForReplacement();upload=nil
                } else {
                    guard !seenUploadRequests.contains(requestKey),headers["x-ocp-restart"] != "1" else{problem(c,id,409,"stale_request");return}
                }
                do{
                    let requestedDestination=Self.validUploadDestination(headers["x-ocp-destination"]) ?? destinationPreference(requestDeviceID) ?? "clipboard"
                    if headers["x-ocp-destination"] != nil { _=setDestinationPreference(requestDeviceID,requestedDestination) }
                    let root=try uploadDirectory(requestedDestination,store:store)
                    let pending=try OCPPhoneUpload(name:name,size:size,segmentBytes:requestedSegmentBytes,ownerDeviceID:requestDeviceID,requestID:requestID,root:root)
                    pending.selectionGeneration=selection;pending.selectionIdentity=selectionID;pending.parallel=requestedParallel;pending.streaming=requestedStreaming;pending.saveDestination=requestedDestination;pending.saveToDownloads=requestedDestination != "clipboard";seenUploadRequests.insert(requestKey);latestUploadSelection[requestDeviceID]=selection;latestUploadSelectionID[requestDeviceID]=selectionID;upload=pending
                    reply(c,id,200,"text/plain",Data(pending.id.uuidString.utf8))
                }catch{reply(c,id,507,"text/plain",Data())};return
            }
            guard parts.count==3,let key=UUID(uuidString:String(parts[1])) else{reply(c,id,404,"text/plain",Data());return}
            if parts[2]=="finish",body.isEmpty,completedUploads.contains(key) {
                // Idempotent finish: only the original device may retrieve its result.
                if let owner=completedUploadReports[key]?.owner,owner != Self.validDeviceIdentifier(headers["x-ocp-device-id"]){problem(c,id,409,"session_conflict");return}
            } else {
            guard let pending=upload,pending.id==key else{reply(c,id,404,"text/plain",Data());return}
            let sameOwner=pending.ownerDeviceID==nil || pending.belongsToDevice(Self.validDeviceIdentifier(headers["x-ocp-device-id"]))
            let cancelProof=Self.validDeviceIdentifier(headers["x-ocp-recovery-proof"])
            let recoverCancel=parts[2]=="cancel" && cancelProof != nil && cancelProof==pending.recoveryProof
            guard sameOwner || recoverCancel else{problem(c,id,409,"session_conflict");return}
            if parts[2]=="cancel" {
                pending.abandonForReplacement();upload=nil
                reply(c,id,200,"text/plain",Data());return
            }
            if parts[2]=="finish" {
                if pending.saveDestination=="clipboard",let issue=store.phoneWriteIssue{problem(c,id,409,issue);return}
                guard body.isEmpty,pending.received==pending.size else{problem(c,id,409,"incomplete_file");return}
                do{
                    try pending.finish()
                    if pending.saveDestination != "clipboard" {
                        let fm=FileManager.default
                        let directory=try uploadDirectory(pending.saveDestination,store:store)
                        let original=directory.appendingPathComponent(pending.name)
                        var destination=original
                        var suffix=1
                        while fm.fileExists(atPath:destination.path){
                            let ext=original.pathExtension
                            let stem=original.deletingPathExtension().lastPathComponent
                            destination=directory.appendingPathComponent(stem+" ("+String(suffix)+")"+(ext.isEmpty ? "" : "."+ext));suffix+=1
                        }
                        try fm.moveItem(at:pending.file,to:destination)
                        // Keep folder delivery direct-to-disk while exposing a native file URL
                        // in the Mac clipboard so Finder/apps can paste it immediately.
                        publishSavedFileURL(destination)
                        rememberCompletedUpload(pending)
                        upload=nil
                    } else {
                    guard let key=store.addPhoneFile(pending.name,staged:pending.file),let clip=store.clips.first(where:{$0.id==key}) else{upload=nil;reply(c,id,507,"text/plain",Data());return}
                    rememberCompletedUpload(pending)
                    upload=nil;scope.insert(key);capture(clip)
                    }
                }catch{upload=nil;reply(c,id,409,"text/plain",Data());return}
            }else{
                guard let offset=Int64(parts[2]),offset>=0 else{problem(c,id,400,"invalid_offset");return}
                if !payloadRecorded{pending.recordPayload(body.count,connection:id)}
                let length=body.count
                pending.appendSegment(body,offset:offset){[weak self] status in
                    guard let self,self.upload === pending,self.connections[id] != nil else{return}
                    if status==200 {self.reply(c,id,200,"text/plain",Data(String(offset+Int64(length)).utf8),keepAlive:headers["connection"]?.lowercased() != "close")}
                    else{self.problem(c,id,status,status==429 ? "receiver_busy":"segment_failed")}
                };return
            }
            }
        } else {
            guard path=="/api" else{reply(c,id,404,"text/plain",Data());return}
            if method=="POST" {
                guard body.count<=262144,let change=try? JSONDecoder().decode(Change.self,from:body) else {problem(c,id,400,"invalid_request");return}
                if change.action != "duration" && change.action != "stop",let issue=store.phoneWriteIssue{problem(c,id,409,issue);return}
                switch change.action {
                case "duration":
                    guard let value=change.text,setDuration(value) else {reply(c,id,400,"text/plain",Data());return}
                case "stop":
                    let current=generation
                    reply(c,id,200,"application/json",Data("{}".utf8)){[weak self] in
                        guard let self,self.generation==current else{return};self.stop()
                    };return
                case "add":
                    guard let text=change.text,!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,text.utf8.count<=maxText else{problem(c,id,400,"invalid_text");return}
                    guard let key=store.addPhoneText(text),let clip=store.clips.first(where:{$0.id==key}) else{problem(c,id,409,"save_failed");return}
                    scope.insert(key);capture(clip)
                case "edit","delete","rename":
                    guard let key=change.id,scope.contains(key),let clip=store.clips.first(where:{$0.id==key}),
                          let snapshot=snapshots[key],snapshot.updated==clip.updated,change.revision==snapshot.revision else {problem(c,id,409,"stale_item");return}
                    if change.action=="edit" {
                        guard OCPPhoneTransfer.editable(clip),let text=change.text,!text.isEmpty,text.utf8.count<=maxText,store.editText(key,text) else {reply(c,id,409,"text/plain",Data());return}
                    } else if change.action=="rename" {
                        guard let title=change.text,title.utf8.count<=800 else{reply(c,id,400,"text/plain",Data());return}
                        store.rename(key,title)
                    } else {store.phoneSharedIDs.remove(key);store.delete([key]);scope.remove(key);snapshots.removeValue(forKey:key)}
                    if let updated=store.clips.first(where:{$0.id==key}),let prior=snapshots[key] {
                        if change.action=="rename" {
                            snapshots[key]=OCPPhoneTransfer.Snapshot(updated:updated.updated,revision:"\(updated.updated.timeIntervalSince1970):\(updated.fingerprint)",assets:prior.assets,omitted:prior.omitted)
                        }else{capture(updated)}
                    }
                    store.flush();store.saveQueues()
                default:reply(c,id,400,"text/plain",Data());return
                }
            } else if method != "GET" {reply(c,id,405,"text/plain",Data());return}
        }
        let light=OCPTheme.scheme(store.theme).map{$0 == .light} ?? (NSApp.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua)
        let palette=store.appearancePalette(light:light)
        let theme=WebTheme(canvas:OCPPhoneTransfer.hex(palette.canvas),surface:OCPPhoneTransfer.hex(palette.surface),accent:OCPPhoneTransfer.hex(store.themeAccent),light:light,language:store.language)
        guard let encoded=try? JSONEncoder().encode(WebResponse(items:list(store),theme:theme,seconds:remainingSeconds,minutes:String(durationMinutes),destination:destinationPreference(headers["x-ocp-device-id"]))) else{reply(c,id,500,"text/plain",Data());return}
        // Finish includes the completed receiver snapshot, avoiding a second round
        // trip or a stale live metrics report after the atomic publication.
        if method=="POST",path.hasSuffix("/finish"),let key=path.split(separator:"/").dropFirst().first.flatMap({UUID(uuidString:String($0))}),
           let completed=completedUploadReports[key],var result=(try? JSONSerialization.jsonObject(with:encoded)) as? [String:Any] {
            result["transferReport"]=completed.report
            if let final=try? JSONSerialization.data(withJSONObject:result){reply(c,id,200,"application/json",final);return}
        }
        reply(c,id,200,"application/json",encoded)
    }
    private func sharedAsset(_ store:Store,_ key:UUID,_ index:Int,revision:String?=nil)->OCPPhoneTransfer.Asset? {
        guard scope.contains(key),let clip=store.clips.first(where:{$0.id==key}),let snapshot=snapshots[key],snapshot.updated==clip.updated,
              revision==nil || revision==snapshot.revision,snapshot.assets.indices.contains(index) else{return nil}
        return snapshot.assets[index]
    }
    private func replyAsset(_ c:NWConnection,_ id:UUID,_ asset:OCPPhoneTransfer.Asset,attachment:Bool){
        let handle=asset.file?.openHandle()
        guard asset.file==nil || handle != nil else{reply(c,id,409,"text/plain",Data());return}
        let allowed=CharacterSet(charactersIn:"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let name=asset.name.addingPercentEncoding(withAllowedCharacters:allowed) ?? "clipboard.bin"
        let disposition=attachment ? "Content-Disposition: attachment; filename=clipboard.bin; filename*=UTF-8''\(name)\r\n" : ""
        let header=Data("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: \(asset.size)\r\n\(disposition)Connection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\n\r\n".utf8)
        c.send(content:header,completion:.contentProcessed{[weak self] error in
            guard let self else{return}
            guard error==nil else{self.close(id);return}
            self.sendAsset(c,id,asset,handle,offset:0)
        })
    }
    private func sendAsset(_ c:NWConnection,_ id:UUID,_ asset:OCPPhoneTransfer.Asset,_ handle:FileHandle?,offset:Int64){
        guard active,isUnexpired,connections[id] != nil else{close(id);return}
        lastActivity[id]=Date()
        guard offset<asset.size else{close(id);return}
        let count=Int(min(Int64(1024*1024),asset.size-offset))
        let bytes:Data
        if let handle,let file=asset.file{
            do{
                guard file.matches(handle.fileDescriptor),let data=try handle.read(upToCount:count),data.count==count,file.matches(handle.fileDescriptor) else{close(id);return}
                bytes=data
            }catch{close(id);return}
        }else if let data=asset.data{bytes=data.subdata(in:Int(offset)..<(Int(offset)+count))}
        else{close(id);return}
        c.send(content:bytes,completion:.contentProcessed{[weak self] error in
            guard let self else{return}
            guard error==nil else{self.close(id);return}
            self.sendAsset(c,id,asset,handle,offset:offset+Int64(count))
        })
    }
    private func reply(_ c:NWConnection,_ id:UUID,_ status:Int,_ type:String,_ body:Data,_ after:(()->Void)?=nil,keepAlive:Bool=false) {
        let reason=status==200 ? "OK" : "Error"
        let persistence=keepAlive ? "Connection: keep-alive\r\nKeep-Alive: timeout=60, max=1000\r\n" : "Connection: close\r\n"
        var response=Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n\(persistence)Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nContent-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; worker-src blob:; style-src 'unsafe-inline'; img-src blob:; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'\r\n\r\n".utf8)
        response.append(body)
        c.send(content:response,completion:.contentProcessed{[weak self] error in
            guard let self else{return}
            if keepAlive,error==nil,self.active,self.isUnexpired,self.connections[id] != nil {
                self.continuedRequests.remove(id);self.lastActivity[id]=Date();self.read(c,id,self.pendingHTTPBytes.removeValue(forKey:id) ?? Data())
            }else{self.close(id)}
            after?()
        })
    }
    static let page = #"""
<!doctype html>
<html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover"><meta name="color-scheme" content="dark light"><title>Open Clipboard Pro</title>
<style>
:root{color-scheme:dark;--bg:#15171e;--surface:#242833;--accent:#ba9cff;--onaccent:#15171e;--ink:#f4f4f7;--muted:#adb1bf;--soft:rgba(255,255,255,.07);--danger:#ff9aab;font:15px -apple-system,BlinkMacSystemFont,system-ui,sans-serif}*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);min-height:100dvh;line-height:1.45}main{width:min(100%,700px);margin:auto;padding:calc(18px + env(safe-area-inset-top)) 16px calc(32px + env(safe-area-inset-bottom))}header{display:flex;align-items:center;gap:12px;margin-bottom:18px}.brand{width:44px;height:44px;border-radius:14px;display:grid;place-items:center;background:var(--accent);color:var(--onaccent)}.brand svg{width:25px;height:25px}.ico{width:15px;height:15px;flex:none;display:inline-block;vertical-align:-2px;shape-rendering:geometricPrecision}h1{font-size:21px;margin:0;letter-spacing:-.5px}h2{font-size:16px;margin:0}small,.sub{color:var(--muted);font-size:12px}.session{margin-left:auto;font-variant-numeric:tabular-nums;white-space:nowrap;font-size:12px;color:var(--muted)}.panel,article{background:var(--surface);border-radius:16px;padding:15px;margin-bottom:12px}.row{display:flex;align-items:center;gap:8px;flex-wrap:wrap}.between{justify-content:space-between}.label{color:var(--muted);font-size:12px;font-weight:650}.status{min-height:20px;font-size:13px;color:var(--muted);margin:9px 0 15px}.status.error{color:var(--danger)}textarea,input[type=search],input[inputmode=numeric]{width:100%;background:var(--soft);color:var(--ink);border:0;outline:none;border-radius:10px;padding:12px;font:inherit}textarea{min-height:80px;resize:vertical;margin:10px 0}textarea:focus,input:focus{outline:2px solid var(--accent);outline-offset:1px}button,.button{display:inline-flex;align-items:center;justify-content:center;gap:6px;min-height:40px;border:0;border-radius:10px;padding:9px 13px;font:inherit;font-weight:600;color:var(--ink);background:var(--soft);cursor:pointer;text-decoration:none}button:disabled{opacity:.45;cursor:default}.primary{background:var(--accent);color:var(--onaccent)}.danger{color:var(--danger)}.head{display:flex;align-items:center;gap:10px}.glyph{height:36px;width:36px;flex:none;border-radius:10px;background:var(--soft);display:grid;place-items:center;color:var(--accent);font-weight:750;font-size:13px}.title{font-weight:650;overflow-wrap:anywhere}.pill{font-size:11px;color:var(--accent);background:var(--soft);border-radius:7px;padding:3px 7px;margin-left:auto;flex:none}.preview{display:block;max-width:100%;max-height:280px;object-fit:contain;margin:10px auto;border-radius:10px}.media-preview{position:relative;display:block;margin:10px 0;min-height:54px;border-radius:12px;background:var(--soft);overflow:hidden;cursor:pointer}.media-preview .preview{width:100%;max-height:340px;margin:0;object-fit:contain}.media-preview .media-label{position:absolute;right:9px;bottom:9px;padding:5px 8px;border-radius:8px;background:rgba(0,0,0,.72);color:white;font-size:12px;pointer-events:none}.media-placeholder{padding:16px 10px;text-align:center;color:var(--muted);font-size:12px}.snippet{white-space:pre-wrap;overflow-wrap:anywhere;max-height:9em;overflow:auto;margin:10px 0;font-size:14px;scrollbar-width:none}.asset{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:9px 0;border-top:1px solid var(--soft)}.asset>div{min-width:0;overflow-wrap:anywhere}.asset button{flex:none;font-size:12px;min-height:36px}.actions{margin-top:10px}details{margin-top:12px}summary{cursor:pointer;color:var(--muted);font-size:13px;padding:7px 0}.empty{padding:28px 8px;text-align:center;color:var(--muted)}.hint{font-size:12px;color:var(--muted);margin:7px 0}.filepick,[hidden]{display:none!important}.drop-hint{margin:10px 0 0;padding:10px;border:1px dashed var(--muted);border-radius:10px;text-align:center}#dropzone.drag-over{outline:2px dashed var(--accent);outline-offset:-3px}#dropzone.drag-over .drop-hint{background:var(--soft);color:var(--accent)}#listhead{margin:20px 0 10px}.count{font-size:12px;color:var(--muted)}@media(prefers-reduced-motion:no-preference){button:active{transform:scale(.98)}}
html{touch-action:manipulation}input,textarea,select{font-size:16px}.toast{position:fixed;left:50%;bottom:calc(28px + env(safe-area-inset-bottom));transform:translateX(-50%);z-index:100;max-width:90%;padding:10px 16px;border-radius:10px;background:var(--ink);color:var(--bg);box-shadow:0 4px 20px #0005;text-align:center}
.compact-session,.compact-upload{display:flex;flex-wrap:nowrap;gap:5px;align-items:center}.compact-session #minutes{width:42px!important;min-width:0;flex:0 1 42px;padding:8px 5px}.compact-session button,.compact-upload button{min-width:0;flex:1 1 auto;white-space:nowrap;font-size:clamp(10px,3vw,14px);padding:9px 4px}.compact-upload{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px;align-items:stretch}.compact-upload button{width:100%;min-width:0;min-height:44px;white-space:normal;overflow-wrap:anywhere;line-height:1.25;font-size:clamp(12px,3.5vw,14px);padding:8px 4px;box-sizing:border-box}.compact-upload #cancelupload{grid-column:1/-1}.compact-upload [hidden]{display:none!important}.destination{display:flex;align-items:center;gap:8px;margin-top:10px}.destination select{min-width:0;flex:1;background:var(--soft);color:var(--ink);border:0;border-radius:8px;padding:8px}</style></head><body><main>
<header><div class="brand"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="5" width="14" height="16" rx="3"/><rect x="8" y="3" width="8" height="4" rx="2" fill="currentColor" stroke="none"/><path d="m9 13 2 2 4-4"/></svg></div><div><h1>Open Clipboard Pro</h1><small id="subtitle">Clipboard trên điện thoại</small></div><div class="session" id="timer">05:00</div></header>
<section class="panel"><div class="row between"><h2 id="sessiontitle">Thời gian chia sẻ</h2></div><div class="row compact-session" style="margin-top:10px"><input id="minutes" inputmode="numeric" pattern="[0-9]*" value="5" aria-label="Số phút / Minutes" style="width:90px"><button id="duration">Áp dụng</button><button id="unlimited">Không giới hạn</button><button class="danger" id="stop">Dừng phiên</button></div></section>
<section class="panel" id="dropzone"><div class="row between"><h2 id="addtitle">Thêm vào Mac</h2><small id="limit">Không giới hạn dung lượng tệp</small></div><textarea id="new" placeholder="Nhập hoặc dán văn bản"></textarea><div class="row compact-upload"><button class="primary" id="add">＋ Thêm văn bản</button><button id="upload">↑ Tải tệp lên</button><button id="folderupload">Chọn thư mục</button><button id="cancelupload" class="danger" hidden>Hủy tải</button><input class="filepick" id="files" type="file" multiple><input class="filepick" id="folders" type="file" webkitdirectory multiple></div><label class="destination">Lưu tệp vào <select id="uploaddestination"><option value="clipboard">Clipboard</option><option value="downloads">Downloads trên Mac</option><option value="desktop">Desktop trên Mac</option><option value="documents">Documents trên Mac</option><option value="movies">Movies trên Mac</option><option value="music">Music trên Mac</option><option value="pictures">Pictures trên Mac</option></select></label><details id="iosguide" hidden style="margin-top:8px"><summary id="iosguidetitle">Gửi ảnh và video nhanh hơn trên iPhone</summary><div id="iosguideintro" class="hint"></div><div id="iosguidesteps" style="display:flex;overflow-x:auto;scroll-snap-type:x mandatory;gap:8px"></div><div class="row"><button id="iosguideok">Đã hiểu</button><button id="iosguidehide">Không hiện lại</button></div></details><button id="iosguidereopen" hidden>Hướng dẫn iPhone</button><div id="drophint" class="hint drop-hint">Kéo thả tệp hoặc thư mục vào đây · Thư mục tự đóng ZIP</div></section>
<div class="row between" id="listhead"><h2 id="shared">Đã chia sẻ</h2><button id="refresh">↻ Làm mới</button></div><input type="search" id="search" placeholder="Tìm nội dung…"><div id="status" class="status" role="status" aria-live="polite"></div><section id="items"></section>
</main><script>
"use strict";
// iOS Safari can ignore viewport zoom restrictions. Suppress its pinch
// gesture while retaining normal single-finger scrolling.
for(const event of ["gesturestart","gesturechange"])document.addEventListener(event,e=>e.preventDefault(),{passive:false});
document.addEventListener("touchmove",e=>{if(e.touches.length>1)e.preventDefault()},{passive:false});
const sessionSlot="ocp.phone.session.v2";
let key="";
const fromQR=location.hash.slice(1);
const validKey=v=>/^[a-f0-9]{64}$/i.test(v||"");
if(validKey(fromQR)){
 key=fromQR;
 try{if(sessionStorage.getItem(sessionSlot)!==key)sessionStorage.removeItem("ocp.http.pending.v26");sessionStorage.setItem(sessionSlot,key);if(sessionStorage.getItem(sessionSlot)===key)history.replaceState(null,"",location.pathname+location.search)}catch{}
}else{try{const saved=sessionStorage.getItem(sessionSlot);if(validKey(saved))key=saved}catch{}}
function clearSessionKey(){try{sessionStorage.removeItem(sessionSlot)}catch{}key="";if(location.hash)history.replaceState(null,"",location.pathname+location.search)}
const $=id=>document.getElementById(id),items=$("items"),status=$("status"),input=$("new");
const destinationSlot="ocp.phone.upload.destination.v2",deviceSlot="ocp.phone.device.id.v1";
const validDestination=v=>["clipboard","downloads","desktop","documents","movies","music","pictures"].includes(v);
function stableDeviceID(){
 const valid=v=>/^[A-Za-z0-9._:-]{8,128}$/.test(v||"");
 let saved=null;
 try{saved=localStorage.getItem(deviceSlot)}catch{}
 if(!valid(saved)){try{saved=sessionStorage.getItem(deviceSlot)}catch{}}
 if(!valid(saved))saved=globalThis.crypto?.randomUUID?.()||"ocp-"+Array.from(globalThis.crypto?.getRandomValues?.(new Uint8Array(16))||Uint8Array.from({length:16},()=>Math.floor(Math.random()*256)),b=>b.toString(16).padStart(2,"0")).join("");
 try{localStorage.setItem(deviceSlot,saved)}catch{}
 try{sessionStorage.setItem(deviceSlot,saved)}catch{}
 return saved;
}
const deviceID=stableDeviceID();
function localDestination(){try{const value=localStorage.getItem(destinationSlot);return validDestination(value)?value:null}catch{return null}}
function restoreDestination(serverValue){
 const local=localDestination(),value=local|| (validDestination(serverValue)?serverValue:null);
 if(!value)return;
 const select=$("uploaddestination");if(select&&select.value!==value)select.value=value;
 if(!local&&validDestination(serverValue)){try{localStorage.setItem(destinationSlot,serverValue)}catch{}}
}
function persistDestination(value){
 if(!validDestination(value))return;
 const select=$("uploaddestination");if(select&&select.value!==value)select.value=value;
 try{localStorage.setItem(destinationSlot,value)}catch{}
 request("/upload/preference",{method:"POST",headers:{"X-OCP-Destination":value},timeoutMs:5000}).catch(()=>{});
}
let busy=false,list=[],vi=true,deadline=null,urls=[],ready=false,ended=false;
let uploading=false,uploadCancelled=false,currentXHR=null,currentUploadAbort=null;
let previewEpoch=0,previewQueue=[],previewActive=0,previewObserver=null;
const tr=(v,e)=>vi?v:e;
function node(tag,txt,cls){const n=document.createElement(tag);if(txt!==undefined)n.textContent=txt;if(cls)n.className=cls;return n}
const ICONS={plus:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',upload:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 19V5M5 12l7-7 7 7"/></svg>',refresh:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><path d="M21 3v6h-6"/></svg>',play:'<svg class="ico" viewBox="0 0 24 24" fill="currentColor"><path d="M8 5v14l11-7z"/></svg>',dots:'<svg class="ico" viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19" cy="12" r="2"/></svg>',gear:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>',check:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M20 6 9 17l-5-5"/></svg>'};function setIconText(el,icon,text){el.innerHTML=(ICONS[icon]||"")+"<span></span>";el.lastChild.textContent=text}function btn(txt,fn,cls){const b=node("button",txt,cls);b.type="button";b.onclick=fn;return b}
function msg(txt,error=false){status.textContent=txt;status.className="status"+(error?" error":"")}
function renderIOSGuide(){
 const guide=$("iosguide"),reopen=$("iosguidereopen");
 const ios=/iPhone|iPad|iPod/i.test(navigator.userAgent)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
 if(!ios)return;
 let dismissed=false;try{dismissed=localStorage.getItem("ocp.iosguide.v1")==="1"}catch{}
 guide.hidden=dismissed;reopen.hidden=!dismissed;
 $("iosguidetitle").textContent=tr("Gửi ảnh và video nhanh hơn trên iPhone","Send photos and videos faster on iPhone");
 $("iosguideintro").textContent=tr("Giữ nguyên chất lượng và hạn chế chuyển đổi. iOS vẫn có thể cần chuẩn bị hoặc tải từ iCloud.","Preserve quality and reduce conversion. iOS may still need to prepare or download media from iCloud.");
 const steps=[["1","dots","Mở Thư viện ảnh, nhấn dấu ba chấm ở góc dưới bên trái.","Open Photo Library and tap the bottom-left ellipsis."],["2","gear","Chọn Tùy chọn.","Choose Options."],["3","check","Chọn Kích cỡ đầy đủ và Định dạng Hiện tại, xác nhận rồi chọn ảnh hoặc video.","Select Full Size and Current format, confirm, then select media."]];
 const cards=$("iosguidesteps");cards.replaceChildren();for(const [num,ico,v,e] of steps){const card=node("div");card.style.cssText="flex:0 0 90%;scroll-snap-align:start;padding:12px;background:var(--soft);border-radius:10px;box-sizing:border-box";const h=node("h2");h.innerHTML=num+" · "+(ICONS[ico]||"");card.append(h,node("p",tr(v,e)));cards.append(card)}
 $("iosguideok").textContent=tr("Đã hiểu","Got it");$("iosguidehide").textContent=tr("Không hiện lại","Do not show again");reopen.textContent=tr("Hướng dẫn iPhone","iPhone guide");
 $("iosguideok").onclick=()=>{guide.open=false};
 $("iosguidehide").onclick=()=>{try{localStorage.setItem("ocp.iosguide.v1","1")}catch{}guide.open=false;guide.hidden=true;reopen.hidden=false};
 reopen.onclick=()=>{guide.hidden=false;guide.open=true;reopen.hidden=true};
}
function theme(t){vi=t.language==="vi";renderIOSGuide();document.documentElement.lang=vi?"vi":"en";const root=document.documentElement.style;for(const k of ["canvas","surface","accent"]){if(!/^#[0-9A-F]{6}$/i.test(t[k]))return}root.setProperty("--bg",t.canvas);root.setProperty("--surface",t.surface);root.setProperty("--accent",t.accent);root.colorScheme=t.light?"light":"dark";root.setProperty("--ink",t.light?"#17212b":"#f4f4f7");root.setProperty("--muted",t.light?"#59636e":"#adb1bf");root.setProperty("--soft",t.light?"rgba(0,0,0,.06)":"rgba(255,255,255,.07)");root.setProperty("--danger",t.light?"#a52240":"#ff9aab");const a=t.accent.slice(1).match(/../g).map(x=>parseInt(x,16)/255).map(x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4);root.setProperty("--onaccent",.2126*a[0]+.7152*a[1]+.0722*a[2]>.179?"#101418":"#fff");
$("sessiontitle").textContent=tr("Thời gian chia sẻ","Sharing duration");$("duration").textContent=tr("Áp dụng","Apply");$("unlimited").textContent=tr("Không giới hạn","Unlimited");$("stop").textContent=tr("Dừng phiên","Stop session");$("subtitle").textContent=tr("Clipboard trên điện thoại","Mobile clipboard");$("addtitle").textContent=tr("Thêm vào Mac","Add to Mac");$("limit").textContent=tr("Không giới hạn dung lượng tệp","No file size limit");setIconText($("add"),"plus",tr("Thêm văn bản","Add text"));setIconText($("upload"),"upload",tr("Tải tệp lên","Upload files"));$("folderupload").textContent=tr("Chọn thư mục","Choose folder");$("drophint").textContent=tr("Kéo thả tệp hoặc thư mục vào đây · Thư mục tự đóng ZIP","Drop files or folders here · Folders are automatically zipped");setIconText($("refresh"),"refresh",tr("Làm mới","Refresh"));$("shared").textContent=tr("Đã chia sẻ","Shared items");$("search").placeholder=tr("Tìm nội dung…","Search…");input.placeholder=tr("Nhập hoặc dán văn bản","Type or paste text");const destinationOptions=$("uploaddestination")?.options;if(destinationOptions){destinationOptions[0].text=tr("Clipboard","Clipboard");destinationOptions[1].text=tr("Downloads trên Mac","Downloads on Mac");destinationOptions[2].text=tr("Desktop trên Mac","Desktop on Mac");destinationOptions[3].text=tr("Documents trên Mac","Documents on Mac");destinationOptions[4].text=tr("Movies trên Mac","Movies on Mac");destinationOptions[5].text=tr("Music trên Mac","Music on Mac");destinationOptions[6].text=tr("Pictures trên Mac","Pictures on Mac")}}
function setBusy(v){busy=v;for(const id of ["add","upload","folderupload","refresh","duration","unlimited","stop"])$(id).disabled=ended||!ready||(v&&!(uploading&&["duration","unlimited","stop","upload","folderupload"].includes(id)));$("cancelupload").hidden=!uploading;$("cancelupload").disabled=ended||uploadCancelled}
$("cancelupload").onclick=()=>{uploadCancelled=true;currentUploadAbort?.abort();if(currentXHR)try{currentXHR.abort()}catch{};setBusy(true)};
async function request(path,opts={}){const {timeoutMs=45000,signal:providedSignal,...fetchOpts}=opts;const headers={...fetchOpts.headers,Authorization:"Bearer "+key,"X-OCP-Device-ID":deviceID};const controller=new AbortController();const sourceSignal=providedSignal||((uploading&&currentUploadAbort&&!path.endsWith("/cancel"))?currentUploadAbort.signal:null);const relayAbort=()=>controller.abort();if(sourceSignal){if(sourceSignal.aborted)controller.abort();else sourceSignal.addEventListener("abort",relayAbort,{once:true})}const timeout=setTimeout(()=>controller.abort(),timeoutMs);let r,onAbort;const abortGuard=new Promise((_,reject)=>{onAbort=()=>{const err=Error(uploadCancelled||ended?tr("Đã hủy tải.","Upload cancelled."):tr("Hết thời gian kết nối.","Request timed out."));err.name="AbortError";err.retryable=!uploadCancelled&&!ended;reject(err)};if(controller.signal.aborted)onAbort();else controller.signal.addEventListener("abort",onAbort,{once:true})});try{const pendingFetch=fetch(path,{...fetchOpts,headers,cache:"no-store",signal:controller.signal});pendingFetch.catch(()=>{});r=await Promise.race([pendingFetch,abortGuard])}finally{clearTimeout(timeout);controller.signal.removeEventListener("abort",onAbort);sourceSignal?.removeEventListener("abort",relayAbort)};if(r.status===403){endSession();throw Error(tr("Phiên hết hạn hoặc mã QR không hợp lệ.","Session expired or invalid QR."))}if(!r.ok){let code="";if((r.headers.get("content-type")||"").includes("application/json")){try{code=(await r.json()).code}catch{}}const labels={history_unavailable:tr("Không đọc được lịch sử trên Mac.","Mac history is unavailable."),updating:tr("Mac đang cập nhật ứng dụng. Thử lại khi hoàn tất.","Mac is updating. Retry when finished."),paste_busy:tr("Mac đang dán nội dung. Thử lại.","Mac is pasting. Retry."),upload_busy:tr("Thiết bị khác đang giữ lượt tải. Chọn lại tệp hoặc chuyển chế độ chia sẻ trên Mac để hủy tự động.","Another device owns the upload. Select the file again or switch sharing mode on Mac to cancel automatically."),invalid_file:tr("Thông tin tệp không hợp lệ.","Invalid file metadata."),incomplete_file:tr("Tệp chưa tải đủ.","File upload is incomplete."),invalid_offset:tr("Dữ liệu tải lên không đúng vị trí.","Incorrect upload offset."),invalid_text:tr("Nhập văn bản hợp lệ (tối đa 64 KiB UTF-8).","Enter valid text (up to 64 KiB UTF-8)."),stale_item:tr("Nội dung đã thay đổi trên Mac. Bấm Làm mới.","Item changed on Mac. Refresh."),save_failed:tr("Không lưu được văn bản trên Mac.","Could not save text on Mac."),invalid_framing:tr("Mac không nhận được định dạng dữ liệu HTTP hợp lệ.","Invalid HTTP upload framing.")};const error=Error(labels[code]||(r.status===403?tr("Phiên hết hạn. Quét QR mới.","Session expired. Scan a new QR."):r.status===507?tr("Không thể ghi tệp. Kiểm tra dung lượng đĩa.","Cannot write file. Check available disk space."):tr("Không thể truyền dữ liệu (HTTP "+r.status+").","Transfer failed (HTTP "+r.status+").")));error.code=code;error.http=r.status;error.retryable=r.status===408||r.status===429||r.status>=500;throw error}return r}
function sessionStatus(data){deadline=data.seconds==null?null:Date.now()+data.seconds*1000;if(document.activeElement!==$("minutes"))$("minutes").value=data.minutes;restoreDestination(data.destination);}
function update(data){theme(data.theme);ready=true;if(internetUploadProfile()&&!uploadCapabilityCache)uploadCapabilities().catch(()=>{});list=data.items;sessionStatus(data);render();msg(list.length+tr(" mục đã chia sẻ"," shared items"))}
function endSession(){clearSessionKey();ended=true;if(uploading){uploadCancelled=true;currentUploadAbort?.abort();if(currentXHR)currentXHR.abort();}ready=false;list=[];render();$("timer").textContent="—";msg(tr("Đã kết thúc phiên. Quét QR mới để kết nối.","Session ended. Scan a new QR."));setBusy(false)}
async function run(change){if(ended)return;if(uploading&&change&&["duration","stop"].includes(change.action)){try{const data=await (await request("/api",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(change)})).json();if(change.action==="stop"){uploadCancelled=true;if(currentXHR)currentXHR.abort();endSession()}else sessionStatus(data)}catch(e){msg(e.message,true)}return}if(busy)return;setBusy(true);msg(tr("Đang xử lý…","Working…"));try{const opts=change?{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(change)}:{};const data=await (await request("/api",opts)).json();if(change&&change.action==="stop"){endSession();return}update(data);if(change&&change.action==="add")input.value="";if(change&&change.action==="duration"){$("minutes").blur();$("minutes").value=data.minutes}}catch(e){msg(e.message,true)}finally{setBusy(false)}}
async function transfer(item,asset,preview,container){if(busy)return;setBusy(true);msg(tr("Đang tải…","Downloading…"));try{const path="/asset/"+item.id+"/"+asset.index;if(preview){const r=await request(path);const u=URL.createObjectURL(new Blob([await r.arrayBuffer()],{type:asset.mime}));const im=node("img",undefined,"preview");im.alt=asset.name;im.src=u;container.replaceChildren(im);urls.push(u);msg(tr("Đã tải ảnh","Image loaded"))}else{const ticket=await (await request(path,{method:"POST"})).text();if(!/^[0-9a-f-]{36}$/i.test(ticket))throw Error("Invalid download ticket");const a=node("a");a.href="/download/"+ticket;a.download=asset.name;document.body.append(a);a.click();a.remove();msg(tr("Đã chuyển sang trình tải tệp","Download handed to browser"))}}catch(e){msg(e.message,true)}finally{setBusy(false)}}
function pumpPreviews(){if(uploading||ended)return;while(previewActive<1&&previewQueue.length){const job=previewQueue.shift();if(job.epoch!==previewEpoch||!job.target.isConnected)continue;previewActive++;loadPreview(job).finally(()=>{previewActive--;pumpPreviews()})}}
async function loadPreview(job){const {item,asset,target,epoch}=job;try{const r=await request("/thumbnail/"+item.id+"/"+asset.index);const blob=await r.blob();if(epoch!==previewEpoch||!target.isConnected||ended)return;const u=URL.createObjectURL(blob);urls.push(u);const im=node("img",undefined,"preview");im.alt=asset.name;im.decoding="async";im.src=u;const label=node("span",undefined,"media-label");if(asset.mediaKind==="video")setIconText(label,"play",tr("Video","Video"));else label.textContent=tr("Ảnh","Image");target.replaceChildren(im,label);target.onclick=()=>transfer(item,asset,false,null)}catch(e){if(epoch!==previewEpoch||!target.isConnected)return;target.replaceChildren(node("div",tr("Không có ảnh xem trước · tải tệp gốc","Preview unavailable · download original"),"media-placeholder"));target.onclick=()=>transfer(item,asset,false,null)}}
function autoPreview(item,asset){const target=node("div",undefined,"media-preview");target.append(node("div",asset.mediaKind==="video"?tr("Đang tạo thumbnail video…","Generating video thumbnail…"):tr("Đang tải ảnh…","Loading image…"),"media-placeholder"));target.onclick=()=>transfer(item,asset,false,null);const job={item,asset,target,epoch:previewEpoch};target._previewJob=job;if(previewObserver)previewObserver.observe(target);else{previewQueue.push(job);queueMicrotask(pumpPreviews)}return target}
function bytes(n){return n<1024?n+" B":n<1048576?(n/1024).toFixed(1)+" KB":(n/1048576).toFixed(1)+" MB"}
let toastTimer;
function toast(text){let t=$("toast");if(!t){t=node("div",undefined,"toast");t.id="toast";t.setAttribute("role","status");document.body.append(t)}t.textContent=text;t.hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>t.hidden=true,2500)}
function selectText(element){const selection=window.getSelection(),range=document.createRange();range.selectNodeContents(element);selection.removeAllRanges();selection.addRange(range)}
async function copyText(text,element){
 selectText(element);let copied=false;
 if(navigator.clipboard&&window.isSecureContext){try{await navigator.clipboard.writeText(text);copied=true}catch{}}
 if(!copied){try{copied=document.execCommand("copy")}catch{}}
 if(copied){toast(tr("Đã sao chép","Copied"));msg(tr("Đã sao chép","Copied"))}
 else{toast(tr("Chọn Sao chép trong menu điện thoại","Choose Copy in your phone's menu"));msg(tr("Trình duyệt không cho sao chép tự động. Chọn Sao chép trên phần văn bản đã bôi đen.","Automatic copy is unavailable. Choose Copy on the selected text."),true)}
}
async function copyAsset(item,asset){
 if(busy)return;
 if(!window.isSecureContext||!navigator.clipboard||!navigator.clipboard.write||typeof ClipboardItem!=="function"){
  const hint=tr("Trình duyệt không hỗ trợ sao chép tệp tại địa chỉ này. Hãy dùng Tải xuống.","This browser cannot copy files on this address. Use Download.");toast(hint);msg(hint,true);return
 }
 setBusy(true);
 try{
  const isImage=asset.mediaKind==="image",mime=isImage?"image/png":asset.mime;
  if(!isImage&&typeof ClipboardItem.supports==="function"&&!ClipboardItem.supports(mime))throw Error("unsupported");
  // Safari requires clipboard.write during the tap; resolve the data afterwards.
  const data=(async()=>{const r=await request("/asset/"+item.id+"/"+asset.index);const blob=await r.blob();if(!isImage)return new Blob([blob],{type:mime});
   if(asset.mime==="image/png")return new Blob([blob],{type:"image/png"});
   const url=URL.createObjectURL(blob);try{const img=new Image();img.src=url;await img.decode();const canvas=document.createElement("canvas");canvas.width=img.naturalWidth;canvas.height=img.naturalHeight;const context=canvas.getContext("2d");if(!context)throw Error("canvas");context.drawImage(img,0,0);return await new Promise((resolve,reject)=>canvas.toBlob(b=>b?resolve(b):reject(Error("image")),"image/png"))}finally{URL.revokeObjectURL(url)}})();
  data.catch(()=>{});await navigator.clipboard.write([new ClipboardItem({[mime]:data})]);toast(tr("Đã sao chép","Copied"));msg(tr("Đã sao chép","Copied"));
 }catch{const hint=tr("Không thể sao chép tệp này trên trình duyệt. Hãy dùng Tải xuống.","This browser cannot copy this file. Use Download.");toast(hint);msg(hint,true)}finally{setBusy(false)}
}
function editCard(card,item){const area=node("textarea");area.value=item.text;const row=node("div",undefined,"row");row.append(btn(tr("Lưu","Save"),()=>run({action:"edit",id:item.id,text:area.value,revision:item.revision}),"primary"),btn(tr("Hủy","Cancel"),()=>render()));card.replaceChildren(area,row);area.focus()}
function render(){previewEpoch++;previewQueue=[];if(previewObserver)previewObserver.disconnect();previewObserver=typeof IntersectionObserver==="function"?new IntersectionObserver(entries=>{for(const e of entries){if(!e.isIntersecting)continue;previewObserver.unobserve(e.target);const job=e.target._previewJob;if(job&&job.epoch===previewEpoch)previewQueue.push(job)}pumpPreviews()},{rootMargin:"300px"}):null;for(const u of urls)URL.revokeObjectURL(u);urls=[];items.replaceChildren();const query=$("search").value.toLowerCase();const shown=list.filter(x=>(x.title+" "+x.text+" "+x.app+" "+x.kind+" "+x.assets.map(a=>a.name).join(" ")).toLowerCase().includes(query));if(!shown.length){items.append(node("div",tr("Chưa có mục phù hợp","No matching items"),"empty"));return}
for(const x of shown){const card=node("article"),head=node("div",undefined,"head"),meta=node("div"),icon=node("span",({Text:"Aa","Rich text":"RT",Image:"IMG",Files:"FILE",Other:"•••"})[x.kind]||"•••","glyph");const title=node("div",x.title,"title");meta.append(title,node("small",x.app||"OCP"));head.append(icon,meta,node("span",x.kind,"pill"));card.append(head);
let snippet=null;if(x.text){snippet=node("div",x.text,"snippet");card.append(snippet)}const seen=new Set();for(const a of x.assets.filter(a=>a.preview)){const group=a.format==="file"?"file:"+a.index:(a.name.match(/^clipboard-\d+-/)||[a.name])[0];if(seen.has(group))continue;seen.add(group);card.append(autoPreview(x,a))}
const files=x.assets.filter(a=>a.format==="file");const imageAsset=x.kind==="Image"&&(x.assets.find(a=>a.mediaKind==="image"&&a.mime==="image/png")||x.assets.find(a=>a.mediaKind==="image"));const primaryAssets=files.length?files:(imageAsset?[imageAsset]:[]);for(const a of primaryAssets){const row=node("div",undefined,"row actions");if(files.length>1)row.append(node("small",a.name));row.append(btn(tr("Sao chép","Copy"),()=>copyAsset(x,a)),btn(tr("Tải xuống","Download"),()=>transfer(x,a,false,null)));card.append(row)}
if(x.assets.length){const details=node("details"),summary=node("summary",tr("Định dạng và tệp gốc","Original formats and files")+" ("+x.assets.length+")");details.append(summary);for(const a of x.assets){const r=node("div",undefined,"asset"),d=node("div");d.append(node("div",a.name),node("small",a.format+" · "+bytes(a.size)));r.append(d,btn(tr("Tải","Download"),()=>transfer(x,a,false,null)));details.append(r)}card.append(details)}
if(x.omitted)card.append(node("div",tr("Một số tệp không truy cập được, là thư mục hoặc vượt số định dạng hỗ trợ.","Some files are unavailable, folders or exceed the supported format count."),"hint"));
const actions=node("div",undefined,"row actions");if(x.text)actions.append(btn(tr("Sao chép","Copy"),()=>copyText(x.text,snippet)));if(x.editable)actions.append(btn(tr("Sửa","Edit"),()=>editCard(card,x)));actions.append(btn(tr("Đổi tên","Rename"),()=>{const v=prompt(tr("Tên mới","New name"),x.title);if(v!==null)run({action:"rename",id:x.id,text:v,revision:x.revision})}),btn(tr("Xóa","Delete"),()=>{if(confirm(tr("Xóa mục này trên Mac?","Delete this item on Mac?")))run({action:"delete",id:x.id,revision:x.revision})},"danger"));card.append(actions);items.append(card)}}
$("duration").onclick=()=>{const v=$("minutes").value.trim();if(!/^[0-9]+$/.test(v)||/^0+$/.test(v)){msg(tr("Nhập số phút lớn hơn 0.","Enter positive minutes."),true);return}run({action:"duration",text:v})};$("minutes").onkeydown=e=>{if(e.key==="Enter"){e.preventDefault();$("duration").click()}};$("unlimited").onclick=()=>run({action:"duration",text:"0"});$("stop").onclick=()=>{if(confirm(tr("Dừng chia sẻ trên Mac?","Stop sharing on Mac?")))run({action:"stop"})};
$("add").onclick=()=>{if(input.value.trim())run({action:"add",text:input.value})};$("refresh").onclick=()=>run();$("search").oninput=render;$("upload").onclick=()=>{$("files").value="";$("files").click()};
$("folderupload").onclick=()=> $("folders").click();
const isFileDrag=e=>Array.from(e.dataTransfer?.types||[]).includes("Files");
let dragDepth=0;
document.addEventListener("dragover",e=>{if(isFileDrag(e)){e.preventDefault();e.dataTransfer.dropEffect=busy&&!uploading||!ready||ended?"none":"copy"}});
document.addEventListener("drop",e=>{if(isFileDrag(e))e.preventDefault()});
$("dropzone").addEventListener("dragenter",e=>{if(!isFileDrag(e))return;e.preventDefault();dragDepth++;if(!busy&&ready&&!ended)$("dropzone").classList.add("drag-over")});
$("dropzone").addEventListener("dragleave",e=>{if(!isFileDrag(e))return;if(--dragDepth<=0){dragDepth=0;$("dropzone").classList.remove("drag-over")}});
$("dropzone").addEventListener("drop",e=>{
 if(!isFileDrag(e))return;e.preventDefault();dragDepth=0;$("dropzone").classList.remove("drag-over");
 if((busy&&!uploading)||!ready||ended)return;
 // Capture handles synchronously while the drop event still grants access.
 const dt=e.dataTransfer,items=Array.from(dt.items||[]).filter(x=>x.kind==="file");
 const handles=items.map(x=>({entry:x.webkitGetAsEntry?.()||null,file:x.getAsFile()}));
 const fallback=Array.from(dt.files||[]);
 uploadFiles(async()=>{const files=[];if(!handles.length)return fallback;for(const h of handles){
  if(h.entry?.isDirectory){const entries=[];await walkDropEntry(h.entry,"",entries);files.push(await zipFolder(h.entry.name,entries))}
  else if(h.file)files.push(h.file);
  else if(h.entry?.isFile)files.push(await readDropFile(h.entry));
  else throw Error(tr("Không đọc được mục kéo thả.","Cannot read dropped item."));
 }return files});
});
// Use fixed-size, materialized bytes, not a lazy Photos/Files provider Blob.
// WebKit can report a complete Blob request before the server has accepted it.
function uploadAck(value){const text=String(value).trim();if(!/^\d+$/.test(text)||!Number.isSafeInteger(Number(text))){const err=Error("Invalid upload acknowledgement");err.retryable=true;throw err}return Number(text)}
function readUploadSlice(file,offset,end,preferReader){
 const piece=file.slice(offset,end);
 const read=()=>new Promise((resolve,reject)=>{
  const reader=new FileReader();currentXHR=reader;const sig=currentUploadAbort?.signal;
  const abortRead=()=>{try{reader.abort()}catch{}};
  const done=()=>{clearTimeout(timer);sig?.removeEventListener("abort",abortRead);if(currentXHR===reader)currentXHR=null};
  const timer=setTimeout(()=>{abortRead();reject(Error(tr("Đọc tệp quá thời gian.","File read timed out.")))},60000);
  reader.onload=()=>{done();resolve(reader.result)};reader.onerror=()=>{done();reject(reader.error||Error("File read failed"))};reader.onabort=()=>{done();reject(Error(tr("Đã hủy hoặc gián đoạn đọc tệp.","File read cancelled or interrupted.")))};
  if(sig){if(sig.aborted){done();reject(Error(tr("Đã hủy tải.","Upload cancelled.")));return}sig.addEventListener("abort",abortRead,{once:true})}
  try{reader.readAsArrayBuffer(piece)}catch(e){done();reject(e)}
 });
 const direct=async()=>{
  let timer,onAbort;const sig=currentUploadAbort?.signal;try{
   const abortWait=new Promise((_,reject)=>{onAbort=()=>reject(Error(tr("Đã hủy tải.","Upload cancelled.")));if(sig){if(sig.aborted)onAbort();else sig.addEventListener("abort",onAbort,{once:true})}});
   return await Promise.race([piece.arrayBuffer(),abortWait,new Promise((_,reject)=>{timer=setTimeout(()=>reject(Error(tr("Đọc tệp quá thời gian.","File read timed out."))),60000)})]);
  }finally{clearTimeout(timer);sig?.removeEventListener("abort",onAbort)}
 };
 return (async()=>{
  let buffer;
  try{buffer=preferReader&&typeof FileReader==="function"?await read():await direct()}
  catch(e){checkUploadCancelled();if(typeof FileReader!=="function"||typeof piece.arrayBuffer!=="function")throw e;buffer=preferReader?await direct():await read()}
  checkUploadCancelled();
  if(!buffer||buffer.byteLength!==end-offset)throw Error(tr("Không đọc đủ dữ liệu tệp. Chọn lại tệp gốc.","Could not read the complete file. Select the original file again."));
  return buffer;
 })();
}
// Stored ZIP/ZIP64: stream CRC in bounded slices and keep source File blobs as
// parts. Never execute, extract, or interpret uploaded content on the Mac.
function zipName(name){if(!name||name==="."||name===".."||/[\/\\\u0000]/.test(name))throw Error(tr("Tên tệp hoặc thư mục không hợp lệ.","Invalid file or folder name."));return name}
function checkUploadCancelled(){if(uploadCancelled||ended)throw Error(tr("Đã hủy tải.","Upload cancelled."))}
function readDropFile(entry){return new Promise((resolve,reject)=>entry.file(resolve,reject))}
async function walkDropEntry(entry,parent,entries){
 checkUploadCancelled();
 const path=parent+zipName(entry.name);
 if(entry.isFile){entries.push({path,file:await readDropFile(entry)});return}
 if(!entry.isDirectory)throw Error(tr("Không hỗ trợ mục này.","Unsupported dropped item."));
 entries.push({path:path+"/",file:null});
 const reader=entry.createReader();
 for(;;){const batch=await new Promise((resolve,reject)=>reader.readEntries(resolve,reject));if(!batch.length)break;for(const child of batch)await walkDropEntry(child,path+"/",entries)}
}
const zipCRC=Array.from({length:256},(_,n)=>{let c=n;for(let k=0;k<8;k++)c=(c&1)?(0xedb88320^(c>>>1)):(c>>>1);return c>>>0});
async function zipCRC32(file){
 let crc=0xffffffff;
 for(let pos=0;pos<file.size;pos+=1024*1024){checkUploadCancelled();const bytes=new Uint8Array(await file.slice(pos,Math.min(file.size,pos+1024*1024)).arrayBuffer());for(const b of bytes)crc=zipCRC[(crc^b)&255]^(crc>>>8)}
 return (crc^0xffffffff)>>>0;
}
function zipHeader(n){const b=new Uint8Array(n),v=new DataView(b.buffer);return {b,u16:(o,x)=>v.setUint16(o,x,true),u32:(o,x)=>v.setUint32(o,x,true),u64:(o,x)=>v.setBigUint64(o,BigInt(x),true)}}
function zip64Extra(values){if(!values.length)return new Uint8Array(0);const h=zipHeader(4+8*values.length);h.u16(0,1);h.u16(2,8*values.length);values.forEach((v,i)=>h.u64(4+i*8,v));return h.b}
async function zipFolder(root,entries){
 zipName(root);checkUploadCancelled();const max=0xffffffff,parts=[],central=[],seen=new Set();let offset=0,centralSize=0;
 if(!entries.length)entries=[{path:root+"/",file:null}];
 for(const entry of entries){
  checkUploadCancelled();
  const path=entry.path,dir=entry.file===null,segments=path.replace(/\/$/,"").split("/");
  if(segments[0]!==root||seen.has(path))throw Error(tr("Cấu trúc thư mục không hợp lệ.","Invalid folder structure."));
  segments.forEach(zipName);seen.add(path);
  const name=new TextEncoder().encode(path),size=dir?0:entry.file.size;
  if(name.length>65535||!Number.isSafeInteger(size)||size<0)throw Error(tr("Tệp không hợp lệ hoặc tên quá dài.","Invalid file or path too long."));
  msg(tr("Đang đóng ZIP: ","Preparing ZIP: ")+path);
  const crc=dir?0:await zipCRC32(entry.file);
  const bigSize=size>=max,bigOffset=offset>=max,localExtra=zip64Extra(bigSize?[size,size]:[]),centralExtra=zip64Extra([...(bigSize?[size,size]:[]),...(bigOffset?[offset]:[])]);
  const local=zipHeader(30);local.u32(0,0x04034b50);local.u16(4,bigSize?45:20);local.u16(6,0x800);local.u16(12,0x21);local.u32(14,crc);local.u32(18,bigSize?max:size);local.u32(22,bigSize?max:size);local.u16(26,name.length);local.u16(28,localExtra.length);
  const c=zipHeader(46);c.u32(0,0x02014b50);c.u16(4,0x033f);c.u16(6,bigSize||bigOffset?45:20);c.u16(8,0x800);c.u16(14,0x21);c.u32(16,crc);c.u32(20,bigSize?max:size);c.u32(24,bigSize?max:size);c.u16(28,name.length);c.u16(30,centralExtra.length);c.u32(38,dir?0x41ed0010:0x81a40000);c.u32(42,bigOffset?max:offset);
  parts.push(local.b,name,localExtra);if(!dir)parts.push(entry.file);
  central.push(c.b,name,centralExtra);centralSize+=46+name.length+centralExtra.length;
  offset+=30+name.length+localExtra.length+size;if(!Number.isSafeInteger(offset))throw Error("ZIP exceeds browser size range");
 }
 for(const part of central)parts.push(part);
 const count=entries.length,needs64=count>=65535||centralSize>=max||offset>=max;
 if(needs64){const e=zipHeader(56);e.u32(0,0x06064b50);e.u64(4,44);e.u16(12,45);e.u16(14,45);e.u64(24,count);e.u64(32,count);e.u64(40,centralSize);e.u64(48,offset);const l=zipHeader(20);l.u32(0,0x07064b50);l.u64(8,offset+centralSize);l.u32(16,1);parts.push(e.b,l.b)}
 const end=zipHeader(22);end.u32(0,0x06054b50);end.u16(8,Math.min(count,65535));end.u16(10,Math.min(count,65535));end.u32(12,Math.min(centralSize,max));end.u32(16,Math.min(offset,max));parts.push(end.b);
 const blob=new Blob(parts,{type:"application/zip"});return {name:root+".zip",size:blob.size,slice:(a,b)=>blob.slice(a,b)};
}
async function zipPickedFolders(files){
 const groups=new Map();
 for(const file of files){checkUploadCancelled();const path=file.webkitRelativePath;if(!path)throw Error(tr("Trình duyệt không cung cấp đường dẫn thư mục.","Browser did not provide a folder path."));const names=path.split("/");names.forEach(zipName);if(names.length<2)throw Error("Invalid folder path");const root=names[0];if(!groups.has(root))groups.set(root,[]);groups.get(root).push({path,file})}
 const result=[];for(const [root,entries] of groups)result.push(await zipFolder(root,entries));return result;
}
function showTransferMetrics(report){}
function internetUploadProfile(){
 return typeof location!=="undefined"&&location.protocol==="https:"&&location.hostname!=="[::1]"&&!/^(localhost$|127[.]|192[.]168[.]|10[.]|172[.](1[6-9]|2[0-9]|3[01])[.])/.test(location.hostname);
}
let uploadCapabilityCache=null,uploadCapabilityPending=null;
async function uploadCapabilities(){
 if(uploadCapabilityCache&&Date.now()-uploadCapabilityCache.at<60000)return uploadCapabilityCache.value;
 if(!uploadCapabilityPending)uploadCapabilityPending=(async()=>{try{const value=await (await request("/upload/capabilities",{method:"POST",timeoutMs:8000})).json();uploadCapabilityCache={at:Date.now(),value};return value}finally{uploadCapabilityPending=null}})();
 return uploadCapabilityPending;
}
// Fixed HTTP Parallel 8 cap; never escalate above 8 lanes.
const laneSteps=[8];
function fastPathProfile(isWebKit,internet,serverMax,segments,memoryGiB,receiverBytes=128*1048576){
 const budget=Math.min(receiverBytes,isWebKit?48*1048576:memoryGiB>=8?144*1048576:memoryGiB>=4?96*1048576:memoryGiB===0?128*1048576:48*1048576);
 const lanes=Math.max(1,Math.min(8,serverMax,segments,Math.floor(budget/4194304)));
 return {budget,lanes,initial:Math.min(8,lanes)};
}
function adaptiveUploadController(maxConnections,segmentCount,chunkBytes,internet=false,budgetBytes=48*1048576,preferred=8){
 const max=Math.max(1,Math.min(8,maxConnections,segmentCount,Math.floor(budgetBytes/chunkBytes)));
 const stages=[...new Set(laneSteps.map(v=>Math.min(v,max)))];
 let index=0,bestIndex=0,bestRate=0,bestRTT=0,stable=0,probing=false,quiet=0;
 return {get target(){return stages[index]},get optimal(){return stages[bestIndex]},max,observe(rate,rtt,retries){
  if(!Number.isFinite(rate)||rate<=0||!Number.isFinite(rtt)||rtt<=0)return stages[index];
  if(retries||(bestRTT&&rtt>bestRTT*1.8)||(bestRate&&rate<bestRate*.85)){
   index=probing?bestIndex:Math.max(0,index-1);bestIndex=index;bestRate=0;bestRTT=0;stable=0;probing=false;quiet=3;return stages[index];
  }
  if(probing){
   if(rate>=bestRate*1.05&&rtt<=bestRTT*1.5){bestIndex=index;bestRate=rate;bestRTT=rtt;probing=false;stable=0}
   else{index=bestIndex;probing=false;stable=0;quiet=4}
   return stages[index];
  }
  if(!bestRate){bestRate=rate;bestRTT=rtt}
  else{bestRate=bestRate*.75+rate*.25;bestRTT=bestRTT*.75+rtt*.25}
  if(quiet){quiet--;return stages[index]}
  if(++stable>=(internet?3:2)+(stages[index+1]>preferred?4:0)&&index<stages.length-1){index++;probing=true;stable=0}
  return stages[index];
 }};
}
function recoverableTransportError(error){
 const status=error?.http,code=String(error?.code||""),message=String(error?.message||error);
 if(code==="stale_request"||status===401||status===403||status===422||/auth|checksum|integrity|session_conflict|restart_mismatch/i.test(code+" "+message))return false;
 if(status!=null)return [408,429,502,503,504].includes(status);
 return /network|fetch|timeout|timed out|disconnect|abort|stall|load failed|connection|lost .*ack/i.test(message);
}
function transferProfileKey(){
 const network=typeof navigator!=="undefined"?navigator.connection:null;
 return "ocp.http.lanes.v26:"+[internetUploadProfile()?"internet":"lan",network?.type||"unknown",network?.effectiveType||"unknown",navigator.userAgent||"",navigator.deviceMemory||0].join("|");
}
function rememberedLanes(){
 try{const profile=JSON.parse(localStorage.getItem(transferProfileKey())||"null");if(profile&&Date.now()-profile.at<86400000&&laneSteps.includes(profile.lanes))return profile.lanes}catch{}
 return 8;
}
function rememberLanes(lanes){try{localStorage.setItem(transferProfileKey(),JSON.stringify({lanes,at:Date.now()}))}catch{}}
function uploadRecoveryProof(){
 try{const slot="ocp.http.recovery.v27";const saved=sessionStorage.getItem(slot);if(/^[a-f0-9]{64}$/.test(saved||""))return saved;const proof=Array.from(crypto.getRandomValues(new Uint8Array(32)),b=>b.toString(16).padStart(2,"0")).join("");sessionStorage.setItem(slot,proof);return proof}catch{return ""}
}
function previousUploadID(){try{return sessionStorage.getItem("ocp.http.pending.v26")||""}catch{return ""}}
function rememberUploadID(id){try{if(id)sessionStorage.setItem("ocp.http.pending.v26",id);else sessionStorage.removeItem("ocp.http.pending.v26")}catch{}}
function newUploadRequestID(){return Date.now().toString(36)+"-"+Math.random().toString(36).slice(2)+"-"+Math.random().toString(36).slice(2)}
let uploadSelectionGeneration=0;
function nextUploadSelection(){
 const storageKey="ocp.http.selection.v26."+deviceID;
 let previous=uploadSelectionGeneration;
 try{previous=Math.max(previous,Number(localStorage.getItem(storageKey))||0)}catch{}
 uploadSelectionGeneration=Math.max(Math.floor((performance.timeOrigin+performance.now())*1000),previous+1);
 try{localStorage.setItem(storageKey,String(uploadSelectionGeneration))}catch{}
 return uploadSelectionGeneration;
}
async function uploadFiles(prepare){
 if(!ready||ended)return;
 const selection=nextUploadSelection(),selectionID=newUploadRequestID();
 if(uploading){uploadCancelled=true;currentUploadAbort?.abort();if(currentXHR)try{currentXHR.abort()}catch{};while(uploading&&selection===uploadSelectionGeneration)await new Promise(resolve=>setTimeout(resolve,10))}
 if(selection!==uploadSelectionGeneration||busy||ended)return;
 // Diagnostics and transport downgrade state belong to one file transfer.
 // Never carry a previous failure/fallback into the next upload.
 let parallelFailure="";
 uploading=true;uploadCancelled=false;$("cancelupload").textContent=tr("Hủy tải","Cancel upload");setBusy(true);let upload=null,lastReport=null;
 const preparingReport={protocol:"Preparing",active:true,bytes:0,elapsedMs:0,receiverMetricsAvailable:false};showTransferMetrics(preparingReport);lastReport=preparingReport;
 const heartbeat=setInterval(()=>{if(upload&&!uploadCancelled&&!ended)request("/upload/"+upload+"/metrics",{timeoutMs:3000}).catch(()=>{})},10000);
 const uploadAbortController=new AbortController();currentUploadAbort=uploadAbortController;
 try{const files=await new Promise((resolve,reject)=>{const signal=uploadAbortController.signal;const abort=()=>reject(Error("Upload cancelled"));if(signal.aborted){abort();return}signal.addEventListener("abort",abort,{once:true});Promise.resolve().then(prepare).then(resolve,reject).finally(()=>signal.removeEventListener("abort",abort))});checkUploadCancelled();for(const f of files){
  checkUploadCancelled();
  showTransferMetrics({protocol:"Preparing",active:true,bytes:0,elapsedMs:0,receiverMetricsAvailable:false});
  msg(tr("Đang chuẩn bị tệp: ","Preparing file: ")+f.name);
  if(!Number.isSafeInteger(f.size)||f.size<0)throw Error(tr("Dung lượng tệp không hợp lệ.","Invalid file size."));
  const isIOS=/iPhone|iPad|iPod/i.test(navigator.userAgent)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
  const isSafari=/Safari/i.test(navigator.userAgent)&&!/Chrome|Chromium|CriOS|Edg|OPR|Android|Firefox|FxiOS/i.test(navigator.userAgent);
  let parallel=false,streaming=false,streamChunk=33554432,fallbackReason="",serverMax=8,receiverBytes=48*1048576;
  const internet=internetUploadProfile(),availableAt=Date.now();
  const experimentalWebKit=isIOS||isSafari;
  if(!parallelFailure&&f.size>=16*1048576){
   try{const cap=await uploadCapabilities();parallel=cap.version===2&&cap.parallelSegments===true&&cap.chunkBytes===4194304&&cap.segmentIntegrity===false;
    if(parallel){serverMax=Math.min(8,Number(cap.maxConnections)||8);receiverBytes=Number(cap.receiverBufferBytes)||48*1048576;
     if(!internet&&cap.streamingSegments===true&&f.size>=32*1048576){
      const sc=experimentalWebKit?(Number(cap.iosStreamChunkBytes)||16777216):(Number(cap.streamChunkBytes)||33554432);
      if(sc===16777216||sc===33554432){streaming=true;streamChunk=sc}
     }
    }else fallbackReason="Server capability mismatch";
   }catch{fallbackReason="Capability request failed"}
  }else fallbackReason=parallelFailure||"File below parallel threshold";
  const options={method:"POST",headers:{"X-OCP-Filename":encodeURIComponent(f.name),"X-OCP-Size":String(f.size),"X-OCP-Request-ID":newUploadRequestID(),"X-OCP-New-Selection":"1","X-OCP-Selection-Generation":String(selection),"X-OCP-Selection-ID":selectionID,"X-OCP-Destination":typeof document!=="undefined"&&validDestination(document.getElementById("uploaddestination")?.value)?document.getElementById("uploaddestination").value:"clipboard",...(streaming?{"X-OCP-Parallel":"3","X-OCP-Segment-Bytes":String(streamChunk)}:parallel?{"X-OCP-Parallel":"2"}:{})}};
  const sessionStart=Date.now();
  const startTransport=async()=>{
   for(let attempt=0;attempt<3;attempt++){
    checkUploadCancelled();
    try{return await (await request("/upload/start",options)).text()}
    catch(e){if(attempt===2)throw e;if(e.code==="upload_busy"||e.code==="stale_request"||!recoverableTransportError(e))throw e;await new Promise(r=>setTimeout(r,300*(attempt+1)))}
   }
  };
  const previous=previousUploadID();
  if(/^[0-9a-f-]{36}$/i.test(previous)){
   try{await request("/upload/"+previous+"/cancel",{method:"POST",headers:{"X-OCP-Recovery-Proof":uploadRecoveryProof()},timeoutMs:3000});rememberUploadID(null)}
   catch(e){if(e.http===404)rememberUploadID(null)}
   checkUploadCancelled();
  }
  upload=await startTransport();
  if(!/^[0-9a-f-]{36}$/i.test(upload))throw Error("Invalid upload ID");rememberUploadID(upload);
  delete options.headers["X-OCP-New-Selection"];delete options.headers["X-OCP-Restart"];delete options.headers["X-OCP-Restart-Session"];
  // All iOS browsers use WebKit on most devices; iPad may advertise macOS.
  const ios=/iPhone|iPad|iPod/i.test(navigator.userAgent)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
  // 4 MiB keeps iOS fast without returning to the 8 MiB Safari stall; retries and offset checks remain enabled.
  let path="/upload/"+upload;let chunk=streaming?streamChunk:4*1024*1024;const attempts=5,timeout=ios?60000:120000;
  let transferMode=streaming?"HTTP Streaming 4":parallel?"HTTP Parallel":"Legacy HTTP",started=Date.now(),lastPaint=0,firstSendMs=null,finalized=false;
  let liveTransfer={},receiverMetrics={},metricsPending=false,lastMetricsPoll=0,completedTransferMetrics={};
  let requestedTransport=streaming?"http-streaming":parallel?"http-parallel":"legacy-compatibility",activeTransport=requestedTransport,fallbackLevel=streaming?0:parallel?1:2,peakMBps=0,rateAt=Date.now(),rateBytes=0;
  const diagnostics=(report={})=>{
   const clientAcknowledgedBytes=Number(report.clientAcknowledgedBytes??report.acknowledgedBytes??0);
   const clientSubmittedBytes=Number(report.clientSubmittedBytes??report.submittedBytes??0);
   const receiverFields=["submittedBytes","receivedBytes","writtenBytes","acknowledgedBytes","checksumBytes","diskWriteBytes","receiveMBps","averageReceiveMBps","peakReceiveMBps","activeTCPConnections","totalTCPConnections","tcpConnections","checksumMBps","diskWriteMBps","checksumProcessingMs","diskWriteLatencyMs","receiverQueueDepth","bufferedBytes","peakBufferedBytes","bufferLimitBytes","backpressureCount"];
   const output={...report,requestedTransport,activeTransport,transport:activeTransport,fallbackLevel,fallbackReason,clientAcknowledgedBytes,clientSubmittedBytes,receiverSnapshotAt:receiverMetrics.snapshotAt??null,receiverMetricsAvailable:receiverMetrics.snapshotAt!=null,etaSeconds:clientAcknowledgedBytes>0?Math.max(0,(f.size-clientAcknowledgedBytes)*Math.max(1,report.elapsedMs??Date.now()-started)/clientAcknowledgedBytes/1000):null,sustainedMBps:clientAcknowledgedBytes/Math.max(1,report.elapsedMs??Date.now()-started)/1000,peakMBps:Math.max(peakMBps,report.peakMBps||0),retryCount:report.retries||0,resumeOffset:report.resumedBytes||0};
   for(const field of receiverFields){output[field]=receiverMetrics[field]??null}
   lastReport=output;return output
  };
  const resetRate=()=>{lastPaint=0;lastMetricsPoll=0;peakMBps=0;rateAt=Date.now();rateBytes=0;firstSendMs=null};
  const pollMetrics=async(sessionPath)=>{try{const r=await (await request(sessionPath+"/metrics",{timeoutMs:3000})).json();if(path===sessionPath&&r&&(!finalized||r.active===false))receiverMetrics={...r,snapshotAt:Date.now()}}catch{}};
  const progress=(n,submittedOnly=false)=>{const now=Date.now(),shown=!finalized&&n>=f.size&&f.size>0?f.size-1:n;if(shown!==0&&shown!==f.size&&now-lastPaint<200)return;lastPaint=now;if(now-rateAt>=500){peakMBps=Math.max(peakMBps,Math.max(0,shown-rateBytes)/(now-rateAt)/1000);rateAt=now;rateBytes=shown}const sessionPath=path;if(!finalized&&!metricsPending&&now-lastMetricsPoll>=2000){metricsPending=true;lastMetricsPoll=now;pollMetrics(sessionPath).finally(()=>{metricsPending=false})}showTransferMetrics(diagnostics({...liveTransfer,protocol:transferMode,bytes:shown,clientAcknowledgedBytes:submittedOnly?0:n,clientSubmittedBytes:Math.max(n,liveTransfer.submittedBytes||0),elapsedMs:now-started,chunkBytes:chunk,active:!finalized}));msg(tr(submittedOnly?"Đã gửi: ":"Đã nhận: ",submittedOnly?"Sent: ":"Received: ")+f.name+" · "+bytes(shown)+" / "+bytes(f.size)+" · "+(f.size?Math.floor(shown/f.size*100):100)+"% · "+(shown/Math.max(1,now-started)/1000).toFixed(1)+" MB/s"+(n>0&&n<f.size?" · ETA "+Math.ceil((f.size-n)*Math.max(1,now-started)/n/1000)+"s":""))};
  const completeTransfer=async(result,extra={})=>{
   const finishedAt=Date.now();finalized=true;upload=null;rememberUploadID(null);receiverMetrics=result.transferReport?{...result.transferReport,snapshotAt:Date.now()}:{};update(result);progress(f.size);if(!result.transferReport)await pollMetrics(path);
   showTransferMetrics(diagnostics({...liveTransfer,...completedTransferMetrics,...extra,protocol:transferMode,bytes:f.size,clientAcknowledgedBytes:f.size,clientSubmittedBytes:Math.max(f.size,liveTransfer.submittedBytes||0),chunkBytes:chunk,elapsedMs:finishedAt-started,active:false,verified:true}));
  };
  if(!parallel&&(ios||isSafari))transferMode+=" ("+fallbackReason+")";
  progress(0);
  msg(tr("Đang chuẩn bị phân đoạn đầu tiên: ","Preparing first segment: ")+f.name);
  if(streaming){
   const streamLanes=Math.max(1,Math.min(4,Math.ceil(f.size/streamChunk)));
   transferMode="HTTP Streaming "+streamLanes;let cursor=0,committed=0,stopped=false,lastAckAt=performance.now();
   const streamAbort=new AbortController(),abortStream=()=>streamAbort.abort();uploadAbortController.signal.addEventListener("abort",abortStream,{once:true});
   const metrics={readMs:0,waitMs:0,hashComputedBytes:0,hashMs:0,hashWallMs:0,hashWorkerWaitAccumulatedMs:0,ackMs:0,retries:0,segments:0,bytes:0,workers:0};
   try{
    let activeLanes=0,head=0,tail=0,ready=0,reserved=0,preparing=0,failure;
    const capacity=experimentalWebKit?Math.min(4,streamLanes+1):streamLanes+2,ring=new Array(capacity),running=new Set();
    const launch=(fn,done)=>{const task=Promise.resolve().then(fn).catch(e=>{stopped=true;failure=failure||e;streamAbort.abort()}).finally(()=>{done();running.delete(task)});running.add(task)};
    const prepare=async(offset,end)=>{
      checkUploadCancelled();const readStart=performance.now();const data=experimentalWebKit?await readUploadSlice(f,offset,end,isIOS):f.slice(offset,end);metrics.readMs+=performance.now()-readStart;
      if(stopped||streamAbort.signal.aborted)throw Error("Upload pipeline aborted");
      return {offset,end,data};
    };
    const send=async({offset,end,data})=>{
      for(let attempt=0;attempt<4;attempt++){checkUploadCancelled();if(stopped)throw Error("HTTP Streaming pipeline stopped");const ackStart=performance.now();liveTransfer.submittedBytes=(liveTransfer.submittedBytes||0)+(data.byteLength??data.size);if(firstSendMs===null){firstSendMs=Date.now()-availableAt;msg(tr("Đang gửi phân đoạn đầu tiên, chờ xác nhận: ","Sending first segment, awaiting acknowledgement: ")+f.name)}try{const response=await request(path+"/"+offset,{method:"POST",headers:{"Content-Type":"application/octet-stream"},body:data,timeoutMs:120000,signal:streamAbort.signal});if(uploadAck(await response.text())!==end)throw Error("Invalid segment acknowledgement");lastAckAt=performance.now();metrics.ackMs+=performance.now()-ackStart;metrics.segments++;metrics.bytes+=end-offset;committed+=end-offset;Object.assign(liveTransfer,{readMs:metrics.readMs,hashComputedBytes:0,hashMs:0,hashAccumulatedMs:0,hashWallMs:0,hashWorkerWaitAccumulatedMs:0,ackMs:metrics.ackMs,waitMs:0,retries:metrics.retries,clientAcknowledgedBytes:committed});progress(committed);break}catch(e){metrics.retries++;if(stopped||streamAbort.signal.aborted||e.code==="stale_request"||attempt===3||(e.http!=null&&!recoverableTransportError(e)))throw e;await new Promise(r=>setTimeout(r,300*(attempt+1)))}}
    };
    const pump=()=>{
     if(stopped)return;
     checkUploadCancelled();
     while(ready&&activeLanes<streamLanes){
      const item=ring[head];ring[head]=undefined;head=(head+1)%capacity;ready--;activeLanes++;liveTransfer.lanes=streamLanes;liveTransfer.configuredLanes=streamLanes;liveTransfer.activeLanes=activeLanes;liveTransfer.activeHTTPRequests=activeLanes;liveTransfer.workers=0;
      launch(()=>send(item),()=>{activeLanes--;liveTransfer.activeLanes=activeLanes;liveTransfer.activeHTTPRequests=activeLanes;reserved--});
     }
     liveTransfer.hashComputedBytes=0;liveTransfer.hashWorkerWaitAccumulatedMs=0;liveTransfer.hashWallMs=0;liveTransfer.hashMBps=0;liveTransfer.workerUtilization=0;liveTransfer.hashQueueDepth=0;liveTransfer.readyQueueDepth=ready;liveTransfer.hashingSegments=0;
     while(cursor<f.size&&reserved<capacity&&preparing<(isIOS?1:streamLanes)){
      const offset=cursor,end=Math.min(f.size,offset+streamChunk);cursor=end;reserved++;preparing++;
      launch(async()=>{const item=await prepare(offset,end);if(!stopped){ring[tail]=item;tail=(tail+1)%capacity;ready++}},()=>{preparing--});
     }
     metrics.peakBufferedSegments=Math.max(metrics.peakBufferedSegments||0,reserved);liveTransfer.prefetchCapacity=capacity;
    };
    const timer=setInterval(()=>{if(stopped)return;if(performance.now()-lastAckAt>120000){failure=Error("HTTP Streaming stalled: ACK timeout");stopped=true;streamAbort.abort()}},500);
    try{
     while(!stopped&&(cursor<f.size||reserved)){
      pump();if(running.size)await Promise.race(running);else if(reserved||cursor<f.size)throw Error("Pipeline stalled");
     }
    }catch(e){stopped=true;failure=failure||e}finally{clearInterval(timer);const settled=Promise.allSettled(Array.from(running));await (uploadCancelled||ended?Promise.race([settled,new Promise(r=>setTimeout(r,300))]):settled);ring.fill(undefined)}
    if(failure)throw failure;
   }catch(error){checkUploadCancelled();if(!recoverableTransportError(error))throw error;
    delete options.headers["X-OCP-New-Selection"];options.headers["X-OCP-Restart"]="1";options.headers["X-OCP-Restart-Session"]=upload;
    options.headers["X-OCP-Request-ID"]=newUploadRequestID();options.headers["X-OCP-Parallel"]="2";delete options.headers["X-OCP-Segment-Bytes"];
    streaming=false;parallel=true;chunk=4*1024*1024;upload=await startTransport();if(!/^[0-9a-f-]{36}$/i.test(upload))throw Error("Invalid upload ID");rememberUploadID(upload);
    delete options.headers["X-OCP-Restart"];delete options.headers["X-OCP-Restart-Session"];
    path="/upload/"+upload;fallbackReason="HTTP Streaming fallback: "+String(error.message||error);
    activeTransport="http-parallel";fallbackLevel=1;transferMode="HTTP Parallel";liveTransfer={};receiverMetrics={};started=Date.now();resetRate();progress(0);
   }finally{uploadAbortController.signal.removeEventListener("abort",abortStream);if(streaming){const report=diagnostics({...receiverMetrics,...liveTransfer,...metrics,acknowledgedBytes:metrics.bytes,protocol:transferMode,lanes:streamLanes,internet,sessionInitMs:started-sessionStart,chunkBytes:streamChunk,experimentalWebKit,firstSendMs,elapsedMs:Date.now()-started});completedTransferMetrics=report;console.info("OCP transfer metrics",report);showTransferMetrics(report)}}
  }
  if(!streaming&&parallel){
   transferMode="HTTP Parallel";let cursor=0,committed=0;
   const profile=fastPathProfile(experimentalWebKit,internet,serverMax,Math.ceil(f.size/4194304),Number(navigator.deviceMemory)||0,receiverBytes),budgetBytes=profile.budget;
   const controller=adaptiveUploadController(profile.lanes,Math.ceil(f.size/4194304),4194304,internet,budgetBytes,rememberedLanes()),count=controller.max;
   let stopped=false,lastAckAt=performance.now();
   const parallelAbort=new AbortController(),abortParallel=()=>parallelAbort.abort();uploadAbortController.signal.addEventListener("abort",abortParallel,{once:true});
   const metrics={readMs:0,waitMs:0,hashComputedBytes:0,hashMs:0,hashWallMs:0,hashWorkerWaitAccumulatedMs:0,ackMs:0,retries:0,segments:0,bytes:0,workers:0};
   try{
    let starvationMs=0,starvationStart=null;
    let activeLanes=0,windowStart=performance.now(),windowBytes=0,windowAck=0,windowSegments=0,windowRetries=0;
    // Fixed ring slots cover reading, ready queue and sending together.
    const capacity=Math.max(1,Math.min(Math.floor(budgetBytes/4194304),count+8)),ring=new Array(capacity);
    let head=0,tail=0,ready=0,reserved=0,preparing=0,failure;
    const running=new Set();
    const launch=(fn,done)=>{const task=Promise.resolve().then(fn).catch(e=>{stopped=true;failure=failure||e;parallelAbort.abort()}).finally(()=>{done();running.delete(task)});running.add(task)};
    const prepare=async(offset,end)=>{
      checkUploadCancelled();const readStart=performance.now();const data=experimentalWebKit?await readUploadSlice(f,offset,end,isIOS):f.slice(offset,end);metrics.readMs+=performance.now()-readStart;
      if(stopped||parallelAbort.signal.aborted)throw Error("Upload pipeline aborted");
      return {offset,end,data};
    };
    const send=async({offset,end,data})=>{
      for(let attempt=0;attempt<5;attempt++){checkUploadCancelled();if(stopped)throw Error("HTTP Parallel pipeline stopped");const ackStart=performance.now();liveTransfer.submittedBytes=(liveTransfer.submittedBytes||0)+(data.byteLength??data.size);if(firstSendMs===null){firstSendMs=Date.now()-availableAt;msg(tr("Đang gửi phân đoạn đầu tiên, chờ xác nhận: ","Sending first segment, awaiting acknowledgement: ")+f.name)}try{const response=await request(path+"/"+offset,{method:"POST",headers:{"Content-Type":"application/octet-stream"},body:data,timeoutMs:45000,signal:parallelAbort.signal});if(uploadAck(await response.text())!==end)throw Error("Invalid segment acknowledgement");lastAckAt=performance.now();metrics.ackMs+=performance.now()-ackStart;windowAck+=performance.now()-ackStart;windowSegments++;windowBytes+=end-offset;metrics.segments++;metrics.bytes+=end-offset;committed+=end-offset;Object.assign(liveTransfer,{readMs:metrics.readMs,hashComputedBytes:0,hashMs:0,hashAccumulatedMs:0,hashWallMs:0,hashWorkerWaitAccumulatedMs:0,ackMs:metrics.ackMs,waitMs:0,retries:metrics.retries,clientAcknowledgedBytes:committed});progress(committed);break}catch(e){metrics.retries++;windowRetries++;if(stopped||parallelAbort.signal.aborted||e.code==="stale_request"||attempt===4||(e.http!=null&&!recoverableTransportError(e)))throw e;await new Promise(r=>setTimeout(r,300*(attempt+1)))}}
    };
    const target=()=>controller.target;
    const pump=()=>{
     if(stopped)return;
     checkUploadCancelled();
     while(ready&&activeLanes<target()){
      const item=ring[head];ring[head]=undefined;head=(head+1)%capacity;ready--;activeLanes++;liveTransfer.lanes=target();liveTransfer.configuredLanes=target();liveTransfer.activeLanes=activeLanes;liveTransfer.workers=0;
      launch(()=>send(item),()=>{activeLanes--;liveTransfer.activeLanes=activeLanes;reserved--});
     }
     const now=performance.now();const starving=ready===0&&activeLanes<target()&&cursor<f.size;
     if(starving&&starvationStart===null)starvationStart=now;
     if(!starving&&starvationStart!==null){starvationMs+=now-starvationStart;starvationStart=null}
     liveTransfer.networkStarvationMs=starvationMs+(starvationStart===null?0:now-starvationStart);liveTransfer.activeHTTPRequests=activeLanes;liveTransfer.hashComputedBytes=0;liveTransfer.hashWorkerWaitAccumulatedMs=0;liveTransfer.hashWallMs=0;liveTransfer.secureContext=globalThis.isSecureContext===true;liveTransfer.nativeWebCrypto=!!globalThis.crypto?.subtle;liveTransfer.hashMBps=0;liveTransfer.workerUtilization=0;
     const budget=Math.min(capacity,target()+(experimentalWebKit?2:4));
     while(cursor<f.size&&reserved<budget&&preparing<(isIOS?1:Math.max(2,target()))){
      const offset=cursor,end=Math.min(f.size,offset+4194304);cursor=end;reserved++;preparing++;
      launch(async()=>{const item=await prepare(offset,end);if(!stopped){ring[tail]=item;tail=(tail+1)%capacity;ready++}},()=>{preparing--});
     }
     metrics.peakBufferedSegments=Math.max(metrics.peakBufferedSegments||0,reserved);liveTransfer.prefetchCapacity=budget;liveTransfer.hashQueueDepth=0;liveTransfer.readyQueueDepth=ready;liveTransfer.hashingSegments=0;
    };
    const timer=setInterval(()=>{if(stopped)return;const now=performance.now();if(now-lastAckAt>45000){failure=Error("HTTP Parallel stalled: ACK timeout");stopped=true;parallelAbort.abort();return}if(windowSegments>=(internet?2:4)&&now-windowStart>=(internet?2000:1000)){controller.observe(windowBytes/Math.max(1,now-windowStart),windowAck/windowSegments,windowRetries);windowStart=now;windowBytes=windowAck=windowSegments=windowRetries=0}transferMode="HTTP Parallel "+target()},250);
    try{
     transferMode="HTTP Parallel "+target();
     while(!stopped&&(cursor<f.size||reserved)){
      pump();if(running.size)await Promise.race(running);else if(reserved||cursor<f.size)throw Error("Pipeline stalled");
     }
    }catch(e){stopped=true;failure=failure||e}finally{clearInterval(timer);const settled=Promise.allSettled(Array.from(running));await (uploadCancelled||ended?Promise.race([settled,new Promise(r=>setTimeout(r,300))]):settled);ring.fill(undefined)}
    if(failure)throw failure;
    if(metrics.segments>=32)rememberLanes(controller.optimal);
   }catch(error){checkUploadCancelled();if(!recoverableTransportError(error))throw error;
    // All worker/network tasks were drained. Restart only the exact owned upload
    // with a fresh request ID; no new QR or file selection.
    delete options.headers["X-OCP-New-Selection"];options.headers["X-OCP-Restart"]="1";options.headers["X-OCP-Restart-Session"]=upload;
    options.headers["X-OCP-Request-ID"]=newUploadRequestID();delete options.headers["X-OCP-Parallel"];delete options.headers["X-OCP-Segment-Bytes"];
    parallel=false;upload=await startTransport();if(!/^[0-9a-f-]{36}$/i.test(upload))throw Error("Invalid upload ID");rememberUploadID(upload);
    delete options.headers["X-OCP-Restart"];delete options.headers["X-OCP-Restart-Session"];
    path="/upload/"+upload;parallelFailure="HTTP Parallel fallback: "+String(error.message||error);fallbackReason=parallelFailure;
    activeTransport="legacy-compatibility";fallbackLevel=2;transferMode="Legacy HTTP";liveTransfer={};receiverMetrics={};started=Date.now();resetRate();progress(0);
   }finally{uploadAbortController.signal.removeEventListener("abort",abortParallel);if(parallel){const report=diagnostics({...receiverMetrics,...liveTransfer,...metrics,acknowledgedBytes:metrics.bytes,protocol:transferMode,lanes:controller.target,internet,sessionInitMs:started-sessionStart,chunkBytes:4194304,experimentalWebKit,firstSendMs,elapsedMs:Date.now()-started});completedTransferMetrics=report;console.info("OCP transfer metrics",report);showTransferMetrics(report)}}
  }
  for(let offset=(streaming||parallel)?f.size:0;offset<f.size;){
   checkUploadCancelled();
   const end=Math.min(offset+chunk,f.size);
   // Read once and retry the exact same bytes if the network or response fails.
   const buffer=await readUploadSlice(f,offset,end,ios);let next;
   for(let attempt=0;attempt<attempts;attempt++){
    checkUploadCancelled();
    try{
     if(firstSendMs===null)firstSendMs=Date.now()-availableAt;
     liveTransfer.submittedBytes=(liveTransfer.submittedBytes||0)+buffer.byteLength;
     next=uploadAck(await (await request(path+"/"+offset,{method:"POST",headers:{"Content-Type":"application/octet-stream"},body:buffer,timeoutMs:timeout})).text());
     if(next!==end){const err=Error(tr("Sai vị trí dữ liệu","Unexpected upload offset"));err.retryable=true;throw err}
     break;
    }catch(e){
     checkUploadCancelled();
     if(!e.retryable&&!recoverableTransportError(e))throw e;
     liveTransfer.retries=(liveTransfer.retries||0)+1;
     // A retry sends the exact same bytes; receiver deduplicates only after exact byte comparison.
     if(attempt===attempts-1)throw e;
     msg(tr("Đang thử lại phần tải lên: ","Retrying upload chunk: ")+f.name+" · "+bytes(offset)+" / "+bytes(f.size));
     await new Promise(r=>setTimeout(r,500*(attempt+1)))
    }
   }
   if(next!==end)throw Error(tr("Sai vị trí dữ liệu","Unexpected upload offset"));
   offset=next;liveTransfer.clientAcknowledgedBytes=offset;progress(offset)
  }
  checkUploadCancelled();
  msg(tr("Đang lưu tệp trên Mac: ","Saving file on Mac: ")+f.name);
  if(!parallel)showTransferMetrics(diagnostics({protocol:transferMode,firstSendMs,bytes:f.size,acknowledgedBytes:f.size,chunkBytes:chunk,elapsedMs:Date.now()-started}));
  const transferElapsedMs=Date.now()-started;
  // Finish is idempotent on the server, so a dropped response is safe to retry.
  let result;
  for(let attempt=0;attempt<3;attempt++){
   checkUploadCancelled();
   try{result=await (await request(path+"/finish",{method:"POST",timeoutMs:120000})).json();break}
   catch(e){checkUploadCancelled();if(attempt===2||(e.http!=null&&!e.retryable&&e.code!=="paste_busy"&&e.code!=="updating"))throw e;await new Promise(r=>setTimeout(r,750*(attempt+1)))}
  }
  await completeTransfer(result,{transferElapsedMs,transferSustainedMBps:f.size/Math.max(1,transferElapsedMs)/1000});
 }}catch(e){if(upload&&!ended&&/^[0-9a-f-]{36}$/i.test(upload)){try{await request("/upload/"+upload+"/cancel",{method:"POST",timeoutMs:3000});rememberUploadID(null)}catch{}}if(!ended){if(lastReport)showTransferMetrics({...lastReport,active:false,error:String(e.message||e),httpStatus:e.http??null,errorCode:e.code??null});msg(e.message,true)}}
 finally{clearInterval(heartbeat);uploading=false;currentXHR=null;if(currentUploadAbort===uploadAbortController)currentUploadAbort=null;$("files").value="";$("folders").value="";setBusy(false);pumpPreviews()}
}
if(typeof localDestination==="function"&&typeof persistDestination==="function"&&$("uploaddestination")){
 $("uploaddestination").value=localDestination()||"clipboard";
 $("uploaddestination").addEventListener("change",()=>persistDestination($("uploaddestination").value));
}
$("files").onchange=()=>{const files=Array.from($("files").files);return uploadFiles(async()=>files)};
$("folders").onchange=()=>{const files=Array.from($("folders").files);return uploadFiles(async()=>zipPickedFolders(files))};
setInterval(()=>{if(ended||!ready)return;if(deadline===null){$("timer").textContent="∞";return}const sec=Math.max(0,Math.ceil((deadline-Date.now())/1000));$("timer").textContent=String(Math.floor(sec/60)).padStart(2,"0")+":"+String(sec%60).padStart(2,"0")},1000);
setInterval(async()=>{if(!ready||ended||uploading)return;try{const r=await fetch("/session",{headers:{Authorization:"Bearer "+key,"X-OCP-Device-ID":deviceID},cache:"no-store"});if(ended)return;if(r.status===403){endSession();return}if(r.ok)sessionStatus(await r.json())}catch{}},5000);setBusy(false);if(validKey(key))run();else endSession();
</script></body></html>
"""#
}

private struct OCPPhoneButton:ButtonStyle {
    let accent:Color
    let surface:Color
    var primary=false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.semibold)).padding(.horizontal,13).padding(.vertical,10)
            .foregroundStyle(primary ? accent : Color.primary)
            .background(primary ? accent.opacity(0.19) : Color.primary.opacity(0.065),in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.42)
    }
}
func ocpPhoneTunnelSelfTest()->Bool{
    let id=UUID(),other=UUID()
    guard let base=URL(string:"https://example.trycloudflare.com"),
          let probe=URL(string:OCPQuickTunnel.healthPath(id),relativeTo:base)?.absoluteURL,
          let ok=HTTPURLResponse(url:probe,statusCode:200,httpVersion:nil,headerFields:nil),
          let unavailable=HTTPURLResponse(url:probe,statusCode:503,httpVersion:nil,headerFields:nil),
          let wrong=HTTPURLResponse(url:base,statusCode:200,httpVersion:nil,headerFields:nil) else{return false}
    return probe==base.appendingPathComponent("ocp-health").appendingPathComponent(id.uuidString)
        && OCPQuickTunnel.isReady(OCPQuickTunnel.healthBody(id),ok,expected:probe,id:id)
        && !OCPQuickTunnel.isReady(OCPQuickTunnel.healthBody(other),ok,expected:probe,id:id)
        && !OCPQuickTunnel.isReady(OCPQuickTunnel.healthBody(id),unavailable,expected:probe,id:id)
        && !OCPQuickTunnel.isReady(OCPQuickTunnel.healthBody(id),wrong,expected:probe,id:id)
        && OCPQuickTunnel.readyTimeout==15 && OCPQuickTunnel.probeTimeout<OCPQuickTunnel.readyTimeout
        && OCPQuickTunnel.connectionBudget(allowed:true,localIP:"192.168.1.2")==15
        && OCPQuickTunnel.connectionBudget(allowed:false,localIP:"192.168.1.2")==75
        && OCPQuickTunnel.connectionBudget(allowed:true,localIP:nil)==75
        && OCPQuickTunnel.transports(preferred:"quic")==["quic","http2"]
        && OCPQuickTunnel.transports(preferred:nil)==["http2","quic"]
        && OCPQuickTunnel.transports(preferred:"invalid")==["http2","quic"]
        && OCPQuickTunnel.registered("INF Registered tunnel connection connIndex=0")
        && !OCPQuickTunnel.registered("INF Requesting new quick Tunnel")
        && OCPQuickTunnel.parsePublicDNS(Data(#"{"Status":0,"Answer":[{"type":1,"data":"192.0.2.1"}]}"#.utf8)) == .ready
        && OCPQuickTunnel.parsePublicDNS(Data(#"{"Status":3}"#.utf8)) == .pending
        && OCPQuickTunnel.parsePublicDNS(Data(#"{"Status":0,"Answer":[]}"#.utf8)) == .pending
        && OCPQuickTunnel.parsePublicDNS(Data(#"{"Status":2}"#.utf8)) == .unavailable
        && OCPQuickTunnel.parsePublicDNS(Data("invalid".utf8)) == .unavailable
        && OCPQuickTunnel.waitForPublicDNS(.pending,elapsed:5)
        && !OCPQuickTunnel.waitForPublicDNS(.pending,elapsed:6)
        && !OCPQuickTunnel.waitForPublicDNS(.unavailable,elapsed:1)
        && OCPQuickTunnel.shouldRefreshHostname(publicDNS:.ready,systemDNSFailureFor:10,hasAlternative:true)
        && !OCPQuickTunnel.shouldRefreshHostname(publicDNS:.ready,systemDNSFailureFor:9,hasAlternative:true)
        && !OCPQuickTunnel.shouldRefreshHostname(publicDNS:.pending,systemDNSFailureFor:20,hasAlternative:true)
        && !OCPQuickTunnel.shouldRefreshHostname(publicDNS:.ready,systemDNSFailureFor:20,hasAlternative:false)
        && OCPQuickTunnel.dnsFailure(NSURLErrorCannotFindHost)
        && OCPQuickTunnel.dnsFailure(NSURLErrorDNSLookupFailed)
        && !OCPQuickTunnel.dnsFailure(NSURLErrorTimedOut)
        && !OCPQuickTunnel.shouldSwitchTransport(elapsed:60,registered:true,hasURL:true,dnsPending:true,hasAlternative:true)
        && !OCPQuickTunnel.shouldSwitchTransport(elapsed:9,registered:false,hasURL:true,dnsPending:true,hasAlternative:true)
        && OCPQuickTunnel.shouldSwitchTransport(elapsed:15,registered:false,hasURL:true,dnsPending:true,hasAlternative:true)
        && OCPQuickTunnel.shouldSwitchTransport(elapsed:8,registered:false,hasURL:false,dnsPending:false,hasAlternative:true)
        && !OCPQuickTunnel.shouldSwitchTransport(elapsed:7,registered:false,hasURL:false,dnsPending:false,hasAlternative:true)
        && !OCPQuickTunnel.shouldSwitchTransport(elapsed:60,registered:false,hasURL:false,dnsPending:false,hasAlternative:false)
        && OCPQuickTunnel.publicURL("failed POST https://api.trycloudflare.com/tunnel")==nil
        && OCPQuickTunnel.publicURL("INF | https://api.trycloudflare.com |")==nil
        && OCPQuickTunnel.publicURL("failed https://api.trycloudflare.com/tunnel\nINF | https://example.trycloudflare.com |")==base
        && OCPQuickTunnel.publicURL("https://example.trycloudflare.com")==base
        && !OCPQuickTunnel.mayFallback(allowed:false,localIP:"192.168.1.2")
        && !OCPQuickTunnel.mayFallback(allowed:true,localIP:nil)
        && OCPQuickTunnel.mayFallback(allowed:true,localIP:"192.168.1.2")
}
func ocpPhoneSelectionSelfTest()->Bool{
    let ids=(0..<5000).map{_ in UUID()}
    let eligible=Set(ids)
    let all=OCPPhoneSession.addingSelection([],visible:ids,eligible:eligible)
    let kept=OCPPhoneSession.addingSelection(Set(ids.suffix(2)),visible:Array(ids.prefix(3000)),eligible:eligible)
    let subset=Set(ids.prefix(7))
    let pruned=OCPPhoneSession.addingSelection(Set(ids.suffix(1)),visible:ids,eligible:subset)
    return all==eligible && all.count==5000 && kept==Set(ids.prefix(3000)).union(ids.suffix(2)) && pruned==subset
}
struct OCPPhoneManagerView: View {
    @ObservedObject var store:Store
    @ObservedObject private var session=OCPPhoneSession.shared
    @ClipboardViewState private var minutesDraft="5"
    @FocusState private var minutesFocused:Bool
    @ClipboardViewState private var confirmCloudDownload=false
    @ClipboardViewState private var linkCopySucceeded:Bool? = nil
    let onClose:()->Void
    let onSizeChange:(CGSize)->Void
    @Environment(\.colorScheme) private var scheme
    @ClipboardViewState private var typeFilter="All types"
    private var palette:OCPTheme{store.appearancePalette(light:scheme == .light)}
    private var accent:Color{store.themeAccent}
    private var filtered:[Clip]{store.clips.filter{clip in
        OCPPhoneSession.eligible(clip) && (typeFilter=="All types" || clip.kind==typeFilter) &&
        (session.search.isEmpty || (clip.summary+" "+clip.app+" "+clip.kind).localizedCaseInsensitiveContains(session.search))
    }}
    private func modeTitle(_ mode:OCPPhoneMode)->String {
        switch mode {
        case .auto:return store.local("Tự động","Auto")
        case .local:return store.local("Nội bộ","Local")
        case .internet:return "Internet"
        }
    }
    private func modeIcon(_ mode:OCPPhoneMode)->String {
        switch mode{case .auto:return "sparkles";case .local:return "wifi";case .internet:return "globe"}
    }
    private var modePicker:some View {
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:6){
                ForEach(OCPPhoneMode.allCases){mode in
                    Button{session.chooseMode(mode)}label:{
                        Label(modeTitle(mode),systemImage:modeIcon(mode)).font(.system(size:12,weight:.semibold))
                            .frame(maxWidth:.infinity).padding(.vertical,10)
                            .foregroundStyle(session.mode==mode ? accent : Color.secondary)
                            .background(session.mode==mode ? accent.opacity(0.17) : Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:9,style:.continuous))
                    }.buttonStyle(.plain)
                }
            }
            Label(session.suggestedMode == .local ? store.local("Cùng Wi-Fi / hotspot, không cần Internet.","Same Wi-Fi / hotspot, works offline.") : store.local("Kết nối từ xa qua HTTPS bằng mã QR riêng.","Remote HTTPS connection using your private QR."),systemImage:modeIcon(session.suggestedMode)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if session.suggestedMode == .internet && !session.networkAvailable{
                Text(store.local("Chưa phát hiện kết nối mạng.","No network connection detected.")).font(.caption).foregroundStyle(.orange)
            }
        }.padding(12).background(palette.surface,in:RoundedRectangle(cornerRadius:14,style:.continuous))
    }
    private func qr(_ address:String)->NSImage? {
        guard let filter=CIFilter(name:"CIQRCodeGenerator") else{return nil}
        filter.setValue(Data(address.utf8),forKey:"inputMessage")
        filter.setValue("M",forKey:"inputCorrectionLevel")
        guard let image=filter.outputImage?.transformed(by:CGAffineTransform(scaleX:8,y:8)),let cg=CIContext().createCGImage(image,from:image.extent) else{return nil}
        return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
    }
    private func kindIcon(_ kind:String)->String {
        switch kind{case "Text":return "text.alignleft";case "Rich text":return "doc.richtext";case "Image":return "photo";case "Files":return "folder";default:return "doc.on.doc"}
    }
    private func clipRow(_ clip:Clip)->some View{
        let selected=session.selected.contains(clip.id)
        return Button{session.choose(clip.id,!selected)}label:{
            HStack(spacing:10){
                Group {
                    if clip.kind == "Image", let thumbnail = ClipboardThumbnailCache.shared.thumbnail(clip) {
                        Image(nsImage:thumbnail).resizable().scaledToFit().padding(2)
                    } else {
                        Image(systemName:kindIcon(clip.kind)).font(.system(size:16,weight:.medium)).foregroundStyle(accent)
                    }
                }.frame(width:38,height:38)
                    .background(accent.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
                    .clipShape(RoundedRectangle(cornerRadius:9))
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:4){
                    Text(clip.summary).font(.system(size:13,weight:.medium)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(store.tr(clip.kind)+" · "+clip.app).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength:3)
                Image(systemName:selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? accent : Color.secondary).font(.system(size:19))
            }.padding(9).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                .background(selected ? accent.opacity(0.14) : Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:10,style:.continuous))
        }.buttonStyle(.plain).accessibilityLabel(clip.summary).accessibilityValue(selected ? store.local("Đã chọn","Selected") : store.local("Chưa chọn","Not selected"))
    }
    private var selectionPanel:some View{
        VStack(alignment:.leading,spacing:10){
            HStack{
                Text(store.local("Chọn nội dung chia sẻ","Shared content")).font(.headline)
                Spacer()
                Text(store.local("Đã chọn \(session.selected.count)","\(session.selected.count) selected")).font(.system(.caption,design:.monospaced)).foregroundStyle(accent)
            }
            HStack(spacing:8){
                HStack(spacing:8){
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField(store.local("Tìm nội dung…","Search clipboard…"),text:$session.search).textFieldStyle(.plain)
                }.padding(10).background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:9))
                Menu{
                    ForEach(["All types","Text","Rich text","Image","Files","Other"],id:\.self){kind in Button(store.tr(kind)){typeFilter=kind}}
                }label:{Label(store.tr(typeFilter),systemImage:"line.3.horizontal.decrease").font(.caption)}.menuStyle(.borderlessButton).fixedSize()
            }
            if filtered.isEmpty{Text(store.local("Không có mục phù hợp","No matching items")).font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,minHeight:55)}
            else{
                ScrollView{
                    LazyVStack(spacing:6){ForEach(filtered){clipRow($0)}}.padding(.horizontal,2)
                }.frame(height:238).ocpSoftScrollEdges()
            }
            HStack{
                Text(store.local("Chỉ chia sẻ các mục đã chọn.","Only selected items are shared.")).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength:6)
                Button(session.search.isEmpty && typeFilter=="All types" ? store.local("Chọn tất cả","Select all") : store.local("Chọn kết quả","Select results")){
                    session.chooseAll(filtered,from:store.clips)
                }.buttonStyle(.plain).foregroundStyle(accent).disabled(!filtered.contains{!session.selected.contains($0.id)})
                Button(store.local("Bỏ chọn hết","Clear all")){session.selected.removeAll()}.buttonStyle(.plain).foregroundStyle(accent).disabled(session.selected.isEmpty)
            }
        }.padding(12).background(palette.surface,in:RoundedRectangle(cornerRadius:14,style:.continuous))
    }
    private var consentPanel:some View{
        VStack(alignment:.leading,spacing:9){
            Toggle(isOn:Binding(get:{session.consent},set:{session.setConsent($0)})){
                Text(session.suggestedMode == .internet ? store.local("Cho phép thiết bị có mã QR riêng truy cập qua Cloudflare HTTPS và thêm, sửa, xóa nội dung. Không chia sẻ mã QR hoặc thông tin nhạy cảm.","Allow devices with the private QR to access selected items through Cloudflare HTTPS, including add/edit/delete. Never share the QR or secrets.") : store.local("Tôi tin cậy mạng này và cho phép thêm, sửa, xóa nội dung. Kết nối nội bộ không được mã hóa.","I trust this network and allow add/edit/delete. Local HTTP is not encrypted.")).font(.caption).fixedSize(horizontal:false,vertical:true)
            }.toggleStyle(.checkbox)
            if session.suggestedMode == .internet {
                Toggle(isOn:$session.allowLocalFallback){
                    Text(store.local("Tự chuyển sang nội bộ nếu Internet quá 15 giây (chỉ trên mạng tin cậy, HTTP không mã hóa).","Auto-switch to local if Internet takes over 15 seconds (trusted network only, unencrypted HTTP).")).font(.caption).fixedSize(horizontal:false,vertical:true)
                }.toggleStyle(.checkbox).disabled(!session.consent)
            }
            Text(store.local("Không giới hạn số mục và dung lượng tệp. Trên web có thể kéo thả thư mục để tự đóng ZIP.","No item count or file size limit. Drop folders on the web page to package as ZIP.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Button{
                if session.suggestedMode == .internet && !OCPQuickTunnel.hasVerifiedArchive(){confirmCloudDownload=true}
                else{session.start(store)}
            }label:{Label(store.local("Tạo mã QR","Create QR"),systemImage:"qrcode").frame(maxWidth:.infinity)}
                .buttonStyle(OCPPhoneButton(accent:accent,surface:palette.surface,primary:true)).disabled(!session.consent || !store.canManagePhoneClips)
        }.padding(12).background(palette.surface,in:RoundedRectangle(cornerRadius:14,style:.continuous))
    }
    private var cloudSetupPanel:some View{
        VStack(spacing:9){
            switch session.cloudStage {
            case .downloading:
                Text(store.local("Đang tải Cloudflared…","Downloading Cloudflared…")).font(.caption.weight(.semibold))
                if session.downloadTotal>0 {
                    let fraction=min(1,max(0,Double(session.downloadedBytes)/Double(session.downloadTotal)))
                    ProgressView(value:fraction).frame(maxWidth:290)
                    Text("\(Int(fraction*100))% · "+ByteCountFormatter.string(fromByteCount:session.downloadedBytes,countStyle:.file)+" / "+ByteCountFormatter.string(fromByteCount:session.downloadTotal,countStyle:.file)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }else{
                    ProgressView().controlSize(.small)
                    Text(ByteCountFormatter.string(fromByteCount:session.downloadedBytes,countStyle:.file)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            case .verifying:
                ProgressView().controlSize(.small);Text(store.local("Đang xác minh SHA-256…","Verifying SHA-256…")).font(.caption)
            case .installing:
                ProgressView().controlSize(.small);Text(store.local("Đang giải nén và cài Cloudflared…","Extracting and installing Cloudflared…")).font(.caption)
            case .checking:
                ProgressView().controlSize(.small);Text(store.local("Đang kiểm tra Cloudflared…","Checking Cloudflared…")).font(.caption)
            case .connecting:
                HStack(spacing:14){
                    ProgressView().controlSize(.small)
                    VStack(alignment:.leading,spacing:4){
                        Text(store.local("Đang kết nối Internet…","Connecting to Internet…")).font(.headline)
                        Text(session.allowLocalFallback && session.connectionBudget==OCPQuickTunnel.readyTimeout ? store.local("Tự chuyển sang nội bộ nếu chờ quá lâu.","Switch to local if the connection times out.") : store.local("Tự thử lại bằng giao thức khác nếu cần.","Retry with another transport if needed.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                    Spacer()
                }
                TimelineView(.periodic(from:Date(),by:0.25)){context in
                    let elapsed=max(0,context.date.timeIntervalSince(session.connectingSince ?? context.date))
                    let remaining=max(0,Int(ceil(session.connectionBudget-elapsed)))
                    VStack(alignment:.leading,spacing:5){
                        ProgressView(value:min(elapsed,session.connectionBudget),total:session.connectionBudget).tint(accent)
                        HStack(spacing:10){
                            Label(store.local("Đã chờ ","Elapsed ")+String(Int(elapsed))+store.local(" giây"," sec"),systemImage:"clock")
                            Divider().frame(height:14)
                            Text((session.allowLocalFallback && session.connectionBudget==OCPQuickTunnel.readyTimeout ? store.local("Tự chuyển sau ","Switch in ") : store.local("Hết thời gian sau ","Timeout in "))+String(remaining)+store.local(" giây"," sec"))
                        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            default:
                if session.connectionFailed {
                    HStack(spacing:12){
                        Image(systemName:"exclamationmark.triangle").font(.title2).foregroundStyle(.orange)
                        VStack(alignment:.leading,spacing:4){
                            Text(store.local("Chưa kết nối được Internet","Internet connection unavailable")).font(.headline)
                            Text(store.local("Thử lại hoặc chuyển sang nội bộ.","Retry or switch to local.")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }else{
                    ProgressView().controlSize(.small);Text(store.local("Đang tạo QR nội bộ…","Preparing local QR…")).font(.caption)
                }
            }
        }
    }
    private func applyDuration(_ value:String){
        guard session.setDuration(value) else{return}
        minutesDraft=String(session.durationMinutes)
        minutesFocused=false
    }
    private var canCopySharingLink:Bool{
        session.active && !session.address.isEmpty && (session.expires.map{Date()<$0} ?? true)
    }
    private func copySharingLink(){
        guard canCopySharingLink else{linkCopySucceeded=nil;return}
        let board=NSPasteboard.general
        let item=NSPasteboardItem()
        // The QR URL contains a session credential; never capture it into OCP history.
        guard item.setString(session.address,forType:.string) else{linkCopySucceeded=false;return}
        _=item.setData(Data(),forType:NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        board.clearContents()
        let ok=board.writeObjects([item])
        store.lastChange=board.changeCount
        linkCopySucceeded=ok
        if ok{store.playCue(.copy)}
    }
    private var sharingStatus:some View{
        VStack(alignment:.leading,spacing:8){
            if session.connected{
                Label(store.local("Điện thoại đã kết nối","Phone connected"),systemImage:"checkmark.circle.fill")
                    .foregroundStyle(.green).font(.caption).fixedSize(horizontal:false,vertical:true)
            }
            TimelineView(.periodic(from:Date(),by:1)){_ in
                if !session.address.isEmpty{
                    Text(session.durationMinutes==0 ? store.local("Chia sẻ không giới hạn thời gian","Unlimited duration") : store.local("Còn lại ","Remaining ")+session.remainingLabel())
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
    private var activePanel:some View{
        VStack(alignment:.leading,spacing:14){
            if !session.address.isEmpty,let image=qr(session.address){
                VStack(spacing:10){
                    Image(nsImage:image).interpolation(.none).resizable().scaledToFit()
                        .frame(width:320,height:320).padding(12)
                        .background(Color.white,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                        .accessibilityLabel(store.local("Mã QR chia sẻ","Sharing QR code"))
                    HStack(alignment:.center,spacing:10){
                        Label(session.effectiveMode == .internet ? "Internet" : store.local("Nội bộ","Local"),systemImage:session.effectiveMode == .internet ? "globe" : "wifi")
                            .font(.headline).foregroundStyle(accent)
                        Text(session.effectiveMode == .internet ? store.local("Quét mã QR để kết nối ngay.","Scan QR to connect directly.") : store.local("Kết nối điện thoại và Mac cùng mạng Wi-Fi, rồi quét mã QR.","Scan QR on the same Wi-Fi / hotspot."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        sharingStatus
                    }.frame(maxWidth:.infinity,alignment:.center)
                    Button{copySharingLink()}label:{
                        Label(linkCopySucceeded == true ? store.local("Đã sao chép link","Link copied") : store.local("Sao chép link","Copy link"),systemImage:linkCopySucceeded == true ? "checkmark" : "link")
                            .frame(maxWidth:.infinity)
                    }.buttonStyle(OCPPhoneButton(accent:accent,surface:palette.surface)).disabled(!canCopySharingLink)
                        .help(store.local("Chỉ gửi link cho người bạn tin cậy.","Share this link only with people you trust."))
                    if linkCopySucceeded == false{
                        Text(store.local("Không sao chép được link. Thử lại.","Could not copy link. Try again.")).font(.caption).foregroundStyle(.orange)
                    }
                }.frame(maxWidth:.infinity,alignment:.center)
            }else{
                cloudSetupPanel.padding(14).frame(maxWidth:.infinity,alignment:.leading)
                    .background(palette.surface,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                sharingStatus
            }
            VStack(alignment:.leading,spacing:9){
                Label(store.local("Thời gian chia sẻ","Sharing duration"),systemImage:"clock").font(.subheadline.weight(.semibold))
                HStack(spacing:8){
                    HStack(spacing:5){
                        TextField(store.local("Số phút","Minutes"),text:$minutesDraft).ocpField().frame(width:58).focused($minutesFocused).onSubmit{applyDuration(minutesDraft)}
                        Text(store.local("phút","min")).font(.caption).foregroundStyle(.secondary)
                    }.padding(10).background(palette.canvas,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                    Button{applyDuration(minutesDraft)}label:{Label(store.local("Áp dụng","Apply"),systemImage:"checkmark").frame(maxWidth:.infinity)}
                        .buttonStyle(OCPPhoneButton(accent:accent,surface:palette.canvas,primary:true)).disabled((Int(minutesDraft) ?? 0)<=0)
                    Button{applyDuration("0")}label:{Label(store.local("Không giới hạn","Unlimited"),systemImage:"infinity").fixedSize()}
                        .buttonStyle(OCPPhoneButton(accent:accent,surface:palette.canvas,primary:session.durationMinutes==0))
                }
            }.padding(12).background(palette.surface,in:RoundedRectangle(cornerRadius:14,style:.continuous))
            HStack(spacing:8){
                Button{session.chooseMode(session.effectiveMode == .local ? .internet : .local)}label:{Label(session.effectiveMode == .local ? store.local("Chuyển sang Internet","Switch to Internet") : store.local("Chuyển sang nội bộ","Switch to local"),systemImage:"arrow.left.arrow.right").frame(maxWidth:.infinity)}
                    .buttonStyle(OCPPhoneButton(accent:accent,surface:palette.surface,primary:true))
                Button{session.stop()}label:{Label(store.local("Dừng chia sẻ","Stop sharing"),systemImage:"stop").frame(maxWidth:.infinity)}
                    .buttonStyle(OCPPhoneButton(accent:accent,surface:palette.surface))
            }
            if session.connectionFailed{
                Button{session.retryConnection(store)}label:{Label(store.local("Thử lại","Retry"),systemImage:"arrow.clockwise").frame(maxWidth:.infinity)}
                    .buttonStyle(OCPPhoneButton(accent:accent,surface:palette.surface))
            }
            if !session.connectedDevices.isEmpty{
                VStack(alignment:.leading,spacing:6){
                    Label(store.local("Thiết bị đã kết nối","Connected devices")+" (\(session.connectedDevices.count))",systemImage:"iphone.gen3.radiowaves.left.and.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(Array(session.connectedDevices.enumerated()),id:\.offset){_,name in
                        HStack(spacing:6){
                            Circle().fill(Color.green).frame(width:6,height:6)
                            Text(name).font(.caption).foregroundStyle(.primary).lineLimit(1)
                        }
                    }
                }.padding(10).frame(maxWidth:.infinity,alignment:.leading).background(palette.surface,in:RoundedRectangle(cornerRadius:12,style:.continuous))
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack(spacing:10){
                Image(systemName:"qrcode").font(.system(size:23,weight:.medium)).foregroundStyle(accent).frame(width:44,height:44).background(accent.opacity(0.13),in:RoundedRectangle(cornerRadius:12))
                VStack(alignment:.leading,spacing:3){Text(store.local("Quản lý trên điện thoại","Manage on phone")).font(.system(size:18,weight:.bold));Text("Open Clipboard Pro").font(.caption).foregroundStyle(.secondary)}
                Spacer()
                Button{onClose()}label:{Label(store.local("Ẩn","Hide"),systemImage:"minus").font(.system(size:13,weight:.semibold))}.buttonStyle(OCPPhoneButton(accent:accent,surface:palette.surface))
            }
            if session.active || session.connectionFailed{activePanel}else{modePicker;selectionPanel;consentPanel}
            if !session.notice.isEmpty{
                HStack(alignment:.top,spacing:8){
                    Circle().fill(session.connectionFailed ? Color.orange : accent).frame(width:7,height:7).padding(.top,4)
                    Text(session.notice).font(.caption).foregroundStyle(session.connectionFailed ? Color.orange : Color.secondary).fixedSize(horizontal:false,vertical:true)
                }
            }
        }.padding(16).frame(width:session.active || session.connectionFailed ? 460 : 560).fixedSize(horizontal:false,vertical:true)
            .background(GeometryReader{geo in Color.clear.onAppear{onSizeChange(geo.size)}.onChange(of:geo.size){onSizeChange($0)}})
            .background(palette.canvas).preferredColorScheme(OCPTheme.scheme(store.theme)).tint(accent).ocpControls(accent)
            .alert(store.local("Tải và cài Cloudflared?","Download and install Cloudflared?"),isPresented:$confirmCloudDownload){
                Button(store.local("Tải và cài đặt","Download and install")){session.start(store,allowDownload:true)}
                Button(store.local("Hủy","Cancel"),role:.cancel){}
            }message:{Text(store.local("Chia sẻ Internet cần Cloudflared (khoảng ","Internet sharing requires Cloudflared (about ")+OCPQuickTunnel.downloadSizeLabel+store.local("). Chỉ tải khi bạn đồng ý, xác minh SHA-256 và lưu bộ nhớ đệm để dùng lại. Không cần quyền quản trị.","). Downloads only with your approval, verifies SHA-256 and caches it for reuse. No administrator access required."))}
            .onAppear{session.observeNetwork();session.refreshOnAppear();minutesDraft=String(session.durationMinutes)}
            .onChange(of:session.durationMinutes){minutesDraft=String($0)}
            .onChange(of:session.address){_ in linkCopySucceeded=nil}
            .onChange(of:session.suggestedMode){_ in if !session.active {session.setConsent(false)}}
    }
}

