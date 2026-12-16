import AppKit
import SwiftUI
import Network
import CoreImage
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
            }
            Text(store.local("Đã tích: \(OCPPrivacyModel.ids(store).count) app. Dữ liệu bí mật có thể không được đánh dấu tự động.","Excluded: \(OCPPrivacyModel.ids(store).count) apps. Sensitive content may not be marked automatically.")).font(.caption).foregroundStyle(.secondary)
        }.padding(12).onAppear{model.reload(store)}
    }
}

// Explicit, short-lived, local-only HTTP session. No history is exposed by
// default; only user-selected plain text and newly added text are in scope.
// HTTP on LAN is not encrypted: the UI requires explicit trusted-network consent.
private final class OCPPhoneSession:ObservableObject {
    @Published var selected=Set<UUID>()
    @Published var search=""
    @Published var consent=false
    @Published private(set) var address=""
    @Published private(set) var active=false
    @Published private(set) var notice=""
    private var listener:NWListener?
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
    func choose(_ id:UUID,_ value:Bool) {
        if value && selected.count<maxItems { selected.insert(id) }
        if !value { selected.remove(id) }
    }
    func start(_ store:Store) {
        guard consent,!active,store.canManagePhoneClips else { return }
        guard let ip=Self.privateIP() else { notice="Không tìm thấy IP mạng Wi-Fi/LAN riêng. / No private LAN address.";return }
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
                    if let port=server?.port {self.address="http://\(ip):\(port.rawValue)/#\(self.token)"}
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
    func stop() {
        generation=UUID();listener?.cancel();listener=nil
        for connection in connections.values {connection.cancel()}
        connections.removeAll();scope.removeAll();token="";address="";active=false;store=nil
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
const res=await fetch('/api',opts);if(!res.ok)throw Error(res.status===403?'Phiên hết hạn. Quét QR mới.':'Không thể lưu. Làm mới hoặc kiểm tra trùng nội dung.');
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
                    Text(store.local("Quét bằng camera điện thoại. Cùng Wi-Fi; phiên tự hết hạn sau 5 phút.","Scan with your phone camera on the same Wi-Fi. Session expires in five minutes.")).font(.caption)
                } else {ProgressView()}
                Button(store.local("Dừng chia sẻ","Stop sharing")){session.stop()}.buttonStyle(.borderedProminent)
            } else {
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
                }.frame(height:145)
                Text(store.local("Đã chọn \(session.selected.count)/30","Selected \(session.selected.count)/30")).font(.caption)
                Toggle(store.local("Tôi tin cậy mạng Wi-Fi này và cho phép thêm, sửa, xóa mục đã chia sẻ. Kết nối nội bộ HTTP không mã hóa.","I trust this Wi-Fi and allow adding, editing and deleting shared items. Local HTTP is not encrypted."),isOn:$session.consent).toggleStyle(.checkbox).font(.caption)
                Button(store.local("Tạo QR","Create QR")){session.start(store)}.buttonStyle(.borderedProminent).disabled(!session.consent || !store.canManagePhoneClips)
            }
            if !session.notice.isEmpty {Text(session.notice).font(.caption).foregroundStyle(.orange)}
        }.padding(16).frame(width:420).onDisappear{session.stop()}
    }
}
