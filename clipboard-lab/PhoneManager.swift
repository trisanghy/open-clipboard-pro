import AppKit
import SwiftUI
import Network
import CoreImage
import CryptoKit
import Security
import Darwin
import Combine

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
    func reload(_ store:Store) {
        var map:[String:OCPExcludedApp]=[:]
        func add(_ id:String,_ name:String,_ url:URL?) {
            guard !id.isEmpty else { return }
            map[id]=OCPExcludedApp(id:id,name:name,url:url)
        }
        let fm=FileManager.default
        let folders=["/Applications","/Applications/Utilities","/System/Applications","/System/Applications/Utilities",fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        for folder in folders {
            for url in (try? fm.contentsOfDirectory(at:URL(fileURLWithPath:folder),includingPropertiesForKeys:nil,options:[.skipsHiddenFiles])) ?? [] where url.pathExtension.lowercased()=="app" {
                guard let bundle=Bundle(url:url),let id=bundle.bundleIdentifier else { continue }
                let name=(bundle.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String) ?? (bundle.object(forInfoDictionaryKey:"CFBundleName") as? String) ?? url.deletingPathExtension().lastPathComponent
                add(id,name,url)
            }
        }
        for app in NSWorkspace.shared.runningApplications {
            if let id=app.bundleIdentifier,let name=app.localizedName,app.activationPolicy == .regular { add(id,name,app.bundleURL) }
        }
        for clip in store.clips where !clip.bundle.isEmpty && map[clip.bundle]==nil { add(clip.bundle,clip.app,nil) }
        for id in Self.ids(store) where map[id]==nil { add(id,id.split(separator:".").last.map(String.init) ?? id,nil) }
        apps=map.values.sorted{$0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending}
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
            Divider()
            Text(store.local("Không ghi clipboard từ các app này","Ignore clipboard from these apps")).font(.headline)
            HStack {
                TextField(store.local("Tìm tên ứng dụng…","Find app…"),text:$model.search).textFieldStyle(.roundedBorder)
                Button { model.reload(store) } label:{Image(systemName:"arrow.clockwise")}
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:5) {
                    ForEach(model.apps.filter{model.search.isEmpty || $0.name.localizedCaseInsensitiveContains(model.search)}) { app in
                        HStack {
                            if let url=app.url { Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:21,height:21) }
                            else { Image(systemName:"app").frame(width:21,height:21) }
                            Toggle(app.name,isOn:OCPPrivacyModel.binding(store,app.id)).toggleStyle(.checkbox).lineLimit(1)
                            Spacer()
                        }.padding(.vertical,4).help(app.id)
                    }
                }
            }.ocpSoftScrollEdges()
            Text(store.local("Đã tích: \(OCPPrivacyModel.ids(store).count) app. Dữ liệu bí mật có thể không được đánh dấu tự động.","Excluded: \(OCPPrivacyModel.ids(store).count) apps. Sensitive content may not be marked automatically.")).font(.caption).foregroundStyle(.secondary)
        }.padding(12).onAppear{model.reload(store)}
    }
}

// No history is exposed by default. Only explicit selections and new text
// are in scope. LAN HTTP needs trusted-network consent; the Internet mode
// uses a temporary HTTPS tunnel, a random bearer and explicit Mac approval.
private enum OCPPhoneMode: String, CaseIterable, Identifiable {
    case auto, local, internet
    var id:String { rawValue }
    static func resolve(_ mode:Self,localIP:String?)->Self {
        if mode != .auto {return mode}
        return localIP == nil ? .internet : .local
    }
}
private enum OCPQuickTunnel {
    static let version="2026.12.0"
    #if arch(arm64)
    static let architecture="arm64"
    static let digest="95b34a85e06aa1d11e3b62fc305fa41078f33db0774f9c6ef5a298f52b1ba9dc"
    #else
    static let architecture="amd64"
    static let digest="0a36e20797f48bf8db09baa95a99a5f1293ebdc027b46ad9bc82b3166e0d791b"
    #endif
    static func error(_ text:String)->NSError {
        NSError(domain:"OCPQuickTunnel",code:1,userInfo:[NSLocalizedDescriptionKey:text])
    }
    static func prepare(_ directory:URL) async throws -> URL {
        let fm=FileManager.default
        let cache=fm.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("Open Clipboard Pro/Tunnel",isDirectory:true)
        try fm.createDirectory(at:cache,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let name="cloudflared-darwin-\(architecture).tgz"
        let archive=cache.appendingPathComponent("\(version)-\(name)")
        func valid(_ url:URL)->Bool {
            guard let values=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
                  values.isRegularFile==true,values.isSymbolicLink != true,
                  let size=values.fileSize,size>0,size<80_000_000,
                  let data=try? Data(contentsOf:url,options:.mappedIfSafe) else{return false}
            return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()==digest
        }
        // Copy the verified archive into a private session directory, then
        // verify that copy again before extracting the executable.
        if !valid(archive) {
            let remote=URL(string:"https://github.com/cloudflare/cloudflared/releases/download/\(version)/\(name)")!
            var request=URLRequest(url:remote,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:45)
            request.setValue("application/octet-stream",forHTTPHeaderField:"Accept")
            let (temp,response)=try await URLSession.shared.download(for:request)
            defer{try? fm.removeItem(at:temp)}
            try Task.checkCancellation()
            guard (response as? HTTPURLResponse)?.statusCode==200,valid(temp) else {throw error("Cloudflared download/checksum failed.")}
            let data=try Data(contentsOf:temp)
            try data.write(to:archive,options:.atomic)
        }
        try Task.checkCancellation()
        let copy=directory.appendingPathComponent("verified.tgz")
        try fm.copyItem(at:archive,to:copy)
        guard valid(copy) else {throw error("Cloudflared SHA-256 verification failed.")}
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
    static func publicURL(_ log:String)->URL? {
        guard let range=log.range(of:#"https://[a-z0-9-]+\.trycloudflare\.com\b"#,options:.regularExpression),
              let url=URL(string:String(log[range])),url.scheme=="https",
              let host=url.host,host.hasSuffix(".trycloudflare.com"),url.user==nil,url.password==nil,url.port==nil else{return nil}
        return url
    }
    // A bounded child, never a background service. If the app is force-quit,
    // the watchdog closes this child when its parent disappears.
    static let watchdog = #"""
set -eu
parent="$1"; exe="$2"; origin="$3"
"$exe" tunnel --no-autoupdate --url "$origin" &
child=$!
cleanup() { kill -TERM "$child" 2>/dev/null || true; for i in 1 2 3 4 5; do kill -0 "$child" 2>/dev/null || break; sleep .2; done; kill -KILL "$child" 2>/dev/null || true; wait "$child" 2>/dev/null || true; }
trap cleanup EXIT
trap 'exit 0' TERM INT HUP
while kill -0 "$parent" 2>/dev/null && kill -0 "$child" 2>/dev/null && (( SECONDS < 300 )); do sleep 1; done
"""#
}

private final class OCPPhoneSession:ObservableObject {
    @Published var selected=Set<UUID>()
    @Published var search=""
    @Published var consent=false
    private var consentMode:OCPPhoneMode?
    func setConsent(_ value:Bool) {consent=value;consentMode=value ? suggestedMode : nil}
    @Published var mode:OCPPhoneMode = .auto
    @Published private(set) var effectiveMode:OCPPhoneMode = .local
    @Published private(set) var awaitingApproval=false
    @Published private(set) var approved=false
    @Published private(set) var connected=false
    @Published private(set) var networkAvailable=false
    @Published private(set) var address=""
    @Published private(set) var active=false
    @Published private(set) var notice=""
    private var listener:NWListener?
    private var tunnel:Process?
    private var tunnelDirectory:URL?
    private var tunnelTask:Task<Void,Never>?
    private var monitor:NWPathMonitor?
    private var terminateObserver:Any?
    private var connections:[UUID:NWConnection]=[:]
    private var scope=Set<UUID>()
    private var token=""
    private var expires=Date.distantPast
    private var generation=UUID()
    private weak var store:Store?
    private let maxBody=262144
    private let maxItems=30
    private let maxText=65536

    struct Item:Codable {
        let id:UUID
        let text:String
        let revision:String
    }
    struct Change:Decodable {
        let action:String
        let id:UUID?
        let text:String?
        let revision:String?
    }
    static func eligible(_ clip:Clip)->Bool {
        clip.kind=="Text" && !clip.text.isEmpty && clip.text.utf8.count<=65536
    }
    static func privateIP()->String? {
        var list:UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list)==0 else { return nil }
        defer { freeifaddrs(list) }
        var node=list
        var choices:[(String,String)]=[]
        while let current=node {
            defer { node=current.pointee.ifa_next }
            let entry=current.pointee
            guard let addr=entry.ifa_addr,addr.pointee.sa_family==UInt8(AF_INET),
                  (entry.ifa_flags & UInt32(IFF_UP)) != 0 else { continue }
            let name=String(cString:entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var buffer=[CChar](repeating:0,count:Int(NI_MAXHOST))
            guard getnameinfo(addr,socklen_t(addr.pointee.sa_len),&buffer,socklen_t(buffer.count),nil,0,NI_NUMERICHOST)==0 else { continue }
            let ip=String(cString:buffer)
            let parts=ip.split(separator:".").compactMap{Int($0)}
            guard parts.count==4 else { continue }
            if parts[0]==10 || (parts[0]==192 && parts[1]==168) || (parts[0]==172 && (16...31).contains(parts[1])) { choices.append((name,ip)) }
        }
        return choices.sorted{$0.0<$1.0}.first?.1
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
    }
    func finish() {
        stop();monitor?.cancel();monitor=nil
        if let observer=terminateObserver {NotificationCenter.default.removeObserver(observer)}
        terminateObserver=nil
    }
    func chooseMode(_ value:OCPPhoneMode) {
        if active {stop()}
        mode=value;setConsent(false);notice=""
    }
    func approvePhone() {
        guard active,effectiveMode == .internet,awaitingApproval,Date()<expires else{return}
        approved=true;awaitingApproval=false
    }
    func choose(_ id:UUID,_ value:Bool) {
        if value && selected.count<maxItems { selected.insert(id) }
        if !value { selected.remove(id) }
    }
    func start(_ store:Store) {
        guard consent,!active,store.canManagePhoneClips else { return }
        let localIP=Self.privateIP()
        let resolved=OCPPhoneMode.resolve(mode,localIP:localIP)
        if resolved == .local && localIP==nil {notice="Chưa có mạng nội bộ. Kết nối Wi-Fi/hotspot hoặc chọn Internet.";return}
        // Do not silently switch between consent categories when the network changes.
        guard resolved==consentMode else {setConsent(false);notice="Kết nối đã thay đổi. Xác nhận lại phương thức chia sẻ.";return}
        effectiveMode=resolved
        let ip=resolved == .internet ? "127.0.0.1" : (localIP ?? "")
        approved=resolved == .local;awaitingApproval=false;connected=false
        var bytes=[UInt8](repeating:0,count:32)
        guard bytes.withUnsafeMutableBytes({SecRandomCopyBytes(kSecRandomDefault,32,$0.baseAddress!)})==errSecSuccess else { notice="Cannot generate session key.";return }
        token=bytes.map{String(format:"%02x",$0)}.joined()
        scope=Set(store.clips.filter{selected.contains($0.id) && Self.eligible($0)}.prefix(maxItems).map(\.id))
        self.store=store
        expires=Date().addingTimeInterval(300)
        generation=UUID()
        let current=generation
        do {
            let parameters=NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host:NWEndpoint.Host(ip),port:.any)
            let server=try NWListener(using:parameters)
            listener=server;active=true;notice=""
            server.stateUpdateHandler={ [weak self,weak server] state in
                guard let self=self,self.generation==current else {return}
                switch state {
                case .ready:
                    if let port=server?.port {
                        if self.effectiveMode == .internet { self.startTunnel(port:port.rawValue,current:current) }
                        else {self.address="http://\(ip):\(port.rawValue)/#\(self.token)"}
                    }
                case .failed(let error):self.stop();self.notice=error.localizedDescription
                default:break
                }
            }
            server.newConnectionHandler={ [weak self] c in
                guard let self=self,self.active,self.generation==current,self.connections.count<12 else {c.cancel();return}
                let id=UUID();self.connections[id]=c
                c.start(queue:.main)
                self.read(c,id,Data())
                DispatchQueue.main.asyncAfter(deadline:.now()+12){[weak self] in self?.close(id)}
            }
            server.start(queue:.main)
            DispatchQueue.main.asyncAfter(deadline:.now()+300){[weak self] in
                if self?.generation==current { self?.stop();self?.notice="Phiên đã hết hạn. / Session expired." }
            }
        } catch {stop();notice=error.localizedDescription}
    }
    private func startTunnel(port:UInt16,current:UUID) {
        notice="Đang chuẩn bị kết nối Internet…"
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("ocp-tunnel-"+UUID().uuidString,isDirectory:true)
        do {try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])}
        catch {stop();notice=error.localizedDescription;return}
        tunnelDirectory=directory
        tunnelTask=Task { @MainActor [weak self] in
            guard let self=self else{return}
            do {
                let executable=try await OCPQuickTunnel.prepare(directory)
                try Task.checkCancellation()
                guard self.active,self.generation==current else{return}
                let log=directory.appendingPathComponent("tunnel.log")
                guard FileManager.default.createFile(atPath:log.path,contents:nil,attributes:[.posixPermissions:0o600]) else {throw OCPQuickTunnel.error("Cannot create tunnel log.")}
                let handle=try FileHandle(forWritingTo:log)
                let process=Process()
                process.executableURL=URL(fileURLWithPath:"/bin/bash")
                process.arguments=["-c",OCPQuickTunnel.watchdog,"ocp-tunnel",String(ProcessInfo.processInfo.processIdentifier),executable.path,"http://127.0.0.1:\(port)"]
                process.currentDirectoryURL=directory
                // Do not reuse or modify the user's Cloudflare configuration.
                var env=ProcessInfo.processInfo.environment
                for key in Array(env.keys) where key.hasPrefix("TUNNEL_") || key.hasPrefix("CLOUDFLARED_") {env.removeValue(forKey:key)}
                env["HOME"]=directory.path;env["XDG_CONFIG_HOME"]=directory.path
                process.environment=env
                process.standardOutput=handle;process.standardError=handle
                process.terminationHandler={ [weak self] _ in
                    try? handle.close()
                    DispatchQueue.main.async {
                        guard let self=self,self.generation==current,self.active else{return}
                        self.stop();self.notice="Tunnel đã ngắt. Chọn Nội bộ hoặc thử lại Internet."
                    }
                }
                try process.run();self.tunnel=process
                self.notice="Đang tạo đường dẫn HTTPS…"
                for _ in 0..<40 {
                    try Task.checkCancellation()
                    guard self.generation==current,self.active,process.isRunning else{return}
                    if let data=try? Data(contentsOf:log,options:.mappedIfSafe),data.count<1_000_000,
                       let text=String(data:data,encoding:.utf8),let publicURL=OCPQuickTunnel.publicURL(text) {
                        var request=URLRequest(url:publicURL,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:3)
                        request.httpMethod="GET"
                        if let (body,response)=try? await URLSession.shared.data(for:request),
                           (response as? HTTPURLResponse)?.statusCode==200,
                           response.url?.host==publicURL.host,body==Data(Self.page.utf8) {
                            guard self.generation==current,self.active else{return}
                            self.address=publicURL.absoluteString.trimmingCharacters(in:CharacterSet(charactersIn:"/"))+"/#"+self.token
                            self.notice="";return
                        }
                    }
                    try await Task.sleep(nanoseconds:500_000_000)
                }
                throw OCPQuickTunnel.error("Không tạo được HTTPS. Kiểm tra Internet hoặc chọn Nội bộ.")
            } catch {
                if self.generation==current {self.stop();self.notice=error.localizedDescription}
                else {try? FileManager.default.removeItem(at:directory)}
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+90){[weak self] in
            guard let self=self,self.generation==current,self.address.isEmpty,self.active else{return}
            self.stop();self.notice="Internet không phản hồi. Thử lại hoặc chọn Nội bộ."
        }
    }
    func stop() {
        generation=UUID()
        listener?.cancel();listener=nil
        for connection in connections.values {connection.cancel()}
        connections.removeAll();scope.removeAll();token="";address="";active=false;store=nil
        approved=false;awaitingApproval=false;connected=false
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
    private func close(_ id:UUID) { connections.removeValue(forKey:id)?.cancel() }
    private func read(_ c:NWConnection,_ id:UUID,_ data:Data) {
        guard active,Date()<expires,connections[id] != nil else {close(id);return}
        c.receive(minimumIncompleteLength:1,maximumLength:65536){[weak self] chunk,_,done,error in
            guard let self=self,self.connections[id] != nil else{return}
            var all=data
            if let chunk=chunk {all.append(chunk)}
            if all.count>self.maxBody+16384 {self.reply(c,id,413,"text/plain",Data());return}
            if let boundary=all.range(of:Data("\r\n\r\n".utf8)) {
                guard boundary.lowerBound<=16384,let head=String(data:all[..<boundary.lowerBound],encoding:.utf8) else {self.reply(c,id,400,"text/plain",Data());return}
                let lines=head.components(separatedBy:"\r\n")
                let request=(lines.first ?? "").split(separator:" ")
                guard request.count==3 else {self.reply(c,id,400,"text/plain",Data());return}
                var headers:[String:String]=[:]
                for line in lines.dropFirst(){
                    guard let colon=line.firstIndex(of:":") else {self.reply(c,id,400,"text/plain",Data());return}
                    let key=line[..<colon].lowercased()
                    guard headers[key]==nil else {self.reply(c,id,400,"text/plain",Data());return}
                    headers[key]=line[line.index(after:colon)...].trimmingCharacters(in:.whitespaces)
                }
                let length=Int(headers["content-length"] ?? "0") ?? -1
                guard headers["transfer-encoding"]==nil,length>=0,length<=self.maxBody else{self.reply(c,id,400,"text/plain",Data());return}
                if all.count-boundary.upperBound>=length {
                    let body=Data(all[boundary.upperBound..<(boundary.upperBound+length)])
                    self.route(c,id,String(request[0]),String(request[1]),headers,body);return
                }
            } else if all.count>16384 {self.reply(c,id,400,"text/plain",Data());return}
            if done || error != nil {self.close(id)} else {self.read(c,id,all)}
        }
    }
    private func revision(_ c:Clip)->String { "\(c.updated.timeIntervalSince1970):\(c.fingerprint)" }
    private func list(_ store:Store)->[Item] {
        store.clips.filter{scope.contains($0.id) && Self.eligible($0)}.map{Item(id:$0.id,text:$0.text,revision:revision($0))}
    }
    private func route(_ c:NWConnection,_ id:UUID,_ method:String,_ path:String,_ headers:[String:String],_ body:Data) {
        guard active,Date()<expires,let store=store else {reply(c,id,403,"text/plain",Data());return}
        if method=="GET" && path=="/" {reply(c,id,200,"text/html; charset=utf-8",Data(Self.page.utf8));return}
        guard path=="/api",headers["authorization"]=="Bearer "+token,!token.isEmpty else{reply(c,id,403,"text/plain",Data());return}
        if effectiveMode == .internet && !approved {
            if method=="GET" {awaitingApproval=true}
            reply(c,id,423,"text/plain",Data());return
        }
        connected=true
        if method=="POST" {
            guard store.canManagePhoneClips,let change=try? JSONDecoder().decode(Change.self,from:body) else {reply(c,id,400,"text/plain",Data());return}
            switch change.action {
            case "add":
                guard scope.count<maxItems,let text=change.text, text.utf8.count<=maxText,let key=store.addPhoneText(text) else {reply(c,id,409,"text/plain",Data());return}
                scope.insert(key)
            case "edit","delete":
                guard let key=change.id,scope.contains(key),let clip=store.clips.first(where:{$0.id==key}),Self.eligible(clip),change.revision==revision(clip) else {reply(c,id,409,"text/plain",Data());return}
                if change.action=="edit" {
                    guard let text=change.text,!text.isEmpty,text.utf8.count<=maxText,store.editText(key,text) else {reply(c,id,409,"text/plain",Data());return}
                } else {store.delete([key]);scope.remove(key)}
                store.flush();store.saveQueues()
            default:reply(c,id,400,"text/plain",Data());return
            }
        } else if method != "GET" {reply(c,id,405,"text/plain",Data());return}
        guard let encoded=try? JSONEncoder().encode(list(store)) else {reply(c,id,500,"text/plain",Data());return}
        reply(c,id,200,"application/json",encoded)
    }
    private func reply(_ c:NWConnection,_ id:UUID,_ status:Int,_ type:String,_ body:Data) {
        let reason=status==200 ? "OK" : "Error"
        var response=Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nContent-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'\r\n\r\n".utf8)
        response.append(body)
        c.send(content:response,completion:.contentProcessed{[weak self] _ in self?.close(id)})
    }
    static let page = #"""
<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Open Clipboard Pro</title>
<style>body{font:16px system-ui;background:#16171d;color:#eee;margin:0;padding:20px}main{max-width:640px;margin:auto}textarea{box-sizing:border-box;width:100%;min-height:76px;background:#242631;color:#fff;border:1px solid #444;border-radius:8px;padding:10px;font:inherit}button{background:#7657cc;color:white;border:0;border-radius:8px;padding:10px 14px;font:inherit;margin:5px 6px 5px 0}article{background:#20222a;border-radius:12px;padding:12px;margin:12px 0}small{color:#bbb}.delete{background:#69434c}</style>
<main><h2>Open Clipboard Pro</h2><small>Quản lý văn bản đã chia sẻ · phiên 5 phút</small><p id="status"></p><textarea id="new" placeholder="Nhập văn bản mới"></textarea><button id="add">Thêm</button><button id="refresh">Làm mới</button><section id="items"></section></main>
<script>
const key=location.hash.slice(1);history.replaceState(null,'','/');
const status=document.querySelector('#status'),items=document.querySelector('#items'),input=document.querySelector('#new');
let busy=false;
async function run(change){if(busy)return;busy=true;status.textContent='Đang xử lý…';try{
const opts={headers:{Authorization:'Bearer '+key},cache:'no-store'};
if(change){opts.method='POST';opts.headers['Content-Type']='application/json';opts.body=JSON.stringify(change)}
const res=await fetch('/api',opts);if(res.status===423){status.textContent='Hãy bấm Cho phép điện thoại trên Mac…';setTimeout(()=>run(),1800);return;}if(!res.ok)throw Error(res.status===403?'Phiên hết hạn. Quét QR mới.':'Không thể lưu. Làm mới hoặc kiểm tra trùng nội dung.');
const list=await res.json();items.replaceChildren();for(const item of list){
const card=document.createElement('article'),text=document.createElement('textarea');text.value=item.text;
const save=document.createElement('button');save.textContent='Lưu';save.onclick=()=>run({action:'edit',id:item.id,text:text.value,revision:item.revision});
const del=document.createElement('button');del.className='delete';del.textContent='Xóa';del.onclick=()=>{if(confirm('Xóa mục này trên Mac?'))run({action:'delete',id:item.id,revision:item.revision})};
card.append(text,save,del);items.append(card);}
if(change&&change.action==='add')input.value='';status.textContent=list.length+' mục';
}catch(e){status.textContent=e.message}finally{busy=false}}
document.querySelector('#add').onclick=()=>run({action:'add',text:input.value});document.querySelector('#refresh').onclick=()=>run();run();
</script></html>
"""#
}

struct OCPPhoneManagerView: View {
    @ObservedObject var store:Store
    @StateObject private var session=OCPPhoneSession()
    @Environment(\.dismiss) private var dismiss
    private func modeTitle(_ mode:OCPPhoneMode)->String {
        switch mode {
        case .auto:return store.local("Tự động","Auto")
        case .local:return store.local("Nội bộ / Offline","LAN / Offline")
        case .internet:return "Internet"
        }
    }
    private var modePicker:some View {
        VStack(alignment:.leading,spacing:6) {
            Picker(store.local("Kết nối","Connection"),selection:Binding(get:{session.mode},set:{session.chooseMode($0)})) {
                ForEach(OCPPhoneMode.allCases) { Text(modeTitle($0)).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            if session.mode == .auto {
                Label(store.local("Gợi ý: ","Suggested: ")+modeTitle(session.suggestedMode),systemImage:"sparkles").font(.caption.weight(.medium))
            }
            if session.suggestedMode == .local {
                Text(store.local("Cùng Wi-Fi hoặc điểm phát Wi-Fi, kể cả không có Internet. Nếu điện thoại ở xa, chọn Internet.","Same Wi-Fi or hotspot, even offline. If the phone is elsewhere, choose Internet.")).font(.caption).foregroundStyle(.secondary)
            } else {
                Text(store.local("Dùng 4G/5G hoặc Wi-Fi khác. Hai thiết bị cần Internet. Không cần tài khoản; tự chuẩn bị Cloudflared.","Use cellular or another Wi-Fi. Both devices need Internet. No account; Cloudflared is prepared automatically.")).font(.caption).foregroundStyle(.secondary)
                if !session.networkAvailable {Text(store.local("Chưa phát hiện kết nối mạng. Nếu ở gần, hãy kết nối cùng Wi-Fi hoặc hotspot.","No network route detected. If nearby, connect to the same Wi-Fi or hotspot.")).font(.caption).foregroundStyle(.orange)}
            }
        }
    }
    private func qr(_ address:String)->NSImage? {
        guard let filter=CIFilter(name:"CIQRCodeGenerator") else{return nil}
        filter.setValue(Data(address.utf8),forKey:"inputMessage")
        filter.setValue("M",forKey:"inputCorrectionLevel")
        guard let image=filter.outputImage?.transformed(by:CGAffineTransform(scaleX:8,y:8)),
              let cg=CIContext().createCGImage(image,from:image.extent) else{return nil}
        return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label(store.local("Quản lý bằng điện thoại","Phone manager"),systemImage:"qrcode").font(.title2.bold())
                Spacer();Button(store.tr("Done")){session.stop();dismiss()}
            }
            if session.active {
                if let image=qr(session.address),!session.address.isEmpty {
                    HStack {Spacer();Image(nsImage:image).interpolation(.none).resizable().scaledToFit().frame(width:196,height:196).padding(12).background(Color.white);Spacer()}
                    Text(session.effectiveMode == .internet ? store.local("Quét bằng camera từ bất kỳ mạng Internet nào. Xác nhận trên Mac khi điện thoại kết nối.","Scan from any Internet connection. Approve the phone on the Mac.") : store.local("Quét bằng camera khi hai máy cùng Wi-Fi/hotspot. Không cần Internet.","Scan on the same Wi-Fi/hotspot. No Internet required.")).font(.caption)
                } else { HStack {ProgressView().controlSize(.small);Text(store.local("Đang tạo QR…","Preparing QR…")).font(.caption)} }
                if session.awaitingApproval {
                    Button(store.local("Cho phép điện thoại","Approve phone")){session.approvePhone()}.buttonStyle(.borderedProminent)
                }
                if session.connected {Label(store.local("Điện thoại đã kết nối","Phone connected"),systemImage:"checkmark.circle.fill").foregroundStyle(.green).font(.caption)}
                Text(store.local("Phiên chia sẻ tối đa 5 phút.","Session lasts up to five minutes.")).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(store.local("Dừng chia sẻ","Stop sharing")){session.stop()}.buttonStyle(.borderedProminent)
                    if session.effectiveMode == .local {
                        Button(store.local("Khác Wi-Fi? Dùng Internet","Different Wi-Fi? Use Internet")){session.chooseMode(.internet)}
                    } else {
                        Button(store.local("Dùng nội bộ","Use LAN")){session.chooseMode(.local)}
                    }
                }
            } else {
                modePicker
                Divider()
                Text(store.local("Chọn văn bản muốn quản lý (tối đa 30 mục). Không chọn mục nào nếu chỉ muốn thêm mới.","Select text to manage (up to 30 items). Leave empty to add new text only.")).font(.caption)
                TextField(store.local("Tìm văn bản…","Find text…"),text:$session.search).textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:6) {
                        ForEach(store.clips.filter{OCPPhoneSession.eligible($0) && (session.search.isEmpty || $0.summary.localizedCaseInsensitiveContains(session.search))}) { clip in
                            Toggle(isOn:Binding(get:{session.selected.contains(clip.id)},set:{session.choose(clip.id,$0)})) {
                                Text(clip.summary).lineLimit(2)
                            }.toggleStyle(.checkbox)
                        }
                    }
                }.frame(height:145).ocpSoftScrollEdges()
                Text(store.local("Đã chọn \(session.selected.count)/30","Selected \(session.selected.count)/30")).font(.caption)
                Toggle(session.suggestedMode == .internet ? store.local("Cho phép chia sẻ các mục đã chọn qua Cloudflare HTTPS. Cloudflare là bên trung gian; không chia sẻ mật khẩu/API key.","Allow selected items via Cloudflare HTTPS. Cloudflare is an intermediary; do not share passwords/API keys.") : store.local("Tôi tin cậy mạng này và cho phép thêm, sửa, xóa mục đã chia sẻ. HTTP nội bộ không mã hóa.","I trust this network and allow changes to shared items. Local HTTP is not encrypted."),isOn:Binding(get:{session.consent},set:{session.setConsent($0)})).toggleStyle(.checkbox).font(.caption)
                Button(store.local("Tạo QR","Create QR")){session.start(store)}.buttonStyle(.borderedProminent).disabled(!session.consent || !store.canManagePhoneClips)
            }
            if !session.notice.isEmpty {Text(session.notice).font(.caption).foregroundStyle(.orange)}
        }.padding(16).frame(width:440).onAppear{session.observeNetwork()}.onDisappear{session.finish()}
        .onChange(of:session.suggestedMode){_ in if !session.active {session.setConsent(false)}}
    }
}
