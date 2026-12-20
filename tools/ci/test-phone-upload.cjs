const fs=require('fs'),vm=require('vm'),assert=require('assert'),crypto=require('crypto');
const source=fs.readFileSync('clipboard-lab/PhoneManager.swift','utf8');
const page=source.split('static let page = #"""')[1].split('"""#')[0];
const script=page.split('<script>')[1].split('</script>')[0];
new vm.Script(script);

assert(!/binaryWebSocket|upload-ws|ws-ticket|verifyWholeFileAsync|verifiedFileSHA256|X-OCP-Verify-Whole/.test(source));
assert(!/workerSHA256|segmentSHA256|hashWaiters|WebAssembly|acquireWorker|X-OCP-SHA256/.test(script));
const profileCode=script.slice(script.indexOf('const laneSteps='),script.indexOf('function recoverableTransportError('));
const {laneSteps,fastPathProfile,adaptiveUploadController}=vm.runInNewContext(profileCode+';({laneSteps,fastPathProfile,adaptiveUploadController})');
const mib=1048576;
assert.deepEqual(laneSteps,[8]);
assert.equal(fastPathProfile(true,false,32,100,0).initial,8);
assert.equal(fastPathProfile(true,false,32,100,8).lanes,8);
assert.equal(fastPathProfile(true,false,32,100,0).lanes,8);
assert.equal(fastPathProfile(true,false,32,100,0,64*mib).lanes,8);
assert.equal(fastPathProfile(true,false,32,3,0,64*mib).lanes,3);
let ctl=adaptiveUploadController(32,100,4*mib,false,128*mib,32);
assert.equal(ctl.target,8);
assert.equal(ctl.max,8);
for(const rate of [30,30,34,34,39,44,49]) {
 assert.equal(ctl.observe(rate,50,0),8);
}
assert.equal(ctl.optimal,8);
assert.equal(ctl.observe(20,150,1),8);
ctl=adaptiveUploadController(32,100,4*mib,false,16*mib,8);
assert.equal(ctl.max,4);assert.equal(ctl.target,4);
assert.equal(adaptiveUploadController(32,1,4*mib).target,1);
console.log('PASS: HTTP Parallel capped at 8 lanes with bounded memory and zero SHA-256/WASM code');
const uploadPath=script.slice(script.indexOf('async function uploadFiles('),script.indexOf('async function benchmarkNetwork('));
assert(!/workerSHA256|segmentSHA256|hashWaiters|acquireWorker|X-OCP-SHA256/.test(uploadPath));
assert(uploadPath.includes('serverMax=Math.min(8,'));
assert.equal(adaptiveUploadController(8,100,4*mib,false,128*mib,8).max,8);
// Verify parser remainder ownership and cleanup on every connection lifecycle.
assert(source.includes('let end=boundary.upperBound+length'));
assert(source.includes('if end<all.endIndex {self.pendingHTTPBytes[id]=Data(all[end...])}'));
assert(source.includes('if !data.isEmpty {parseHTTP(c,id,data);return}'));
assert(source.includes('if ended {self.close(id)} else {self.receiveHTTP(c,id,all)}'));
assert(source.includes('pendingHTTPBytes.removeValue(forKey:id);lastActivity.removeValue(forKey:id)'));
assert(source.includes('pendingHTTPBytes.removeAll()'));
assert(source.includes('Date().timeIntervalSince(last)>=60'));
assert(source.includes('transfer=="chunked" && headers["content-length"]==nil'));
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
assert(desktop.includes('Timer.scheduledTimer(withTimeInterval: 60, repeats: true)'));
assert(desktop.includes('Date().timeIntervalSince(lastAutomaticCheck) >= 60'));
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
assert(desktop.includes('freshLabPointer("ocp-lab-arm64")') && desktop.includes('freshLabPointer("ocp-lab-universal")'));assert(desktop.includes('git/ref/heads/updates/'));
const pointerLoader=desktop.split('static func freshLabPointer(')[1].split('static func staticVerifiedPreview')[0];assert(pointerLoader.includes('api.github.com') && pointerLoader.includes('ref.object.sha') && pointerLoader.includes('/verified-update.json'));
assert(pointerLoader.includes('validHash(ref.object.sha,40)') && pointerLoader.includes('UUID().uuidString'));
assert(pointerLoader.includes('catch { return try await json(pointerURL(channel)'));
assert(desktop.includes('URLSessionConfiguration.ephemeral') && desktop.includes('config.urlCache=nil') && desktop.includes('.reloadIgnoringLocalCacheData'));
assert(desktop.includes('nativeA != nativeB { return nativeA }'));
assert(desktop.includes('p.sha256==pointer.preview.sha256') && desktop.includes('codesign'));assert(desktop.includes('guard warnings.isEmpty else { throw fail'));assert(!desktop.includes('pointerURL("ocp-arm64")') && !desktop.includes('pointerURL("ocp-verified")'));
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
assert(source.includes('readAsArrayBuffer(piece)') && source.includes('await readUploadSlice(f,offset,end,ios)'));
assert(source.includes('completedUploads.contains(key)') && source.includes('completedUploads.append(pending.id)'));
assert(source.includes('parts[2]=="status"') && source.includes('String(pending.received)'));
assert(script.includes('if(uploading||ended)return;while(previewActive<1') && script.includes('if(!ready||ended||uploading)return'));
assert(script.includes('experimentalWebKit?await readUploadSlice(f,offset,end,isIOS):f.slice(offset,end)'));
assert(script.includes('hashQueueDepth') && script.includes('readyQueueDepth'));
assert(source.includes('guard sameSelection || newerSelection') && source.includes('seenUploadRequests.contains(requestKey)'));
assert(!source.includes('Self.segmentHashQueue.async'));
assert(source.includes('Darwin.pwrite(handle.fileDescriptor') && source.includes('parallelWriter?.close()'));

assert(source.includes('activeTCPConnections') && source.includes('totalTCPConnections'));
assert(source.includes('headers["x-ocp-restart-session"]') && source.includes('pending.belongsToDevice(requestDeviceID)'));
assert(source.includes('pending.requestID==requestID') && source.includes('payloadRecorded:measuring != nil'));
assert(source.includes('try handle.close()') && source.includes('actual.int64Value==size'));
assert(source.includes('keepAlive:headers["connection"]?.lowercased() != "close"'));
assert(page.includes('value="desktop">Desktop trên Mac') && page.includes('value="documents">Documents trên Mac') && page.includes('value="movies">Movies trên Mac') && page.includes('value="music">Music trên Mac') && page.includes('value="pictures">Pictures trên Mac'));
assert(script.includes('ocp.phone.upload.destination.v2') && script.includes('ocp.phone.device.id.v1') && script.includes('localStorage.setItem(destinationSlot'));
assert(script.includes('"X-OCP-Device-ID":deviceID') && script.includes('request("/upload/preference"'));

assert(source.includes('destinationPreferences') && source.includes('setDestinationPreference') && source.includes('destinationPreference(requestDeviceID)'));
assert(source.includes('pending.saveDestination=requestedDestination') && source.includes('FileManager.SearchPathDirectory') && source.includes('publishSavedFileURL(destination)'));
const destinationCode=script.slice(script.indexOf('const destinationSlot'),script.indexOf('let busy='));
const destinationModel=vm.runInNewContext(destinationCode+';({validDestination,localDestination})',{localStorage:{getItem:()=>null,setItem:()=>{}}});
for(const value of ['clipboard','downloads','desktop','documents','movies','music','pictures'])assert(destinationModel.validDestination(value));
assert(!destinationModel.validDestination('token-or-other-secret'));
const uploadScript=script.slice(script.indexOf('function uploadAck('),script.indexOf('setInterval(()=>{if(ended'));
const id='12345678-1234-1234-1234-123456789012';
function file(name,bytes){const blob=new Blob([bytes]);Object.defineProperty(blob,'name',{value:name});return blob}

function harness({ua,parallel=true,streaming=false,failStreaming=false,dropStart=false,dropAck=false,dropFinish=false,failParallel=false,cancel=false,badChecksum=false}){
 let active=null,sequence=0,concurrent=0,peak=0,retries=0,cancels=0,starts=0,finishes=0,ctx;
 const completed=[],reports=[],messages=[],nodes={files:{files:[],value:''},folders:{files:[],value:''},cancelupload:{}},final=new Map();
 const response=(text,json)=>({text:async()=>text,json:async()=>json});
 const error=(http,code)=>Object.assign(Error(code),{http,code,retryable:http===429||http>=500});
 const digest=data=>crypto.createHash('sha256').update(data).digest('hex');
 class Reader{readAsArrayBuffer(blob){blob.arrayBuffer().then(v=>{this.result=v;this.onload()},e=>{this.error=e;this.onerror()})}abort(){this.onabort()}}
 const request=async(path,opts={})=>{
  if(path==='/upload/capabilities')return response('',{version:2,parallelSegments:parallel,streamingSegments:streaming,streamChunkBytes:32*mib,iosStreamChunkBytes:16*mib,segmentIntegrity:false,maxConnections:8,chunkBytes:4*mib,receiverBufferBytes:128*mib});
  if(path==='/upload/start'){
   const h=opts.headers;assert(h['X-OCP-Request-ID']);assert(!h['X-OCP-Verify-Whole']);
   if(active?.requestID===h['X-OCP-Request-ID'])return response(active.id);
   if(active){assert.equal(h['X-OCP-Restart-Session'],active.id);assert.equal(h['X-OCP-Restart'],'1')}
   const isStream=h['X-OCP-Parallel']==='3';
   const segSize=isStream?Number(h['X-OCP-Segment-Bytes']):4*mib;
   starts++;active={id:id.slice(0,-4)+String(++sequence).padStart(4,'0'),requestID:h['X-OCP-Request-ID'],size:Number(h['X-OCP-Size']),parallel:h['X-OCP-Parallel']==='2'||isStream,streaming:isStream,segSize,segments:new Map(),received:0};
   if(dropStart){dropStart=false;throw Error('network lost start acknowledgement')}
   return response(active.id);
  }
  const [,_,sid,operation]=path.split('/');
  if(operation==='metrics'){if(final.has(sid))return response('',final.get(sid));if(active?.id===sid)return response('',{active:true,receivedBytes:active.received,writtenBytes:active.received,acknowledgedBytes:active.received});throw error(404,'not_found')}
  if(operation==='cancel'){assert.equal(active?.id,sid);active=null;cancels++;return response('')}
  if(operation==='finish'){
   finishes++;assert(!opts.headers?.['X-OCP-SHA256']);
   if(active?.id===sid){assert.equal(active.received,active.size);const data=Buffer.concat([...active.segments].sort((a,b)=>a[0]-b[0]).map(x=>x[1]));completed.push(data);final.set(sid,{active:false,receivedBytes:data.length,writtenBytes:data.length,acknowledgedBytes:data.length,diskWriteBytes:data.length,checksumBytes:0});active=null}
   else assert(final.has(sid),'finish retry uses the same ID');
   if(dropFinish){dropFinish=false;throw Error('network lost finish response')}
   return response('',{items:[]});
  }
  assert.equal(sid,active?.id);
  if(operation==='status')return response(String(active.received));
  const session=active,offset=Number(operation);
  if(/iPhone|iPad|iPod/i.test(ua))assert(opts.body instanceof ArrayBuffer,'iOS must send materialized ArrayBuffer, not lazy Blob');
  const data=Buffer.from(opts.body instanceof Blob?await opts.body.arrayBuffer():opts.body);
  assert(!opts.headers['X-OCP-SHA256']);assert.equal(offset%session.segSize,0);assert.equal(data.length,Math.min(session.segSize,session.size-offset));
  if(cancel){ctx.uploadCancelled=true;throw Error('network cancelled')}
  if(badChecksum)throw error(400,'invalid_segment');
  if(session.streaming&&failStreaming)throw error(503,'stream_network');
  if(!session.streaming&&session.parallel&&failParallel)throw error(503,'network');
  if(!session.parallel)assert(offset<=session.received);
  concurrent++;peak=Math.max(peak,concurrent);await new Promise(r=>setTimeout(r,offset%(8*mib)===0?12:1));concurrent--;
  if(session.segments.has(offset)){assert(session.segments.get(offset).equals(data));retries++}else{session.segments.set(offset,data);session.received+=data.length;if(dropAck){dropAck=false;throw Error('lost segment acknowledgement')}}
  return response(String(offset+data.length));
 };
 ctx={console:{info(){}},Blob,ArrayBuffer,Uint8Array,Uint32Array,TextEncoder,AbortController,performance,crypto:crypto.webcrypto,FileReader:Reader,navigator:{userAgent:ua,deviceMemory:8},setInterval,clearInterval,setTimeout:(fn,ms)=>setTimeout(fn,ms<3000?0:ms),clearTimeout,$:name=>nodes[name]||(nodes[name]={}),busy:false,ready:true,ended:false,uploading:false,uploadCancelled:false,currentXHR:null,currentUploadAbort:null,deviceID:'test-device',key:'test',tr:(a,b)=>a,msg:(value,error=false)=>messages.push({value,error}),setBusy(){},bytes:String,update(){},request,pumpPreviews(){}};
 vm.createContext(ctx);vm.runInContext(uploadScript,ctx);ctx.showTransferMetrics=r=>reports.push(r);
 return {ctx,nodes,reports,messages,completed,stats:()=>({starts,finishes,cancels,peak,retries})}
}
const iphone='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile Safari/604.1';
const android='Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 Chrome/142.0 Mobile Safari/537.36';
const desktopUA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/142.0 Safari/537.36';
const {ctx}=harness({ua:iphone});
(async()=>{
 const data=crypto.randomBytes(33*mib+17);
 for(const ua of [iphone,android]){
  const h=harness({ua,dropStart:true,dropAck:true,dropFinish:true});h.nodes.files.files=[file('file.bin',data)];await h.nodes.files.onchange();
  assert.equal(h.completed.length,1);assert(h.completed[0].equals(data));assert.equal(h.stats().starts,1);assert.equal(h.stats().finishes,2);assert.equal(h.stats().retries,1);assert(h.stats().peak>=2&&h.stats().peak<=8);
  assert.equal(h.reports.at(-1).active,false);assert.equal(h.reports.at(-1).writtenBytes,data.length);assert(!h.messages.some(m=>m.error));
  assert.equal(h.reports.at(-1).activeTransport,'http-parallel');
  assert.equal(h.reports.at(-1).hashComputedBytes,0);assert.equal(h.reports.at(-1).checksumBytes,0);assert.equal(h.reports.at(-1).hashWallMs,0);assert.equal(h.reports.at(-1).hashWorkerWaitAccumulatedMs,0);
 }
 const iosStreamCap=harness({ua:iphone,streaming:true});iosStreamCap.nodes.files.files=[file('ios.bin',data)];await iosStreamCap.nodes.files.onchange();
 assert.equal(iosStreamCap.reports.at(-1).activeTransport,'http-parallel');
 for(const ua of [android,desktopUA]){
  const s=harness({ua,streaming:true,dropAck:true});s.nodes.files.files=[file('stream.bin',data)];await s.nodes.files.onchange();
  assert.equal(s.completed.length,1);assert(s.completed[0].equals(data));assert.equal(s.reports.at(-1).activeTransport,'http-streaming');assert.equal(s.reports.at(-1).hashComputedBytes,0);
 }
 const streamFallback=harness({ua:android,streaming:true,failStreaming:true});streamFallback.nodes.files.files=[file('stream.bin',data)];await streamFallback.nodes.files.onchange();
 assert.equal(streamFallback.stats().starts,2);assert(streamFallback.completed[0].equals(data));assert.equal(streamFallback.reports.at(-1).activeTransport,'http-parallel');
 const legacy=harness({ua:iphone,parallel:false,dropAck:true});legacy.nodes.files.files=[file('file.bin',data),file('empty',Buffer.alloc(0))];await legacy.nodes.files.onchange();assert.equal(legacy.completed.length,2);assert(legacy.completed[0].equals(data));assert.equal(legacy.stats().peak,1);
 const fallback=harness({ua:android,failParallel:true});fallback.nodes.files.files=[file('file.bin',data)];await fallback.nodes.files.onchange();assert.equal(fallback.stats().starts,2);assert(fallback.completed[0].equals(data));assert.equal(fallback.reports.at(-1).activeTransport,'legacy-compatibility');
 const cancelled=harness({ua:iphone,cancel:true});cancelled.nodes.files.files=[file('file.bin',data)];await cancelled.nodes.files.onchange();assert.equal(cancelled.completed.length,0);assert.equal(cancelled.stats().cancels,1);
 const corrupt=harness({ua:android,badChecksum:true});corrupt.nodes.files.files=[file('file.bin',data)];await corrupt.nodes.files.onchange();assert.equal(corrupt.completed.length,0);assert.equal(corrupt.stats().starts,1);assert.equal(corrupt.stats().cancels,1);
 console.log('PASS: real browser pipeline with HTTP Streaming + Parallel 8 fallback, iOS/Android UA, exact bytes, lost ACK, cancellation and invalid segment rejection');
})().catch(e=>{console.error(e);process.exitCode=1});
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


(async()=>{
 const code=script.slice(script.indexOf('async function benchmarkNetwork('),script.indexOf('if($("networkbenchmark"))'));
 const benchmark=vm.runInNewContext(code+';benchmarkNetwork');
 let active=0,peak=0,seq=0,tick=0;
 const request=async(path,options)=>{assert.equal(path,'/benchmark/network');assert.equal(options.body.byteLength,4194304);active++;peak=Math.max(peak,active);const id=String(++seq);await new Promise(r=>setImmediate(r));active--;return {json:async()=>({bytes:4194304,connectionID:id,tcpConnections:peak})}};
 const results=await benchmark(request,()=>++tick);
 assert.equal(Array.from(results,r=>r.lanes).join(','),'1,2,4,6,8,12,16,24,32');
 assert.equal(peak,32);assert.equal(active,0);
 for(const r of results){assert.equal(r.bytes,4194304*r.lanes*Math.max(2,8/r.lanes));assert.equal(r.observedConnections,r.bytes/4194304);assert(r.mbps>0)}
 await assert.rejects(()=>benchmark(async()=>({json:async()=>({bytes:1,connectionID:'x'})}),()=>++tick),/Benchmark byte mismatch/);
 console.log('PASS: network benchmark concurrency sweep, byte accounting and invalid ACK rejection');
})().catch(e=>{console.error(e);process.exitCode=1});

const labInstaller=fs.readFileSync("install/macos.sh","utf8");assert(labInstaller.includes("refusing older fallback") && labInstaller.includes("verified-update.json?refresh="));assert(desktop.includes("Cannot establish latest verified LAB build; refusing older fallback"));

// Compile and exercise the real Swift writer/receiver on macOS CI.
// Linux can run the browser harness but Apple Darwin APIs are unavailable.
if(process.platform==='darwin'){
 const os=require('os'),path=require('path'),cp=require('child_process');
 const a=source.indexOf('final class OCPHTTPPositionalWriter'),b=source.indexOf('private final class OCPPhoneSession',a);
 assert(a>=0&&b>a);
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'ocp-http-v26-'));
 try{
 const swift='import Foundation\nimport Darwin\nenum OCPPhoneTransfer {static let chunkSize=8*1024*1024;static func safeName(_ name:String)->String{name}}\n'+source.slice(a,b)+`
 let bytes=Data(repeating:0x55,count:4194304),other=Data(repeating:0x44,count:4194304),corrupt=Data(repeating:0x99,count:4194304)
 func wait(_ done:()->Bool){let limit=Date().addingTimeInterval(20);while !done() && Date()<limit{RunLoop.current.run(until:Date().addingTimeInterval(0.01))};precondition(done())}
 let upload=try OCPPhoneUpload(name:"parallel",size:8388608,ownerDeviceID:"device-a")
 upload.parallel=true
 precondition(upload.belongsToDevice("device-a") && !upload.belongsToDevice("device-b"))
 var high:Int?,low:Int?,dup:Int?,inFlightBad:Int?,committedBad:Int?,committedDup:Int?,bad:Int?
 upload.appendSegment(other,offset:4194304){high=$0}
 upload.appendSegment(bytes,offset:0){low=$0}
 upload.appendSegment(bytes,offset:0){dup=$0}
 upload.appendSegment(corrupt,offset:0){inFlightBad=$0}
 upload.appendSegment(other,offset:1){bad=$0}
 wait{high != nil && low != nil && dup != nil && inFlightBad != nil && bad != nil}
 precondition(high==200 && low==200 && dup==200 && inFlightBad==409 && bad==400 && upload.received==8388608)
 upload.appendSegment(bytes,offset:0){committedDup=$0}
 upload.appendSegment(corrupt,offset:0){committedBad=$0}
 wait{committedDup != nil && committedBad != nil}
 precondition(committedDup==200 && committedBad==409 && upload.received==8388608)
 try upload.finish()
 let actual=try Data(contentsOf:upload.file);precondition(actual==bytes+other)
 let report=upload.transferReport(activeConnectionCount:0)
 precondition((report["diskWriteBytes"] as? Int64)==8388608)
 precondition((report["checksumBytes"] as? Int64)==0)
 precondition((report["activeTCPConnections"] as? Int)==0)
 let legacy=try OCPPhoneUpload(name:"legacy",size:8388608)
 var reject:Int?,first:Int?,repeatAck:Int?,repeatBad:Int?,second:Int?
 legacy.appendSegment(other,offset:4194304){reject=$0}
 precondition(reject==409)
 legacy.appendSegment(bytes,offset:0){first=$0};wait{first != nil}
 legacy.appendSegment(bytes,offset:0){repeatAck=$0};wait{repeatAck != nil}
 legacy.appendSegment(corrupt,offset:0){repeatBad=$0};wait{repeatBad != nil}
 legacy.appendSegment(other,offset:4194304){second=$0};wait{second != nil}
 precondition(first==200 && repeatAck==200 && repeatBad==409 && second==200)
 try legacy.finish()
 let cancelled=try OCPPhoneUpload(name:"cancel",size:4194304)
 cancelled.parallel=true;var status:Int?
 cancelled.appendSegment(bytes,offset:0){status=$0}
 cancelled.abandonForReplacement();wait{status != nil && !FileManager.default.fileExists(atPath:cancelled.folder.path)};precondition(status != 200 && cancelled.received==0 && !FileManager.default.fileExists(atPath:cancelled.folder.path))
 let streamed=try OCPPhoneUpload(name:"streamed",size:8388608,segmentBytes:4194304)
 streamed.parallel=true;streamed.streaming=true
 guard case .stream(let sw)=streamed.beginStreamSegment(offset:0,length:4194304) else{fatalError("stream start failed")}
 var streamErr=false,streamDone:Int?,streamDup:Int?,streamBad:Int?
 streamed.writeStreamSlice(sw,data:bytes.subdata(in:0..<2097152),offset:0){streamErr=true}
 streamed.writeStreamSlice(sw,data:bytes.subdata(in:2097152..<4194304),offset:2097152){streamErr=true}
 streamed.finishStreamSegment(offset:0,length:4194304,failed:streamErr){streamDone=$0}
 wait{streamDone != nil};precondition(streamDone==200 && !streamErr && streamed.received==4194304)
 guard case .duplicate=streamed.beginStreamSegment(offset:0,length:4194304) else{fatalError("expected duplicate")}
 streamed.verifyDuplicateSegment(bytes,offset:0){streamDup=$0}
 streamed.verifyDuplicateSegment(corrupt,offset:0){streamBad=$0}
 wait{streamDup != nil && streamBad != nil};precondition(streamDup==200 && streamBad==409)
 streamed.abandonForReplacement()
 let big=try OCPPhoneUpload(name:"sparse",size:4294967297)
 big.parallel=true;var tail:Int?
 let last=Data([0x7f])
 big.appendSegment(last,offset:4294967296){tail=$0};wait{tail != nil};precondition(tail==200)
 do{try big.finish();fatalError("gap accepted")}catch{}
 let handle=try FileHandle(forReadingFrom:big.file);try handle.seek(toOffset:4294967296);let end=try handle.read(upToCount:1);try handle.close();precondition(end==last)
 big.abandonForReplacement()
 print("PASS: actual Swift HTTP positional writes, exact-byte duplicate/corrupt retry checking, legacy order, cancellation, size verification and >4 GiB offsets")
 `;
 const file=path.join(dir,'main.swift');fs.writeFileSync(file,swift);cp.execFileSync('swift',[file],{stdio:'inherit'});
 }finally{fs.rmSync(dir,{recursive:true,force:true})}
}

