const fs=require('fs'),vm=require('vm'),assert=require('assert'),crypto=require('crypto');
const source=fs.readFileSync('clipboard-lab/PhoneManager.swift','utf8');
const page=source.split('static let page = #"""')[1].split('"""#')[0];
const script=page.split('<script>')[1].split('</script>')[0];
new vm.Script(script);
// WebKit parallel is opt-in and bounded; legacy Safari path remains the default.
const gate=script.split('const experimentalWebKit=')[1].split(';')[0];
const eligible=(checked,worker)=>vm.runInNewContext(gate,{isIOS:true,isSafari:true,document:{getElementById:()=>({checked})},Worker:worker,Blob});
assert.strictEqual(eligible(false,function(){}),true);assert.strictEqual(eligible(true,undefined),false);assert.strictEqual(eligible(true,function(){}),true);
const laneProfileCode=script.slice(script.indexOf('function fastPathProfile('),script.indexOf('function adaptiveUploadController('));
const profile=vm.runInNewContext(laneProfileCode+';fastPathProfile',{benchmarkLaneHint:12});assert.equal(profile(false,false,32,100,8).lanes,8);assert.equal(profile(false,false,4,100,8).lanes,4);
const adaptiveCode=script.slice(script.indexOf('function adaptiveUploadController('),script.indexOf('async function uploadFiles(prepare)'));
const adaptive=vm.runInNewContext(adaptiveCode+';adaptiveUploadController');
const ctl=adaptive(8,100,4194304);assert.equal(ctl.target,2);assert.equal(ctl.observe(10,100,0),4);assert.equal(ctl.observe(20,100,0),6);assert.equal(ctl.observe(30,100,0),8);assert.equal(ctl.observe(30,300,0),6);assert.equal(ctl.observe(30,100,0),6);assert.equal(ctl.observe(30,100,0),6);assert.equal(ctl.observe(30,100,0),8);assert.equal(ctl.observe(30,100,1),6);assert.equal(adaptive(3,100,4194304).max,3);assert.equal(adaptive(16,100,8388608).max,4);assert.equal(adaptive(8,1,4194304).target,1);
assert.equal(adaptive(32,100,4194304,false,134217728).max,32);assert.equal(adaptive(32,100,4194304,false,67108864).max,16);assert.equal(adaptive(32,100,4194304,false,999999999).max,32);
console.log('PASS: adaptive WebKit concurrency, retry/RTT backoff, cooldown recovery, server and buffer limits');
const tunnel=adaptive(8,100,4194304,true);assert.equal(tunnel.target,1);assert.equal(tunnel.observe(10,100,0),2);assert.equal(tunnel.observe(15,110,0),3);assert.equal(tunnel.observe(5,500,1),1);assert.equal(tunnel.observe(10,100,0),1);assert.equal(tunnel.observe(10,100,0),1);assert.equal(tunnel.observe(10,100,0),2);
const profileCode=script.slice(script.indexOf('function internetUploadProfile()'),script.indexOf('let uploadCapabilityCache'));
for(const [protocol,hostname,expected] of [['https:','example.trycloudflare.com',true],['http:','192.168.2.47',false],['https:','localhost',false],['https:','10.0.0.1',false]])assert.equal(vm.runInNewContext(profileCode+';internetUploadProfile()',{location:{protocol,hostname}}),expected);
console.log('PASS: internet conservative startup and congestion backoff');

const transportCode=script.slice(script.indexOf('function adaptiveBinaryWindowBytes'),script.indexOf('async function uploadFiles('));
const transport=vm.runInNewContext(transportCode+';({adaptiveBinaryWindowBytes,chooseBinaryChunkBytes,selectTransferTransport})',{navigator:{deviceMemory:8}});
assert.equal(transport.adaptiveBinaryWindowBytes(5*1024*1024,false),8*1024*1024);
assert.equal(transport.adaptiveBinaryWindowBytes(5*1024**3,false),128*1024*1024);
assert.equal(transport.adaptiveBinaryWindowBytes(5*1024**3,true),16*1024*1024);
assert.equal(vm.runInNewContext(transportCode+";adaptiveBinaryWindowBytes(5*1024**3)",{navigator:{deviceMemory:32}}),256*1024*1024);
assert.equal(transport.selectTransferTransport({internet:false,isIOS:true,isSafari:true,fileSize:32*1024*1024,capability:{binaryWebSocket:true,binaryWebSocketDefault:true},webSocketAvailable:true}).transport,'binary-websocket');
assert.equal(transport.selectTransferTransport({internet:false,isIOS:true,isSafari:true,fileSize:32*1024*1024,capability:{parallelSegments:true,version:2,chunkBytes:4194304},webSocketAvailable:true}).transport,'http-parallel');
assert.equal(transport.selectTransferTransport({internet:true,isIOS:true,isSafari:true,fileSize:32*1024*1024,capability:null,webSocketAvailable:true}).transport,'http-stream');
assert.equal(transport.chooseBinaryChunkBytes({binaryChunkBytes:[4194304,8388608]},64*1024*1024),8388608);assert.equal(transport.chooseBinaryChunkBytes({binaryChunkBytes:[4194304]},64*1024*1024),4194304);
assert.equal(transport.chooseBinaryChunkBytes({binaryChunkBytes:[4194304,8388608,33554432],receiverBufferBytes:4194304},64*1024*1024),4194304);
assert.equal(transport.chooseBinaryChunkBytes({binaryChunkBytes:[33554432],receiverBufferBytes:4194304},64*1024*1024),0);
assert.equal(transport.selectTransferTransport({internet:false,isIOS:false,isSafari:true,fileSize:32*1024*1024,capability:{binaryWebSocket:true,binaryWebSocketDefault:true},webSocketAvailable:true}).transport,'http-stream');
assert(source.includes('"binaryWebSocketDefault":true') && source.includes('"binaryPreconnect":true'));
assert.equal(transport.chooseBinaryChunkBytes({binaryChunkBytes:[262144,524288,1048576,2097152,4194304,8388608,16777216,33554432],receiverBufferBytes:16777216},5*1024**3),16777216);
assert.equal(transport.chooseBinaryChunkBytes({binaryChunkBytes:[262144,524288],receiverBufferBytes:16777216},512*1024),524288);
const socketCode=script.slice(script.indexOf('function queryParam('),script.indexOf('async function binaryUpload('));
const socketSelector=vm.runInNewContext(socketCode+';chooseBinarySocketCount',{URLSearchParams,location:{search:''},navigator:{hardwareConcurrency:16}});
assert.deepEqual([socketSelector(1),socketSelector(32*1024*1024),socketSelector(128*1024*1024)],[1,8,8]);
for(const count of [1,2,4,6,8])assert.equal(vm.runInNewContext(socketCode+';chooseBinarySocketCount',{URLSearchParams,location:{search:'?wssockets='+count},navigator:{hardwareConcurrency:2}})(128*1024*1024),count);
assert(source.includes('binaryOwnerIDs') && source.includes('binaryOwnersSnapshot') && source.includes('joinBinary'));
assert(script.includes('metrics.activeSockets=openedSockets') && script.includes('metrics.acknowledgedBytes=window.acked'));
assert(script.includes('if(!binaryExperimental&&!parallel&&!fallbackReason)'));
assert(source.includes('"submittedBytes":payloadReceived') && source.includes('"acknowledgedBytes":binaryNeedsVerification ? binaryContiguous : received'));
const controllerCode=script.slice(script.indexOf('function binaryWindowController('),script.indexOf('class BinaryWindow {'));
const makeWindow=vm.runInNewContext(controllerCode+';binaryWindowController');
const wsCtrl=makeWindow(128*1048576,4194304);assert.equal(wsCtrl.target,8*1048576);
assert.equal(wsCtrl.observe(30,50),12*1048576);assert.equal(wsCtrl.observe(45,60),16*1048576);
assert.equal(wsCtrl.observe(5,200),8*1048576);assert.equal(wsCtrl.observe(30,50),8*1048576);assert.equal(wsCtrl.observe(30,50),8*1048576);
for(let i=0;i<50;i++)wsCtrl.observe(50,50);assert.equal(wsCtrl.target,128*1048576);
assert.equal(wsCtrl.observe(0,0,true),64*1048576);
const fixed=makeWindow(32*1048576,4194304,true);assert.equal(fixed.observe(0,0,true),32*1048576);
const rateFn=script.slice(script.indexOf('function binaryRateGuard('),script.indexOf('function binaryWindowController('));
const makeGuard=vm.runInNewContext(rateFn+';binaryRateGuard');const rate=makeGuard();assert(!rate.observe(10e6,2000));assert(!rate.observe(10e6,2000));assert(rate.observe(10e6,2000));assert(!rate.observe(100e6,2000));
console.log('PASS: adaptive binary window and safe smart transport selection');


// Exercise the actual shared pool scheduler with more lanes than workers.
const poolCode=script.slice(script.indexOf('const idleWorkers=workers.slice()'),script.indexOf('const hashFor=async'));
assert(poolCode.includes('hashWaiters'));
(async()=>{const workers=[{terminate(){}},{terminate(){}}];const pool=vm.runInNewContext('(()=>{'+poolCode+';return {acquireWorker,releaseWorker}})()',{workers,Promise});const a=await pool.acquireWorker(),b=await pool.acquireWorker();let assigned=false;const c=pool.acquireWorker().then(w=>{assigned=true;return w});await Promise.resolve();assert(!assigned);pool.releaseWorker(a,true);assert.strictEqual(await c,a);const d=pool.acquireWorker();pool.releaseWorker(b,false);pool.releaseWorker(a,false);assert.strictEqual(await d,null)})().catch(e=>{console.error(e);process.exitCode=1});

assert(source.includes('keepAlive:Bool=false') && source.includes('self.continuedRequests.remove(id);self.lastActivity[id]=Date();self.read(c,id,self.pendingHTTPBytes.removeValue(forKey:id) ?? Data())'));
assert(source.includes('keepAlive:headers["connection"]?.lowercased() != "close"'));assert(!source.includes('keepAlive:headers["connection"]?.lowercased() != "close" && self.effectiveMode != .internet'));assert(source.includes('parallelChecksumBytes') && source.includes('parallelDiskWriteBytes') && source.includes('"receivedBytes":received'));assert(source.includes('headers["x-ocp-restart"] != "1"'));assert(source.includes("Date().timeIntervalSince(pending.lastActivity)>=90") && source.includes("HTTP Parallel stalled: ACK timeout") && source.includes("payloadRecorded:measuring != nil"));assert(source.includes('currentUploadAbort?.abort()') && source.includes('sourceSignal=providedSignal||((uploading&&currentUploadAbort&&!path.endsWith("/cancel"))?currentUploadAbort.signal:null)'));assert(source.includes('while(uploading)await new Promise(resolve=>setTimeout(resolve,25))'));assert(source.includes('const files=Array.from($("files").files);return uploadFiles(async()=>files'));assert(script.includes('[1,2,4,6,8,12,16,24,32]') && script.includes('const measuredCap='));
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
assert(desktop.includes('freshLabPointer("ocp-lab-arm64")') && desktop.includes('freshLabPointer("ocp-lab-universal")'));assert(desktop.includes('pointerURL(channel)'));
const pointerLoader=desktop.split('static func freshLabPointer(')[1].split('static func staticVerifiedPreview')[0];assert(!pointerLoader.includes('api.github.com'));assert(desktop.includes('guard warnings.isEmpty else { throw fail'));assert(!desktop.includes('pointerURL("ocp-arm64")') && !desktop.includes('pointerURL("ocp-verified")'));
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
assert(source.includes('chunk=ios?4*1024*1024:8*1024*1024') && source.includes('attempts=5') && source.includes('attempt===attempts-1'));
assert(source.includes('readAsArrayBuffer(piece)') && source.includes('await readUploadSlice(f,offset,end,ios)'));
assert(source.includes('completedUploads.contains(key)') && source.includes('completedUploads.append(pending.id)'));
assert(source.includes('parts[2]=="status"') && source.includes('String(pending.received)'));
assert(script.includes('xhr.open("POST","/upload-stream/"+upload,true)') && script.includes('if(!parallel&&!transportHealth.parallelFailure&&!transportHealth.binaryFailure&&(!ios&&!safari||experimentalWebKit&&f.size>=16777216)&&f.size>0)'));
assert(script.includes('if(uploading||ended)return;while(previewActive<1') && script.includes('if(!ready||ended||uploading)return'));
assert(script.includes('worker.postMessage(data,[data])') && script.includes('data:e.data},[e.data]'));
assert(script.includes('data.byteLength!==end-offset') && script.includes('SHA worker timeout'));
assert(source.includes('Self.segmentHashQueue.async') && source.includes('attributes:.concurrent'));
assert(source.includes('Darwin.pwrite(handle.fileDescriptor') && source.includes('parallelWriter?.close()'));
assert(source.includes('receiverQueueDepth') && source.includes('peakBufferedBytes') && source.includes('diskWriteLatencyMs'));assert(source.includes('activeTCPConnections') && source.includes('totalTCPConnections') && source.includes('activeConnectionCount:pending.activePayloadConnectionCount(Set(connections.keys))'));console.log('PASS: active versus total TCP diagnostics are exposed separately');assert(source.includes('Binary WebSocket fallback') && source.includes('binaryFrameMaxBytes'));assert(source.includes('x-ocp-segment-bytes') && source.includes('let segmentBytes:Int64'));assert(source.includes('verifyWholeFileAsync') && source.includes('whole_file_checksum'));
// Destination preference is browser-persisted, device-scoped, and shared by every transport.
assert(page.includes('value="desktop">Desktop trên Mac') && page.includes('value="documents">Documents trên Mac') && page.includes('value="movies">Movies trên Mac') && page.includes('value="music">Music trên Mac') && page.includes('value="pictures">Pictures trên Mac'));
assert(script.includes('ocp.phone.upload.destination.v2') && script.includes('ocp.phone.device.id.v1') && script.includes('localStorage.setItem(destinationSlot'));
assert(script.includes('"X-OCP-Device-ID":deviceID') && script.includes('request("/upload/preference"'));
assert(source.includes('destinationPreferences') && source.includes('setDestinationPreference') && source.includes('destinationPreference(headers["x-ocp-device-id"])'));
assert(source.includes('pending.saveDestination=requestedDestination') && source.includes('FileManager.SearchPathDirectory') && source.includes('publishSavedFileURL(destination)'));
const destinationCode=script.slice(script.indexOf('const destinationSlot'),script.indexOf('let busy='));
const destinationModel=vm.runInNewContext(destinationCode+';({validDestination,localDestination})',{localStorage:{getItem:()=>null,setItem:()=>{}}});
for(const value of ['clipboard','downloads','desktop','documents','movies','music','pictures'])assert(destinationModel.validDestination(value));
assert(!destinationModel.validDestination('token-or-other-secret'));
const uploadScript=script.slice(script.indexOf('function uploadAck('),script.indexOf('setInterval(()=>{if(ended'));
const id='12345678-1234-1234-1234-123456789012';
function file(name,bytes){const blob=new Blob([bytes]);Object.defineProperty(blob,'name',{value:name});return blob}
function harness({ua,platform='',touch=0,expectedChunk,failures=0,dropAfterCommit=false,dropFinish=false,failRead=false,cancel=false,streamFail=false,parallel=false,binary=false,parallelFail=false}){
 let ctx,active=null,completed=[],finalReports=new Map(),attempts=0,maxChunk=0,reads=0,requests=0,finishAttempts=0,cancels=0,streams=0;
 let readFailed=false,ackDropped=false,finishDropped=false,failed=0;
 const messages=[],nodes={files:{files:[],value:''},cancelupload:{},folders:{files:[],value:''}};
 let concurrent=0,peak=0,segmentRetries=0;const starts=[];let sequence=0;const uuid=()=>id.slice(0,-4)+String(++sequence).padStart(4,'0');
 class FakeReader {
  readAsArrayBuffer(blob){reads++;
   if(failRead&&!readFailed){readFailed=true;this.error=Error('provider failed');return queueMicrotask(()=>this.onerror())}
   blob.arrayBuffer().then(result=>{this.result=result;this.onload()},err=>{this.error=err;this.onerror()});
  }
  abort(){this.onabort()}
 }
 function handle(path,buffer){
  attempts++;assert(active,'active upload required');assert(buffer instanceof ArrayBuffer,'network receives fully materialized ArrayBuffer, never lazy Blob');
  const offset=Number(path.split('/').pop()),data=Buffer.from(buffer);maxChunk=Math.max(maxChunk,data.length);
  assert(data.length<=expectedChunk,'bounded payload');
  if(cancel){ctx.uploadCancelled=true;return {abort:true}}
  if(failed<failures){failed++;return {error:true}}
  if(offset===active.received){active.chunks.push(data);active.last={offset,data};active.received+=data.length;}
  else assert(active.last && offset===active.last.offset && active.last.data.equals(data),'retry is byte-identical');
  if(dropAfterCommit&&!ackDropped){ackDropped=true;return {error:true}}
  return {status:200,text:String(active.received)}
 }
 class FakeXHR {
  constructor(){this.status=0;this.upload={};this.headers={}}
  open(method,path){this.path=path}
  setRequestHeader(key,value){this.headers[key]=value}
  send(buffer){if(this.path.startsWith('/upload-stream/')){streams++;assert(buffer instanceof Blob);buffer.arrayBuffer().then(raw=>{if(streamFail){active.received=1024;active.chunks=[Buffer.from(raw).subarray(0,1024)];this.onerror();return}assert.equal(raw.byteLength,active.size);assert.equal(this.headers["X-OCP-SHA256"],crypto.createHash("sha256").update(Buffer.from(raw)).digest("hex"));completed.push({name:active.name,data:Buffer.from(raw)});finalReports.set(active.id,{active:false,submittedBytes:active.size,receivedBytes:active.size,writtenBytes:active.size,acknowledgedBytes:active.size,checksumBytes:active.size,diskWriteBytes:active.size,totalTCPConnections:1,activeTCPConnections:0});active=null;this.status=200;this.responseText=JSON.stringify({items:[]});this.onload()});return}const res=handle(this.path,buffer);queueMicrotask(()=>{if(res.abort)this.onabort();else if(res.error)this.onerror();else{this.status=res.status;this.responseText=res.text;this.onload()}})}
  abort(){this.onabort()}
 }
 const fetch=async(path,opts)=>{const res=handle(path,opts.body);if(res.error||res.abort)throw Error('connection lost');return {status:res.status,ok:true,text:async()=>res.text}};
 const response=(text,json)=>({text:async()=>text,json:async()=>json});
 const request=async(path,opts={})=>{
  requests++;
  if(path==='/upload/capabilities')return response('',{version:parallel?2:1,parallelSegments:parallel,maxConnections:parallel?8:1,chunkBytes:4194304,binaryWebSocket:binary,binaryWebSocketDefault:binary,binaryChunkBytes:[4194304,8388608]});
  if(path==='/upload/start'){
   assert(!active);starts.push({...opts.headers});active={id:uuid(),name:decodeURIComponent(opts.headers['X-OCP-Filename']),size:Number(opts.headers['X-OCP-Size']),received:0,chunks:[],parallel:opts.headers['X-OCP-Parallel']==='2',segments:new Map()};
   return response(active.id);
  }
  if(active?.parallel&&/\/\d+$/.test(path)){
   if(parallelFail){const error=Error("HTTP parallel timeout");error.http=503;throw error}
   const offset=Number(path.split('/').pop()),data=Buffer.from(opts.body);assert.equal(opts.headers['X-OCP-SHA256'],crypto.createHash('sha256').update(data).digest('hex'));assert.equal(offset%4194304,0);assert.equal(data.length,Math.min(4194304,active.size-offset));concurrent++;peak=Math.max(peak,concurrent);await new Promise(r=>setTimeout(r,offset%8388608===0?15:1));concurrent--;if(active.segments.has(offset)){assert(active.segments.get(offset).equals(data));segmentRetries++}else{active.segments.set(offset,data);active.received+=data.length;if(dropAfterCommit&&!ackDropped){ackDropped=true;throw Error('lost segment acknowledgement')}}return response(String(offset+data.length));
  }
  if(path.endsWith('/metrics')){const key=path.split('/')[2];if(finalReports.has(key))return response('',finalReports.get(key));if(active?.id===key)return response('',{active:true,receivedBytes:active.received,writtenBytes:active.received,acknowledgedBytes:active.received,submittedBytes:active.received});throw Error('no snapshot')}
  if(path.endsWith('/status')){assert(active);return response(String(active.received))}
  if(path.endsWith('/cancel')){cancels++;active=null;return response('')}
  if(path.endsWith('/finish')){
   finishAttempts++;
   if(active){if(active.received!==active.size){const e=Error('incomplete');e.code='incomplete_file';e.http=409;throw e}const contents=Buffer.concat(active.parallel?[...active.segments.entries()].sort((a,b)=>a[0]-b[0]).map(x=>x[1]):active.chunks);assert.equal(opts.headers["X-OCP-SHA256"],crypto.createHash("sha256").update(contents).digest("hex"));completed.push({name:active.name,data:contents});finalReports.set(active.id,{active:false,submittedBytes:active.size,receivedBytes:active.size,writtenBytes:active.size,acknowledgedBytes:active.size,checksumBytes:active.size,diskWriteBytes:active.size,totalTCPConnections:1,activeTCPConnections:0});active=null;}
   if(dropFinish&&!finishDropped){finishDropped=true;throw Error('lost finish response')}
   return response('',{items:[]});
  }
  throw Error('unexpected request: '+path)
 };
 ctx={console,Blob,ArrayBuffer,setInterval,clearInterval,TextEncoder,performance,Uint8Array,Uint32Array,FileReader:FakeReader,AbortController,navigator:{userAgent:ua,platform,maxTouchPoints:touch},XMLHttpRequest:FakeXHR,fetch,$:name=>nodes[name]||(nodes[name]={}),busy:false,ready:true,ended:false,uploading:false,uploadCancelled:false,currentXHR:null,key:'key',tr:(a,b)=>a,msg:(value,error=false)=>messages.push({value,error}),setBusy:()=>{},bytes:n=>String(n),setTimeout:(fn,ms)=>setTimeout(fn,ms<3000?0:ms),clearTimeout,confirm:()=>true,endSession:()=>{ctx.ended=true},update:()=>{},request,pumpPreviews:()=>{}};
 vm.createContext(ctx);vm.runInContext(uploadScript,ctx);
 return {ctx,nodes,messages,completed,starts,commitBinary:data=>{assert(active);active.chunks=[data];active.received=data.length},stats:()=>({attempts,maxChunk,reads,requests,finishAttempts,cancels,streams,failed,ackDropped,finishDropped,readFailed,peak,segmentRetries})}
}
const iphone='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile/15E148 Safari/604.1';
const android='Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 Chrome/142.0 Mobile Safari/537.36';
const {ctx}=harness({ua:iphone,expectedChunk:4*1024*1024});
(async()=>{
 const data=crypto.randomBytes(5*1024*1024+123),short=crypto.randomBytes(512*1024+17);
 const h=harness({ua:iphone,expectedChunk:4*1024*1024,failures:4,dropAfterCommit:true,dropFinish:true,failRead:true});
 h.nodes.files.files=[file('video lớn.mov',data),file('ảnh.jpg',short),file('rỗng.txt',Buffer.alloc(0))];
 await h.nodes.files.onchange();
 assert.equal(h.completed.length,3);assert(h.completed[0].data.equals(data));assert(h.completed[1].data.equals(short));assert.equal(h.completed[2].data.length,0);
 const stats=h.stats();assert.equal(stats.maxChunk,4*1024*1024);assert.equal(stats.reads,3);assert(stats.failed===4&&stats.ackDropped&&stats.finishDropped&&stats.readFailed);
 assert.equal(stats.finishAttempts,4);assert.equal(stats.cancels,0);assert(!h.ctx.uploading);assert(!h.messages.some(x=>x.error));
 assert(h.messages.some(x=>x.value.includes('Đang thử lại')));assert(h.messages.some(x=>x.value.includes('Đã nhận: video lớn.mov')&&x.value.includes('100%')));
 console.log('PASS: iPhone Safari real Blob, FileReader fallback, 4 failed attempts, lost chunk acknowledgement, lost finish response, multiple files, empty file and exact bytes');
 const large=crypto.randomBytes(17*1024*1024+123);
 const a=harness({ua:android,expectedChunk:8*1024*1024,dropAfterCommit:true,streamFail:true});
 a.nodes.files.files=[file('android.mp4',large)];await a.nodes.files.onchange();
 assert.equal(a.completed.length,1);assert(a.completed[0].data.equals(large));assert.equal(a.stats().maxChunk,8*1024*1024);assert.equal(a.stats().reads,0);assert.equal(a.stats().streams,1);assert.equal(a.stats().cancels,1);
 for(const ua of [android,'Mozilla/5.0 Chrome/142.0']){const direct=harness({ua,expectedChunk:8*1024*1024});direct.nodes.files.files=[file('direct.mp4',large)];await direct.nodes.files.onchange();assert.equal(direct.completed.length,1);assert(direct.completed[0].data.equals(large));assert.equal(direct.stats().streams,1);assert.equal(direct.stats().attempts,0);assert.equal(direct.stats().cancels,0)}
 console.log('PASS: Android 17 MiB transfer with 8 MiB frames and exact bytes');
 const tiny=harness({ua:android,expectedChunk:8*1024*1024});let tinyReport;
 tiny.ctx.showTransferMetrics=r=>tinyReport=r;tiny.nodes.files.files=[file('tiny.jpg',short)];await tiny.nodes.files.onchange();
 assert.equal(tinyReport.active,false);assert.equal(tinyReport.activeTransport,'http-stream');assert.equal(tinyReport.acknowledgedBytes,short.length);assert.equal(tinyReport.writtenBytes,short.length);assert.equal(tinyReport.checksumBytes,short.length);assert.equal(tinyReport.diskWriteBytes,short.length);assert.equal(tinyReport.activeTCPConnections,0);
 console.log('PASS: completed Streaming report uses final receiver snapshot, not client counters');
 const parallelData=crypto.randomBytes(33*1024*1024+17);
 const multi=harness({ua:android,expectedChunk:4194304,parallel:true,dropAfterCommit:true});let report;multi.ctx.showTransferMetrics=value=>{report=value};multi.nodes.files.files=[file('parallel.mp4',parallelData)];await multi.nodes.files.onchange();assert.equal(multi.completed.length,1);assert(multi.completed[0].data.equals(parallelData));assert(multi.stats().peak>=2&&multi.stats().peak<=8);assert.equal(multi.stats().segmentRetries,1);assert(report.peakBufferedSegments>=2&&report.peakBufferedSegments<=10);assert.equal(report.bytes,parallelData.length);assert.equal(report.active,false);assert.equal(report.acknowledgedBytes,parallelData.length);assert.equal(report.writtenBytes,parallelData.length);assert.equal(report.clientAcknowledgedBytes,parallelData.length);assert.equal(report.diskWriteBytes,parallelData.length);assert.equal(report.receiverMetricsAvailable,true);assert(multi.stats().peak<=8);assert.equal(multi.stats().streams,0);assert(!multi.messages.some(x=>x.error));console.log('PASS: parallel browser requests, segment SHA256, out-of-order completion, selective retry and exact bytes');
 const iosFast=harness({ua:iphone,expectedChunk:4194304,parallel:true});iosFast.ctx.crypto=crypto.webcrypto;iosFast.nodes.files.files=[file('ios-fast.mov',parallelData)];await iosFast.nodes.files.onchange();assert.equal(iosFast.completed.length,1);assert(iosFast.completed[0].data.equals(parallelData));assert.equal(iosFast.stats().streams,0);assert(iosFast.stats().peak>=2);assert(!page.includes('id="webkitparallel"'));assert(page.includes('grid-template-columns:repeat(3,minmax(0,1fr))'));
 // Binary failure must use a fresh negotiated 4 MiB HTTP Parallel session, not streaming.
 const binaryFail=harness({ua:iphone,expectedChunk:4194304,parallel:true,binary:true});
 binaryFail.ctx.crypto=crypto.webcrypto;binaryFail.ctx.WebSocket=function(){};binaryFail.ctx.navigator.deviceMemory=8;
 binaryFail.ctx.binaryUpload=async()=>{throw Error('socket disconnected')};
 binaryFail.nodes.files.files=[file('binary-fallback.mov',parallelData)];await binaryFail.nodes.files.onchange();
 assert.equal(binaryFail.starts.length,2);assert.equal(binaryFail.starts[0]['X-OCP-Segment-Bytes'],'8388608');assert.equal(binaryFail.starts[1]['X-OCP-Segment-Bytes'],undefined);assert.equal(binaryFail.starts[1]['X-OCP-Parallel'],'2');
 assert.equal(binaryFail.completed.length,1);assert(binaryFail.completed[0].data.equals(parallelData));assert.equal(binaryFail.stats().cancels,1);assert.equal(binaryFail.stats().streams,0);
 // Losing the HTTP finish reply after binary commit must retry the same upload ID.
 const binaryFinish=harness({ua:iphone,expectedChunk:4194304,parallel:true,binary:true,dropFinish:true});
 binaryFinish.ctx.crypto=crypto.webcrypto;binaryFinish.ctx.WebSocket=function(){};
 binaryFinish.ctx.binaryUpload=async()=>{binaryFinish.commitBinary(parallelData);return crypto.createHash('sha256').update(parallelData).digest('hex')};
 binaryFinish.nodes.files.files=[file('binary-finish.mov',parallelData)];await binaryFinish.nodes.files.onchange();
 assert.equal(binaryFinish.starts.length,1);assert.equal(binaryFinish.stats().finishAttempts,2);assert.equal(binaryFinish.stats().cancels,0);assert.equal(binaryFinish.completed.length,1);assert(binaryFinish.completed[0].data.equals(parallelData));assert(!binaryFinish.messages.some(x=>x.error));
 const forceHttp=harness({ua:iphone,expectedChunk:4194304,parallel:true,binary:true});forceHttp.ctx.crypto=crypto.webcrypto;forceHttp.ctx.WebSocket=function(){};forceHttp.ctx.URLSearchParams=URLSearchParams;forceHttp.ctx.location={protocol:'http:',hostname:'192.168.1.10',search:'?binaryws=0'};
 forceHttp.ctx.binaryUpload=async()=>{assert.fail('binaryws=0 must not use binary')};forceHttp.nodes.files.files=[file('forced-http.mov',parallelData)];await forceHttp.nodes.files.onchange();assert.equal(forceHttp.starts.length,1);assert.equal(forceHttp.starts[0]['X-OCP-Parallel'],'2');assert(forceHttp.completed[0].data.equals(parallelData));
 // A single failed WebSocket handshake disables it for all subsequent files in this page.
 const triple=harness({ua:iphone,expectedChunk:4194304,parallel:true,binary:true,parallelFail:true});
 triple.ctx.crypto=crypto.webcrypto;triple.ctx.WebSocket=function(){};let binaryAttempts=0,finalReport;
 triple.ctx.binaryUpload=async()=>{binaryAttempts++;throw Error('Binary handshake timeout')};
 triple.ctx.showTransferMetrics=value=>{finalReport=value};
 triple.nodes.files.files=[file('first.mov',large),file('second.mov',large)];await triple.nodes.files.onchange();
 assert.equal(binaryAttempts,1);assert.equal(triple.starts.length,4);assert.equal(triple.starts[1]['X-OCP-Parallel'],'2');assert.equal(triple.starts[2]['X-OCP-Parallel'],undefined);assert.equal(triple.starts[3]['X-OCP-Parallel'],undefined);
 assert.equal(triple.stats().cancels,2);assert.equal(triple.stats().streams,0);assert.equal(triple.completed.length,2);assert(triple.completed.every(f=>f.data.equals(large)));
 assert.equal(finalReport.activeTransport,'legacy-compatibility');assert.equal(finalReport.fallbackLevel,3);assert(finalReport.fallbackReason.includes('Binary handshake timeout'));assert(finalReport.fallbackReason.includes('HTTP Parallel fallback'));
 const profile=vm.runInNewContext('let benchmarkLaneHint=0;'+script.slice(script.indexOf('function fastPathProfile('),script.indexOf('function adaptiveUploadController('))+';fastPathProfile',{});assert.equal(profile(true,false,32,100,0).lanes,8);assert.equal(profile(true,false,32,100,0).initial,8);assert(profile(true,false,32,100,0).budget>=40*1048576);
 console.log('PASS: three-tier fallback, sticky handshake/parallel failure, exact bytes, and 8-lane iOS Fast Path');
 console.log('PASS: binary disconnect falls back to HTTP Parallel; lost binary finish response does not duplicate file; forced HTTP override');
 const pad=harness({ua:'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15) AppleWebKit/605.1.15 Safari/605.1.15',platform:'MacIntel',touch:5,expectedChunk:4*1024*1024});
 pad.nodes.files.files=[file('ipad.mov',data)];await pad.nodes.files.onchange();assert(pad.completed[0].data.equals(data));assert.equal(pad.stats().maxChunk,4*1024*1024);
 const chrom=harness({ua:iphone.replace('Version/18.0','CriOS/142.0'),expectedChunk:4*1024*1024});chrom.nodes.files.files=[file('ios-chrome.mov',short)];await chrom.nodes.files.onchange();assert(chrom.completed[0].data.equals(short));
 const stopped=harness({ua:iphone,expectedChunk:4*1024*1024,cancel:true});stopped.nodes.files.files=[file('cancel.mov',data)];await stopped.nodes.files.onchange();assert.equal(stopped.completed.length,0);assert.equal(stopped.stats().cancels,1);assert(!stopped.ctx.uploading);
 const failed=harness({ua:iphone,expectedChunk:4*1024*1024,failures:5});failed.nodes.files.files=[file('fail.mov',data)];await failed.nodes.files.onchange();assert.equal(failed.stats().attempts,5);assert.equal(failed.stats().cancels,1);assert(failed.messages.some(x=>x.error));assert(!failed.ctx.uploading);
 console.log('PASS: iPad desktop UA, Chrome iOS, cancellation, exhausted retry cleanup');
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

(async()=>{
 const code=script.slice(script.indexOf('async function benchmarkWebSocket('),script.indexOf('if($("networkbenchmark"))'));
 let sockets=0;
 class MockSocket {
 constructor(url,protocols){assert.equal(url.pathname,'/benchmark/ws');assert.equal(protocols.join(','),'ocp-benchmark,test-token');this.bufferedAmount=0;this.total=0;sockets++;queueMicrotask(()=>this.onopen())}
 send(data){assert(data instanceof Uint8Array);this.total+=data.byteLength;if(!data.byteLength)queueMicrotask(()=>this.onmessage({data:String(this.total)}))}
 close(){}
 }
 const benchmark=vm.runInNewContext(code+';benchmarkWebSocket',{WebSocket:MockSocket,URL,location:{href:'http://localhost/',protocol:'http:'},key:'test-token',Uint8Array,performance,setTimeout,clearTimeout});
 const results=await benchmark();assert.equal(sockets,31);assert.equal(Array.from(results,r=>r.lanes).join(','),'1,2,4,8,16');for(const r of results)assert.equal(r.bytes,r.lanes*16777216);
 console.log('PASS: WebSocket benchmark sender, handshake protocols and byte accounting');
})().catch(e=>{console.error(e);process.exitCode=1});


 // Compile and exercise the actual Swift segment parser, not a JS reimplementation.
 {
 const os=require('os'),path=require('path'),cp=require('child_process');
 const start=source.indexOf('    static func parseBinaryFileSegment(');
 const end=source.indexOf('    private func benchmarkSocket(',start);
 assert(start>=0 && end>start);
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'ocp-segment-'));
 try {
 const swift='import Foundation\nimport CryptoKit\nstruct Parser {\n'+source.slice(start,end)+'}\n'+`
 func frame(_ offset:UInt64,_ length:UInt32,_ payload:Data)->Data {
     var o=offset.bigEndian,l=length.bigEndian
     var d=withUnsafeBytes(of:&o){Data($0)}
     d.append(withUnsafeBytes(of:&l){Data($0)})
     d.append(Data(SHA256.hash(data:payload)));d.append(payload);return d
 }
 let payload=Data([1,2,3])
 let good=frame(5,3,payload)
 let parsed=Parser.parseBinaryFileSegment(good,fileSize:8)!
 precondition(parsed.offset==5 && parsed.payload==payload && parsed.sha256==Data(SHA256.hash(data:payload)))
 for bad in [Data(good.prefix(43)),frame(0,0,Data()),frame(0,4,payload),frame(0,2,payload),frame(UInt64.max,3,payload),frame(UInt64(Int64.max),3,payload),frame(0,4194305,payload)] {
     precondition(Parser.parseBinaryFileSegment(bad,fileSize:Int64.max)==nil)
 }
 precondition(Parser.parseBinaryFileSegment(good,fileSize:7)==nil)
 precondition(Parser.parseBinaryFileSegment(good,fileSize:-1)==nil)
 var padded=Data([0]);padded.append(good);padded.removeFirst()
 precondition(Parser.parseBinaryFileSegment(padded,fileSize:8)?.offset==5)
 var badHash=good;badHash[12] ^= 1
 precondition(Parser.parseBinaryFileSegment(badHash,fileSize:8) != nil)
 var badPayload=good;badPayload[44] ^= 1
 precondition(Parser.parseBinaryFileSegment(badPayload,fileSize:8) != nil)
 let large=Data(repeating:0x5a,count:4*1024*1024)
 precondition(Parser.parseBinaryFileSegment(frame(0,UInt32(large.count),large),fileSize:Int64(large.count))?.payload==large)
 print("PASS: binary file segment header bounds, overflow and SHA-256")
 `;
 const file=path.join(dir,'main.swift');fs.writeFileSync(file,swift);
 cp.execFileSync('swift',[file],{stdio:'inherit'});
 } finally {fs.rmSync(dir,{recursive:true,force:true});}
 }


 // Run the actual positional writer against a private temporary payload.
 {
 const os=require('os'),path=require('path'),cp=require('child_process');
 const start=source.indexOf('final class OCPBinarySegmentWriter {');
 const end=source.indexOf('// One upload at a time',start);
 assert(start>=0 && end>start);
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'ocp-writer-'));
 try {
 const swift='import Foundation\nimport CryptoKit\n'+source.slice(start,end)+`
 let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
 try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
 defer{try? FileManager.default.removeItem(at:root)}
 let file=root.appendingPathComponent("payload")
 precondition(FileManager.default.createFile(atPath:file.path,contents:nil,attributes:[.posixPermissions:0o600]))
 let writer=try OCPBinarySegmentWriter(file:file,size:8)
 func write(_ data:Data,_ offset:Int64)throws {try writer.write(data,offset:offset,sha256:Data(SHA256.hash(data:data)))}
 try write(Data([5,6,7,8]),4)
 try write(Data([1,2,3,4]),0)
 let expected=Data([1,2,3,4,5,6,7,8])
 let actual=try Data(contentsOf:file)
 precondition(actual==expected)
 for offset:Int64 in [-1,8,Int64.max,7] {
     do{try write(Data([9,9]),offset);fatalError("invalid offset accepted")}catch{}
 }
 do{try write(Data(),0);fatalError("empty segment accepted")}catch{}
 let original=Data([1,2,3,4])
 let digest=Data(SHA256.hash(data:original))
 for invalid in [Data(repeating:0,count:32),Data(repeating:0,count:31)] {
     do{try writer.write(original,offset:0,sha256:invalid);fatalError("invalid checksum accepted")}catch{}
 }
 do{try writer.write(Data([9,2,3,4]),offset:0,sha256:digest);fatalError("changed payload accepted")}catch{}
 let unchanged=try Data(contentsOf:file)
 precondition(unchanged==expected)
 DispatchQueue.concurrentPerform(iterations:8){i in
     try! write(Data([UInt8(i+10)]),Int64(i))
 }
 let concurrent=try Data(contentsOf:file)
 precondition(concurrent==Data((10..<18).map{UInt8($0)}))
 let largeFile=root.appendingPathComponent("large")
 precondition(FileManager.default.createFile(atPath:largeFile.path,contents:nil))
 let large=Data(repeating:0x5a,count:4*1024*1024)
 let largeWriter=try OCPBinarySegmentWriter(file:largeFile,size:Int64(large.count))
 try largeWriter.write(large,offset:0,sha256:Data(SHA256.hash(data:large)))
 let largeRead=try Data(contentsOf:largeFile)
 precondition(largeRead==large)
 print("PASS: positional writer bounds, concurrency, SHA-256 and 4 MiB")
 `;
 const file=path.join(dir,'main.swift');fs.writeFileSync(file,swift);
 cp.execFileSync('swift',[file],{stdio:'inherit'});
 } finally {fs.rmSync(dir,{recursive:true,force:true});}
 }


 // Exercise the actual upload receiver and writer with real temporary files.
 {
 const os=require('os'),path=require('path'),cp=require('child_process');
 const start=source.indexOf('final class OCPBinarySegmentWriter {');
 const end=source.indexOf('private final class OCPPhoneSession:',start);
 assert(start>=0 && end>start);
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'ocp-receiver-'));
 try {
 const swift='import Foundation\nimport CryptoKit\n'+source.slice(start,end)+`
 enum OCPPhoneTransfer {static let chunkSize=4194304;static func safeName(_ name:String)->String{name}}
 extension OCPPhoneUpload {func failForTest()throws{binaryWriter?.close()}}
 let owner=UUID(),other=UUID()
 let upload=try OCPPhoneUpload(name:"test",size:8)
 try upload.beginBinary(owner)
 let bytes=Data([1,2,3,4,5,6,7,8]),hash=Data(SHA256.hash(data:bytes))
 precondition(upload.acceptBinary(other,offset:0,payload:bytes,sha256:hash)=="invalid_session")
 precondition(upload.acceptBinary(owner,offset:0,payload:bytes,sha256:Data(repeating:0,count:32))=="invalid_checksum")
 precondition(upload.received==0)
 precondition(upload.acceptBinary(owner,offset:0,payload:bytes,sha256:hash)=="ack")
 precondition(upload.acceptBinary(owner,offset:0,payload:bytes,sha256:hash)=="ack")
 precondition(upload.received==8)
 precondition(upload.binaryContiguous==8)
 let changed=Data(repeating:9,count:8)
 precondition(upload.acceptBinary(owner,offset:0,payload:changed,sha256:Data(SHA256.hash(data:changed)))=="invalid_overlap")
 precondition(upload.acceptBinary(owner,offset:1,payload:Data([9]),sha256:Data(SHA256.hash(data:Data([9]))))=="invalid_offset")
 let actual=try Data(contentsOf:upload.file);precondition(actual==bytes)
 precondition(upload.endBinary(owner));try upload.finish()
 let integrity=try OCPPhoneUpload(name:"require-digest",size:8)
 integrity.requireWholeFileVerification=true
 try integrity.append(bytes,offset:0)
 do {try integrity.finish();fatalError("unverified HTTP published")} catch {}
 var validity:Bool?
 integrity.verifyWholeFileAsync(String(repeating:"0",count:64)){validity=$0}
 let verifyDeadline=Date().addingTimeInterval(5)
 while validity==nil && Date()<verifyDeadline{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(validity==false && integrity.verifiedWholeHash==nil)
 validity=nil
 integrity.verifyWholeFileAsync(hash.map{String(format:"%02x",$0)}.joined()){validity=$0}
 let correctDeadline=Date().addingTimeInterval(5)
 while validity==nil && Date()<correctDeadline{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(validity==true && integrity.verifiedWholeHash != nil)
 try integrity.finish()
 print("PASS: HTTP whole-file SHA-256 required before publication")
 let failing=try OCPPhoneUpload(name:"fail",size:8)
 try failing.beginBinary(owner);try failing.failForTest()
 precondition(failing.acceptBinary(owner,offset:0,payload:bytes,sha256:hash)=="upload_storage")
 precondition(failing.received==0)
 precondition(failing.cancelBinary(owner))
 precondition(!FileManager.default.fileExists(atPath:failing.folder.path))
 precondition(!failing.cancelBinary(owner))
 precondition(!upload.cancelBinary(owner))
 precondition(FileManager.default.fileExists(atPath:upload.file.path))
 let cancelled=try OCPPhoneUpload(name:"cancel",size:4194304)
 try cancelled.beginBinary(owner)
 let large=Data(repeating:7,count:4194304)
 var outcome:String?
 cancelled.acceptBinaryAsync(owner,offset:0,payload:large,sha256:Data(SHA256.hash(data:large))){outcome=$0}
 precondition(!cancelled.cancelBinary(other))
 precondition(cancelled.cancelBinary(owner))
 let deadline=Date().addingTimeInterval(5)
 while outcome==nil && Date()<deadline{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(outcome=="invalid_session")
 precondition(cancelled.received==0 && cancelled.binaryOwner==nil)
 precondition(!FileManager.default.fileExists(atPath:cancelled.folder.path))
 for reason in ["disconnect","timeout"] {
     let abandoned=try OCPPhoneUpload(name:reason,size:8)
     try abandoned.beginBinary(owner)
     precondition(abandoned.cancelBinary(owner))
     precondition(!abandoned.cancelBinary(owner))
     precondition(!FileManager.default.fileExists(atPath:abandoned.folder.path))
 }
 let gap=try OCPPhoneUpload(name:"gap",size:4194305)
 try gap.beginBinary(owner)
 let tail=Data([9]),head=Data(repeating:3,count:4194304)
 precondition(gap.acceptBinary(owner,offset:4194304,payload:tail,sha256:Data(SHA256.hash(data:tail)))=="ack")
 precondition(gap.binaryContiguous==0)
 precondition(!gap.endBinary(owner))
 precondition(gap.acceptBinary(owner,offset:0,payload:head,sha256:Data(SHA256.hash(data:head)))=="ack")
 precondition(gap.binaryContiguous==4194305)
 precondition(gap.endBinary(owner))
 // Disconnect with committed contiguous bytes; preserve the file and reopen under a new owner.
 let resume=try OCPPhoneUpload(name:"resume",size:4194305)
 try resume.beginBinary(owner)
 precondition(resume.acceptBinary(owner,offset:0,payload:head,sha256:Data(SHA256.hash(data:head)))=="ack")
 precondition(resume.suspendBinary(owner))
 precondition(resume.binaryResumeOffset==4194304 && resume.binaryNeedsVerification)
 precondition(resume.binaryOwner==nil)
 do {try resume.finish();fatalError("unverified upload published")} catch {}
 try resume.beginBinary(other)
 precondition(resume.binaryResumeOffset==nil && resume.received==4194304)
 precondition(resume.acceptBinary(owner,offset:4194304,payload:tail,sha256:Data(SHA256.hash(data:tail)))=="invalid_session")
 precondition(resume.acceptBinary(other,offset:4194304,payload:tail,sha256:Data(SHA256.hash(data:tail)))=="ack")
 precondition(resume.endBinary(other));try resume.finish()
 let resumedData=try Data(contentsOf:resume.file)
 precondition(resumedData==head+tail)
 print("PASS: idle binary receiver reconnect retains committed offset and rejects old owner")


 // The continuous receiver accepts several out-of-order segments while the
 // bounded hash/disk pipeline is still draining. Completion is the write ACK.
 let pipeline=try OCPPhoneUpload(name:"pipeline",size:Int64(3*4194304))
 try pipeline.beginBinary(owner)
 let p0=Data(repeating:0x10,count:4194304),p1=Data(repeating:0x20,count:4194304),p2=Data(repeating:0x30,count:4194304)
 var results:[Int:String]=[:]
 for (index,payload) in [(2,p2),(0,p0),(1,p1)] {
     let accepted=pipeline.acceptBinaryAsync(owner,offset:Int64(index*4194304),payload:payload,sha256:Data(SHA256.hash(data:payload))){results[index]=$0}
     precondition(accepted)
 }
 precondition(!pipeline.binaryCanAccept(owner,bytes:Int(pipeline.binaryBufferedLimit)))
 let deadline2=Date().addingTimeInterval(10)
 while results.count<3 && Date()<deadline2 {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(results[0]=="ack" && results[1]=="ack" && results[2]=="ack")
 precondition(pipeline.received==Int64(3*4194304) && pipeline.binaryContiguous==Int64(3*4194304))
 let pipelineBytes=try Data(contentsOf:pipeline.file)
 precondition(pipelineBytes==p0+p1+p2)
 var wholeResult:Bool?
 let expectedWhole=Data(SHA256.hash(data:p0+p1+p2)).map{String(format:"%02x",$0)}.joined()
 pipeline.verifyWholeFileAsync(expectedWhole){wholeResult=$0}
 let wholeDeadline=Date().addingTimeInterval(5)
 while wholeResult==nil && Date()<wholeDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(wholeResult==true)
 precondition(pipeline.endBinary(owner))
 try pipeline.finish()
 let report=pipeline.transferReport()
 let peak=report["peakBufferedBytes"] as? Int64 ?? Int64.max
 let limit=report["bufferLimitBytes"] as? Int64 ?? 0
 precondition(peak<=limit)

 let badPipeline=try OCPPhoneUpload(name:"bad-pipeline",size:4194304)
 try badPipeline.beginBinary(owner)
 let badPayload=Data(repeating:0x44,count:4194304)
 var badResult:String?
 precondition(badPipeline.acceptBinaryAsync(owner,offset:0,payload:badPayload,sha256:Data(repeating:0,count:32)){badResult=$0})
 let badDeadline=Date().addingTimeInterval(5)
 while badResult==nil && Date()<badDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(badResult=="invalid_checksum" && badPipeline.received==0)
 precondition(badPipeline.cancelBinary(owner))
 let parallelHTTP=try OCPPhoneUpload(name:"parallel-http",size:4194304,ownerDeviceID:"device-a")
 parallelHTTP.parallel=true
 let parallelPayload=Data(repeating:0x55,count:4194304),parallelHash=Data(SHA256.hash(data:parallelPayload))
 var firstHTTP:Int?,secondHTTP:Int?
 parallelHTTP.appendSegment(parallelPayload,offset:0,hash:parallelHash.map{String(format:"%02x",$0)}.joined()){firstHTTP=$0}
 parallelHTTP.appendSegment(parallelPayload,offset:0,hash:parallelHash.map{String(format:"%02x",$0)}.joined()){secondHTTP=$0}
 let parallelDeadline=Date().addingTimeInterval(10)
 while (firstHTTP==nil || secondHTTP==nil) && Date()<parallelDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(firstHTTP==200 && secondHTTP==200 && parallelHTTP.received==4194304)
 var httpVerified:Bool?
 parallelHTTP.verifyWholeFileAsync(parallelHash.map{String(format:"%02x",$0)}.joined()){httpVerified=$0}
 let httpVerifyDeadline=Date().addingTimeInterval(10)
 while httpVerified==nil && Date()<httpVerifyDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(httpVerified==true)
 let httpReport=parallelHTTP.transferReport(activeConnectionCount:0)
 precondition((httpReport["writtenBytes"] as? Int64)==4194304 && (httpReport["diskWriteBytes"] as? Int64)==4194304)
 try parallelHTTP.finish()
 let streamed=try OCPPhoneUpload(name:"stream-metrics",size:8)
 streamed.markStreaming()
 streamed.streamOwner=owner
 var streamDone=false
 streamed.appendStream(bytes){error in precondition(error==nil);streamDone=true}
 let streamDeadline=Date().addingTimeInterval(10)
 while !streamDone && Date()<streamDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(streamDone)
 let streamReport=streamed.transferReport(activeConnectionCount:streamed.activePayloadConnectionCount([owner,UUID()]))
 precondition((streamReport["receivedBytes"] as? Int64)==8 && (streamReport["writtenBytes"] as? Int64)==8)
 precondition((streamReport["checksumBytes"] as? Int64)==8 && (streamReport["diskWriteBytes"] as? Int64)==8)
 precondition((streamReport["activeTCPConnections"] as? Int)==1 && (streamReport["totalTCPConnections"] as? Int)==1)
 try streamed.finish()
 let reordered=try OCPPhoneUpload(name:"out-of-order-http",size:8388608)
 reordered.parallel=true
 var high:Int?,low:Int?
 let otherPayload=Data(repeating:0x44,count:4194304)
 let otherHash=SHA256.hash(data:otherPayload).map{String(format:"%02x",$0)}.joined()
 reordered.appendSegment(otherPayload,offset:4194304,hash:otherHash){high=$0}
 let highDeadline=Date().addingTimeInterval(10)
 while high==nil && Date()<highDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(high==200)
 precondition((reordered.transferReport()["bufferedBytes"] as? Int64)==0)
 reordered.appendSegment(parallelPayload,offset:0,hash:parallelHash.map{String(format:"%02x",$0)}.joined()){low=$0}
 let lowDeadline=Date().addingTimeInterval(10)
 while low==nil && Date()<lowDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(low==200)
 var reorderedVerified:Bool?
 let reorderedHash=SHA256.hash(data:parallelPayload+otherPayload).map{String(format:"%02x",$0)}.joined()
 reordered.verifyWholeFileAsync(reorderedHash){reorderedVerified=$0}
 let reorderedDeadline=Date().addingTimeInterval(10)
 while reorderedVerified==nil && Date()<reorderedDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
 precondition(reorderedVerified==true)
 try reordered.finish()
 print("PASS: real Swift out-of-order HTTP positional writes, bounded payload memory, streamed SHA and disk counters")
 precondition(parallelHTTP.cancelBinary())
 precondition(!FileManager.default.fileExists(atPath:parallelHTTP.folder.path))
 let identity=try OCPPhoneUpload(name:"identity",size:8,ownerDeviceID:"device-a")
 precondition(identity.belongsToDevice("device-a") && !identity.belongsToDevice("device-b") && !identity.belongsToDevice(nil))
 precondition(identity.safeForReplacement)
 identity.abandonForReplacement()
 precondition(!FileManager.default.fileExists(atPath:identity.folder.path))
 print("PASS: continuous receiver pipeline, bounded memory, backpressure, out-of-order writes and checksum ACK ordering")
 print("PASS: receiver cancellation, stale ACK suppression and temporary cleanup")
 `;
 const file=path.join(dir,'main.swift');fs.writeFileSync(file,swift);
 cp.execFileSync('swift',[file],{stdio:'inherit'});
 } finally {fs.rmSync(dir,{recursive:true,force:true});}
 }


 // Execute the browser binary frame builder with real SHA-256 and Blob slices.
 (async()=>{
 const start=script.indexOf('async function binarySegmentFrame('),end=script.indexOf('async function binaryUpload(',start);
 assert(start>=0&&end>start);
 const build=vm.runInNewContext(script.slice(start,end)+';binarySegmentFrame',{Blob,Uint8Array,DataView,segmentSHA256:async data=>crypto.createHash('sha256').update(Buffer.from(data)).digest('hex')});
 const bytes=Buffer.from([1,2,3,4]),offset=4294967296+17;
 const file={slice:(a,b)=>{assert.equal(a,offset);assert.equal(b,offset+4);return new Blob([bytes])}};
 const frame=Buffer.from(await (await build(file,offset,offset+4)).arrayBuffer());
 assert.equal(frame.length,48);assert.equal(frame.readBigUInt64BE(0),BigInt(offset));assert.equal(frame.readUInt32BE(8),4);
 assert.deepEqual(frame.subarray(12,44),crypto.createHash('sha256').update(bytes).digest());assert.deepEqual(frame.subarray(44),bytes);
 const large=new Blob([Buffer.alloc(4194304,7)]);assert.equal((await build(large,0,large.size)).size,4194348); const eight=new Blob([Buffer.alloc(8388608,3)]);assert.equal((await build(eight,0,eight.size,null,8388608)).size,8388652);
 const hashCode=script.slice(script.indexOf('class IncrementalSHA256'),script.indexOf('class BinaryWindow'));
 const Incremental=vm.runInNewContext(hashCode+';IncrementalSHA256');
 for(const value of [Buffer.alloc(0),Buffer.from('abc'),crypto.randomBytes(5*1024*1024+17)]){
   const inc=new Incremental();for(let offset=0;offset<value.length;offset+=7777)inc.update(value.subarray(offset,Math.min(value.length,offset+7777)));
   assert.equal(inc.digest(),crypto.createHash('sha256').update(value).digest('hex'));
 }
 console.log('PASS: incremental whole-file SHA-256 without whole-file buffering');
 })().catch(e=>{console.error(e);process.exitCode=1});


 // Exercise the production window accounting with out-of-order and duplicate ACKs.
 {
 const start=script.indexOf('class BinaryWindow {'),end=script.indexOf('async function binaryUpload(',start);
 const Window=vm.runInNewContext(script.slice(start,end)+';BinaryWindow');
 for(const mib of [8,16,32,64,128,256]){
  const limit=mib*1048576,w=new Window(5*1024**3,limit),items=[];
  for(let item;(item=w.reserve());){item.sent=true;items.push(item)}
  assert.equal(w.bytes,limit);assert(items.length>=2);assert.equal(w.reserve(),null);
  const last=items.pop();assert(w.ack(last.offset,last.length));assert.equal(w.bytes,limit-last.length);
  assert.equal(w.ack(last.offset,last.length),null);assert.equal(w.bytes,limit-last.length);
  assert(w.reserve());assert.equal(w.bytes,limit);
  assert.throws(()=>w.ack(w.cursor,4194304));
  for(const item of items)w.ack(item.offset,item.length);
  assert.equal(w.bytes,4194304);
 }
 console.log('PASS: sliding window limits, out-of-order ACK and duplicate accounting');
 }

 // Production cumulative ACK accounting: gaps, stale ACKs, atomic rejection and full window release.
 {
 const start=script.indexOf('class BinaryWindow {'),end=script.indexOf('async function binaryUpload(',start);
 const W=vm.runInNewContext(script.slice(start,end)+';BinaryWindow');
 const m=4194304,w=new W(4*m+7,2*m);
 const a=w.reserve(),b=w.reserve();a.sent=true;
 assert.throws(()=>w.cumulative(2*m));assert.equal(w.bytes,2*m);assert.equal(w.acked,0);
 b.sent=true;assert.equal(w.cumulative(2*m).length,2);assert.equal(w.bytes,0);
 assert.equal(w.cumulative(m).length,0);assert.equal(w.cumulative(2*m).length,0);
 assert.throws(()=>w.cumulative(2*m+1));assert.throws(()=>w.cumulative(4*m));
 w.reserve().sent=true;w.reserve().sent=true;assert.equal(w.cumulative(4*m).length,2);
 w.reserve().sent=true;assert.equal(w.cumulative(4*m+7).length,1);assert.equal(w.bytes,0);assert.equal(w.acked,w.size);
 }

 // Exercise the unmocked binary sender through its real wire protocol against a deterministic receiver.
 (async()=>{
  const start=script.indexOf('async function binarySegmentFrame('),end=script.indexOf('function selectTransferTransport(',start);
  const data=crypto.randomBytes(17*1048576+123),file=new Blob([data]),chunk=8388608,session='12345678-1234-1234-1234-123456789012';
  let received=0,frames=0,finished=false;const receivedChunks=[];
  class Socket {
   constructor(url,protocols){assert.equal(url.pathname,'/upload-ws/'+session);assert.equal(protocols.join(','),'ocp-file-v3,test-token');this.protocol='ocp-file-v3';this.bufferedAmount=0;this.chain=Promise.resolve();setTimeout(()=>this.onopen?.(),0)}
   send(frame){this.chain=this.chain.then(async()=>{
    if(typeof frame==='string'){assert.equal(frame,'finish:'+crypto.createHash('sha256').update(data).digest('hex'));assert.equal(received,data.length);assert(Buffer.concat(receivedChunks).equals(data));finished=true;this.onmessage({data:'complete:'+session+':'+received});return}
    const raw=Buffer.from(await frame.arrayBuffer()),offset=Number(raw.readBigUInt64BE(0)),length=raw.readUInt32BE(8),payload=raw.subarray(44);
    assert.equal(offset,received);assert.equal(length,Math.min(chunk,data.length-offset));assert.equal(payload.length,length);assert(raw.subarray(12,44).equals(crypto.createHash('sha256').update(payload).digest()));
    receivedChunks.push(payload);received+=length;frames++;this.onmessage({data:'cack:'+session+':'+received})
   }).catch(e=>{console.error(e);process.exitCode=1;this.onerror()})}
   close(){}
  }
  const metrics={},updates=[];
  const context={Blob,Uint8Array,Uint32Array,DataView,URL,URLSearchParams,location:{href:'http://192.168.1.1/',search:''},key:'test-token',WebSocket:Socket,navigator:{deviceMemory:8},performance,setTimeout,clearTimeout,setInterval,clearInterval,checkUploadCancelled(){},internetUploadProfile:()=>false,segmentSHA256:async data=>crypto.createHash('sha256').update(Buffer.from(data)).digest('hex')};
  const upload=vm.runInNewContext(script.slice(start,end)+';binaryUpload',context);
  const hash=await upload(file,session,n=>updates.push(n),metrics,chunk);
  assert(finished);assert.equal(frames,3);assert.equal(updates.at(-1),data.length);assert.equal(hash,crypto.createHash('sha256').update(data).digest('hex'));assert.equal(metrics.inFlightBytes,0);assert(metrics.peakInFlightBytes<=metrics.maxWindowBytes);
  console.log('PASS: actual JS binary sender with 8 MiB frames, CACK, whole-file SHA-256 and bounded window against mock receiver');
 })().catch(e=>{console.error(e);process.exitCode=1});

 // Exercise four real sender sockets sharing one cumulative session ACK stream.
 (async()=>{
  const start=script.indexOf('async function binarySegmentFrame('),end=script.indexOf('function selectTransferTransport(',start);
  const multiData=crypto.randomBytes(17*1048576+123),multiFile=new Blob([multiData]),multiChunk=8388608,multiSession='12345678-1234-1234-1234-123456789012';
  let received=0,frames=0,finished=false;const chunks=new Map(),sockets=[];
  const cumulative=()=>{let cursor=0;while(chunks.has(cursor))cursor+=chunks.get(cursor).length;return cursor};
  class MultiSocket {
   constructor(url,protocols){assert.equal(url.pathname,'/upload-ws/'+multiSession);assert.equal(protocols.join(','),'ocp-file-v3,test-token');this.protocol='ocp-file-v3';this.readyState=1;this.bufferedAmount=0;sockets.push(this);setTimeout(()=>this.onopen?.(),0)}
   send(frame){
    if(typeof frame==='string'){setTimeout(()=>{assert.equal(frame,'finish:'+crypto.createHash('sha256').update(multiData).digest('hex'));assert.equal(cumulative(),multiData.length);finished=true;for(const socket of sockets)socket.onmessage?.({data:'complete:'+multiSession+':'+received})},0);return}
    frame.arrayBuffer().then(raw=>{const bytes=Buffer.from(raw),offset=Number(bytes.readBigUInt64BE(0)),payload=bytes.subarray(44);setTimeout(()=>{chunks.set(offset,payload);received=cumulative();frames++;for(const socket of sockets)socket.onmessage?.({data:'cack:'+multiSession+':'+received})},offset===0?12:1)})
   }
   close(){this.readyState=3}
  }
  const context={Blob,Uint8Array,Uint32Array,DataView,URL,URLSearchParams,location:{href:'http://192.168.1.1/',search:'?wssockets=4'},key:'test-token',WebSocket:MultiSocket,navigator:{deviceMemory:8,hardwareConcurrency:16},performance,setTimeout,clearTimeout,setInterval,clearInterval,checkUploadCancelled(){},internetUploadProfile:()=>false,segmentSHA256:async value=>crypto.createHash('sha256').update(Buffer.from(value)).digest('hex')};
  const upload=vm.runInNewContext(script.slice(start,end)+';binaryUpload',context),metrics={};
  const hash=await upload(multiFile,multiSession,()=>{},metrics,multiChunk);
  assert(finished);assert.equal(frames,3);assert.equal(metrics.sockets,4);assert.equal(hash,crypto.createHash('sha256').update(multiData).digest('hex'));assert.equal(metrics.inFlightBytes,0);
  console.log('PASS: four concurrent WebSockets share one out-of-order session and cumulative ACK');
 })().catch(e=>{console.error(e);process.exitCode=1});

(async()=>{
 const fn=script.slice(script.indexOf('async function reconnectBinaryUpload('),script.indexOf('function adaptiveBinaryWindowBytes('));
 let offsets=[],calls=0;const chunk=4194304,id='12345678-1234-1234-1234-123456789012',file={size:3*chunk},metrics={};
 const context={binaryUpload:async(_f,_id,_p,_m,_chunk,offset)=>{offsets.push(offset);if(offset===0)throw Error('Binary WebSocket disconnected');return 'verified-hash'},request:async(path)=>{assert.equal(path,'/upload/'+id+'/resume');calls++;return {text:async()=>String(chunk)}},uploadAck:Number,checkUploadCancelled(){},setTimeout,clearTimeout};
 const retry=vm.runInNewContext(fn+';reconnectBinaryUpload',context);
 assert.equal(await retry(file,id,()=>{},metrics,chunk,true),'verified-hash');assert.deepEqual(offsets,[0,chunk]);assert.equal(calls,1);assert.equal(metrics.resumedBytes,chunk);assert.equal(metrics.reconnects,1);
 context.request=async()=>({text:async()=>String(chunk+1)});offsets=[];await assert.rejects(()=>retry(file,id,()=>{},{},chunk,true),/disconnected/);assert.deepEqual(offsets,[0]);
 console.log('PASS: binary reconnect resumes at trusted aligned receiver offset; invalid offsets rejected');
})().catch(e=>{console.error(e);process.exitCode=1});

{
 const os=require('os'),path=require('path'),cp=require('child_process');
 const a=source.indexOf('static func webSocketHeaderTokens('),b=source.indexOf('private func binarySocket(',a);
 assert(a>=0&&b>a);
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'ocp-ws-protocol-'));
 try{
 const swift='import Foundation\nimport CryptoKit\nstruct Parser {\n'+source.slice(a,b)+'}\n'+`
 precondition(Parser.validWebSocketProtocols("ocp-file-v3,abc",protocolName:"ocp-file-v3",token:"abc"))
 precondition(Parser.validWebSocketProtocols("ocp-file-v3, abc",protocolName:"ocp-file-v3",token:"abc"))
 precondition(!Parser.validWebSocketProtocols("ocp-file-v3,wrong",protocolName:"ocp-file-v3",token:"abc"))
 precondition(Parser.validWebSocketProtocols(" extra, ocp-file-v3, abc",protocolName:"ocp-file-v3",token:"abc"))
 precondition(!Parser.validWebSocketProtocols("ocp-file-v3,extra",protocolName:"ocp-file-v3",token:"abc"))
 let h:[String:String] = ["host":"[::1]:8787","upgrade":" WebSocket ","connection":"keep-alive, Upgrade","sec-websocket-version":"13","sec-websocket-key":"dGhlIHNhbXBsZSBub25jZQ=="]
 precondition(Parser.webSocketKey(h,httpVersion:"HTTP/1.1") == "dGhlIHNhbXBsZSBub25jZQ==")
 precondition(Parser.webSocketOrigin("http://[::1]:8787",sessionAddress:"http://[::1]:8787/#abc"))
 precondition(!Parser.webSocketOrigin("http://evil.invalid",sessionAddress:"http://[::1]:8787/#abc"))
 print("PASS: WebSocket subprotocol whitespace compatibility and strict token matching")
 `;
 const file=path.join(dir,'main.swift');fs.writeFileSync(file,swift);cp.execFileSync('swift',[file],{stdio:'inherit'});
 }finally{fs.rmSync(dir,{recursive:true,force:true})}
}

(async()=>{
 const start=script.indexOf('const startTransport=async()=>{');
 const end=script.indexOf('\n  upload=await startTransport();',start);
 assert(start>=0&&end>start);
 const run=vm.runInNewContext('(async(request,options,preparedBinary)=>{let upload,binaryExperimental=true,parallel=false,fallbackReason="",transportHealth={binaryFailure:"",parallelFailure:""};const parallelFallback=true;const checkUploadCancelled=()=>{};const recoverableTransportError=e=>e&&e.http===409;'+script.slice(start,end)+';upload=await startTransport();return {upload,parallel,binaryExperimental}})');
 let calls=0,closed=0;
 const options={headers:{"X-OCP-WebSocket":"expired","X-OCP-Segment-Bytes":"8388608","X-OCP-Verify-Whole":"1",Authorization:"Bearer test"}};
 const result=await run(async(path,opts)=>{assert.equal(path,"/upload/start");if(++calls===1)throw Object.assign(Error("not ready"),{http:409,code:"ws_not_ready"});assert.equal(opts.headers["X-OCP-WebSocket"],undefined);assert.equal(opts.headers["X-OCP-Segment-Bytes"],undefined);assert.equal(opts.headers["X-OCP-Parallel"],"2");assert.equal(opts.headers.Authorization,"Bearer test");assert.equal(opts.headers["X-OCP-Verify-Whole"],"1");return {text:async()=>"new-session"}},options,{ws:{close(){closed++}}});
 assert.equal(calls,2);assert.equal(closed,1);assert.equal(result.parallel,true);assert.equal(result.binaryExperimental,false);
 assert(script.includes('// Restart with the original negotiated HTTP protocol and its fixed segment size.\n    delete options.headers["X-OCP-WebSocket"];'));
 console.log("PASS: expired WebSocket ticket falls back to authenticated HTTP Parallel");
})().catch(e=>{console.error(e);process.exitCode=1});

// Regression guards for the Build-135 ownership/fallback fixes.  These are
// source-level assertions in addition to the browser harness so a future edit
// cannot silently restore an unscoped restart or start Legacy with Parallel
// headers still attached.
{
 assert(source.includes('headers["x-ocp-restart-session"]'));
 assert(source.includes('pending.belongsToDevice(requestDeviceID)'));
 assert(source.includes('transportHealth.binaryFailure="";transportHealth.parallelFailure="";'));
 assert(!source.includes('Date().timeIntervalSince(pending.lastActivity)>300 || headers["x-ocp-restart"]=="1"{upload=nil}'));
 const parallelFallback='delete options.headers["X-OCP-Parallel"];delete options.headers["X-OCP-Segment-Bytes"];parallel=false;upload=await startTransport()';
 assert(source.includes(parallelFallback));
 assert(source.includes('if(typeof deviceID==="string")url.searchParams.set("device",deviceID)'));
 const recover=vm.runInNewContext(script.slice(script.indexOf('function recoverableTransportError('),script.indexOf('async function reconnectBinaryUpload('))+';recoverableTransportError');
 assert.equal(recover({http:409,code:'ws_not_ready'}),true);
 assert.equal(recover({http:409,code:'restart_mismatch'}),false);
 assert.equal(recover({http:422,code:'invalid_checksum'}),false);
 assert.equal(recover({http:503,code:'network'}),true);
 console.log('PASS: scoped restart, device-bound WebSocket ownership and HTTP Parallel→Legacy fallback guards');
}
