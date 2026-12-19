const fs=require('fs'),vm=require('vm'),assert=require('assert'),crypto=require('crypto');
const source=fs.readFileSync('clipboard-lab/PhoneManager.swift','utf8');
const page=source.split('static let page = #"""')[1].split('"""#')[0];
const script=page.split('<script>')[1].split('</script>')[0];
new vm.Script(script);
const desktop=fs.readFileSync('clipboard-lab/main.swift','utf8');
assert(!/\.magenta\b/.test(desktop), 'SwiftUI Color has no magenta member');
assert(desktop.includes('Color(red:1,green:0,blue:1)'), 'Explicit RGB magenta in color wheel');
assert(!/@State\b/.test(desktop) && !/@State\b/.test(source), 'Standalone CLT must not require SwiftUI State macro plugin');
assert(desktop.includes('struct ClipboardViewState<Value>: DynamicProperty') && !desktop.includes('private struct ClipboardViewState<Value>'));
assert(!desktop.includes('.sheet(') && !desktop.includes('beginSheet('));
assert(desktop.includes('panel.isMovableByWindowBackground=true'));
assert(desktop.includes('guard !store.floating,!rowMenuTracking else{return}'));
assert(desktop.includes('controller.trackRowMenu {NSMenu.popUpContextMenu'));
assert(desktop.includes('!auxiliaryWindows.values.contains(where:{$0.isVisible})'));
assert(source.includes('let onClose:()->Void') && source.includes('onSizeChange(geo.size)'));
assert(desktop.includes('Timer.scheduledTimer(withTimeInterval: 900, repeats: true)'));
assert(desktop.includes('Date().timeIntervalSince(lastAutomaticCheck) >= 900'));
// Both update channels are scanned independently; errors must remain visible.
assert(desktop.includes('async let arm = scanNative()') && desktop.includes('async let universal = scanChannel("Universal")') && desktop.includes('UUID().uuidString'));
assert(desktop.includes('for attempt in 0..<3') && desktop.includes('no-cache, no-store, max-age=0'));
assert(desktop.includes('scanWarning=scan.warnings.joined') && desktop.includes('scanWarning.isEmpty,lastScan != nil'));
assert(desktop.includes('check(refreshHistory:false)') && desktop.includes('30_000_000_000'));
assert(desktop.includes('installedSource == "local" || build >') && desktop.includes('BuildInfo.commit != "local"'));
assert(!desktop.includes('disabled(locked || loadingList || upToDate)'));
assert(desktop.includes('self.hideAllClipboardWindows()') && desktop.includes('visible:!visible.isEmpty'));
assert(desktop.includes('NSEvent.addLocalMonitorForEvents(matching:mask)') && desktop.includes('RunLoop.main.add(timer,forMode:.common)'));
assert(desktop.includes('names:["Light","Dark","System","AMOLED"]') && desktop.includes('customDot("accent")') && desktop.includes('customDot("application")'));
assert(desktop.includes('OCPThemeGrid(store:store,names:') && !desktop.includes('themeExpanded.toggle()'));
const appearance=desktop.split('private struct OCPAppearanceSettings: View {')[1].split('private struct OCPSoundSettings: View {')[0];
const modeGrid=desktop.split('struct OCPThemeGrid: View {')[1].split('final class Store:')[0];
assert(modeGrid.includes('HStack(spacing:8)') && !modeGrid.includes('LazyVGrid'));
assert(appearance.includes('paletteDot(name)') && appearance.includes('frame(width:16,height:16)') && appearance.includes('accentDot(name)'));
assert(appearance.includes('store.applyCustomAccent(rgb)') && appearance.includes('store.applyCustomTheme(rgb)'));
assert(desktop.includes('Button(action:save)') && desktop.includes('Button(action:onCancel)') && desktop.includes('customThemeRGB'));
assert(!appearance.includes('frame(width:26,height:26)') && !appearance.includes('SmoothAccentPicker('));
assert((appearance.match(/OCPThemeGrid\(/g)||[]).length===1 && !appearance.includes('Picker(store.tr("Custom accent")'));
assert(desktop.includes('pointerURL("ocp-arm64")') && desktop.includes('pointerURL("ocp-verified")'));
assert(desktop.includes('guard supportsARM64,p.architecture'));
const activePanel=source.split('private var activePanel:some View')[1].split('var body:some View')[0];
assert(activePanel.includes('VStack(spacing:10)') && activePanel.includes('.frame(width:320,height:320).padding(12)'));
assert(activePanel.includes('HStack(alignment:.center,spacing:10)'));
assert(desktop.includes('scroll.contentView.drawsBackground=false'));
assert(desktop.includes('updateFloatingLevel(preserveActiveAuxiliary:false)'));
const reveal=desktop.split('private func revealOnActiveSpace')[1].split('static var auxiliaryWindowStyle')[0];
assert(reveal.indexOf('panel.orderFrontRegardless()') < reveal.indexOf('NSApp.activate(ignoringOtherApps:true)'));
assert(reveal.includes('!panel.styleMask.contains(.nonactivatingPanel)'));
assert(reveal.includes('self.presentationGeneration==generation'));
for(const style of ['historyWindowStyle','auxiliaryWindowStyle','noteWindowStyle']){
 const declaration=desktop.split('static var '+style+':NSWindow.StyleMask')[1].split('}')[0];
 assert(declaration.includes('.nonactivatingPanel'));
}
assert(desktop.includes('OCPWindowHostingView(rootView: MainView(store: store))'));
assert(desktop.includes('else { ScrollView(.vertical,showsIndicators:true) {\n                LazyVStack(spacing:6)'));
const scrollChrome=desktop.split('final class OCPNativeScrollChrome:NSView')[1].split('struct OCPScrollChromeProbe')[0];
assert(scrollChrome.includes('scroll.scrollerStyle = .overlay'));
assert(scrollChrome.includes('scroller.controlSize = .small'));
assert(!scrollChrome.includes('scroller.isHidden=true') && !scrollChrome.includes('scroller.alphaValue=0'));
assert(!scrollChrome.includes('scroll.hasVerticalScroller=false') && !scrollChrome.includes('scroll.hasHorizontalScroller=false'));
assert(!desktop.includes('self.scrollIndicators(.hidden)'));
assert(desktop.includes('struct OCPFlatButton: ButtonStyle') && desktop.includes('struct OCPFlatToggle: ToggleStyle') && desktop.includes('struct OCPFlatMenu<Value:Hashable>'));
assert(!desktop.includes('.buttonStyle(.borderedProminent)') && !desktop.includes('.buttonStyle(.bordered)'));
assert(!source.includes('.textFieldStyle(.roundedBorder)'));
assert(desktop.includes('text:$limitText).ocpField()') && desktop.includes('text:$ip).ocpField()') && desktop.includes('text:$entered).ocpField()'));
assert(source.includes('OCPPrivacyModel.binding(store,app.id)).toggleStyle(OCPFlatToggle'));
assert(desktop.includes('selection:$store.language,options:') && desktop.includes('selection:$store.soundTheme,options:'));
// Source contract checks: direct QR connection must retain initial consent,
// session and token gates, and not leave a stale approval prompt in either UI.
assert(source.includes('guard consent,!active,store.canManagePhoneClips'));
assert(source.includes('guard resolved==consentMode'));
assert(source.includes('guard active,isUnexpired,let store=store'));
assert(source.includes('guard headers["authorization"]=="Bearer "+token,!token.isEmpty'));
assert(source.includes('SecRandomCopyBytes(kSecRandomDefault,32'));
assert(!source.includes('awaitingApproval') && !source.includes('approvePhone()') && !script.includes('APPROVAL'));
const phoneButton=source.split('private struct OCPPhoneButton:ButtonStyle')[1].split('func ocpPhoneTunnelSelfTest')[0];
assert(!phoneButton.includes('strokeBorder') && !phoneButton.includes('.overlay('));
assert(page.includes('maximum-scale=1') && page.includes('touch-action:manipulation') && page.includes('font-size:16px'));
assert(source.includes('xhr.timeout=60000') && source.includes('chunk=safariUpload?512*1024:8*1024*1024') && source.includes('const attempts=safariUpload?5:3') && source.includes('progress(offset+e)') && source.includes('$('+'"files"'+').value=""'), 'Safari upload fallback, sub-MiB chunks, retry, progress and picker reset');
const uploadScript=script.slice(script.indexOf('function uploadChunk('),script.indexOf('setInterval(()=>{if(ended'));
const content=crypto.randomBytes(17*1024*1024+123); let received=Buffer.alloc(0), pending=null, dropped=false, calls=0, messages=[];
const nodes={files:{files:[],value:''},cancelupload:{},folders:{files:[],value:''}};
class FakeXHR {
 constructor(){this.upload={};this.status=0}
 open(method,path){this.path=path} setRequestHeader(){}
 send(buffer){calls++;const offset=Number(this.path.split('/').pop()), data=Buffer.from(buffer); assert(data.length<=8*1024*1024); this.upload.onprogress?.({loaded:data.length});
  if(offset===received.length){pending={offset,data};received=Buffer.concat([received,data])}else assert(pending && offset===pending.offset && pending.data.equals(data));
  if(!dropped && offset===8*1024*1024){dropped=true;return queueMicrotask(()=>this.onerror())}
  this.status=200;this.responseText=String(received.length);queueMicrotask(()=>this.onload());
 }
 abort(){this.onabort()}
}
const fakeFile={name:'ảnh thử.jpeg',size:content.length,slice:(a,b)=>content.subarray(a,b)};
nodes.files.files=[fakeFile];
const ctx={console,Blob,TextEncoder,navigator:{userAgent:'iPhone; CPU iPhone OS 18_0 like Mac OS X AppleWebKit/605.1.15 Version/18.0 Mobile/15E148 Safari/604.1'},XMLHttpRequest:FakeXHR,$:id=>nodes[id]||(nodes[id]={}),busy:false,ready:true,ended:false,uploading:false,uploadCancelled:false,currentXHR:null,key:'key',tr:(a,b)=>a,msg:t=>messages.push(t),setBusy:()=>{},bytes:n=>String(n),setTimeout:fn=>{fn();return 0},confirm:()=>true,endSession:()=>{},update:()=>{},request:async(path)=>({text:async()=>{assert.equal(path,'/upload/start');return '12345678-1234-1234-1234-123456789012'},json:async()=>{assert(path.endsWith('/finish'));assert(received.equals(content));return {}}})};
vm.createContext(ctx);vm.runInContext(uploadScript,ctx);
(async()=>{await nodes.files.onchange();assert(received.equals(content));assert(dropped);assert(calls>3);assert(messages.some(x=>x.includes('Đang thử lại')));assert(!ctx.uploading);console.log('PASS: JS syntax, mobile zoom configuration, 17 MB upload with 8 MiB chunks, lost response and retry; bytes match')})().catch(e=>{console.error(e);process.exitCode=1});
const copyScript=script.slice(script.indexOf('let toastTimer;'),script.indexOf('function editCard('));
let selectionCount=0, clipboardText='', notices=[], commandWorks=true;
const selection={removeAllRanges(){},addRange(){selectionCount++}};
const copyCtx={console,Blob,URL,window:{isSecureContext:false,getSelection:()=>selection},navigator:{},document:{createRange:()=>({selectNodeContents(){}}),execCommand:()=>commandWorks,body:{append(){}}},$:()=>({hidden:false,setAttribute(){}}),node:()=>({setAttribute(){}}),tr:(a,b)=>a,msg:(text)=>notices.push(text),clearTimeout(){},setTimeout(){},busy:false,setBusy(){},request:async()=>({blob:async()=>new Blob(['file'],{type:'image/png'})})};
vm.createContext(copyCtx);vm.runInContext(copyScript,copyCtx);
(async()=>{await copyCtx.copyText('hello',{});assert(selectionCount===1);assert(notices.pop()==='Đã sao chép');commandWorks=false;await copyCtx.copyText('hello',{});assert(notices.pop().includes('không cho sao chép'));await copyCtx.copyAsset({id:'x'},{mediaKind:'image',mime:'image/png'});assert(notices.pop().includes('không hỗ trợ'));copyCtx.window.isSecureContext=true;copyCtx.ClipboardItem=class {constructor(data){this.data=data}};copyCtx.navigator.clipboard={write:async items=>{const blob=await items[0].data['image/png'];assert.equal(await blob.text(),'file')}};await copyCtx.copyAsset({id:'x'},{index:1,mediaKind:'image',mime:'image/png'});assert(notices.pop()==='Đã sao chép');console.log('PASS: text copy success/failure, secure image copy, unsupported local file copy')})().catch(e=>{console.error(e);process.exitCode=1});

assert(page.includes('id="dropzone"') && page.includes('webkitdirectory') && script.includes('webkitGetAsEntry'));
(async()=>{
 const blob=new Blob(['123456789']);const result=await ctx.zipFolder('Thư mục',[{path:'Thư mục/',file:null},{path:'Thư mục/rỗng/',file:null},{path:'Thư mục/test.dmg',file:blob}]);
 assert.equal(result.name,'Thư mục.zip');const bytes=Buffer.from(await result.slice(0,result.size).arrayBuffer());
 const e=bytes.length-22;assert.equal(bytes.readUInt32LE(e),0x06054b50);assert.equal(bytes.readUInt16LE(e+10),3);
 let at=bytes.readUInt32LE(e+16);const names=[];
 for(let i=0;i<3;i++){assert.equal(bytes.readUInt32LE(at),0x02014b50);const n=bytes.readUInt16LE(at+28),x=bytes.readUInt16LE(at+30),c=bytes.readUInt16LE(at+32);names.push(bytes.subarray(at+46,at+46+n).toString('utf8'));if(i===2){assert.equal(bytes.readUInt32LE(at+16),0xcbf43926);const off=bytes.readUInt32LE(at+42);assert.equal(bytes.readUInt32LE(off),0x04034b50);const start=off+30+bytes.readUInt16LE(off+26)+bytes.readUInt16LE(off+28);assert.equal(bytes.subarray(start,start+9).toString(),'123456789')}at+=46+n+x+c}
 assert.deepEqual(names,['Thư mục/','Thư mục/rỗng/','Thư mục/test.dmg']);
 await assert.rejects(()=>ctx.zipFolder('root',[{path:'root/../escape',file:blob}]));
 console.log('PASS: folder ZIP UTF-8 names, empty directory, CRC, data and unsafe path rejection');
})().catch(e=>{console.error(e);process.exitCode=1});
