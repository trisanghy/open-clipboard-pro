const fs=require('node:fs'),assert=require('node:assert/strict');
const src=fs.readFileSync('clipboard-lab/PhoneManager.swift','utf8');
const page=src.split('static let page = #"""')[1].split('"""#')[0];
const script=page.split('<script>')[1].split('</script>')[0];
assert(!/workerSHA256|segmentSHA256|hashWaiters|WebAssembly|X-OCP-SHA256/.test(script),'Upload JS must not contain SHA-256 or WASM hash code');
assert(!/func write\(_ data:Data,offset:Int64,sha256:Data\)/.test(src),'Upload writer must not contain SHA-256 segment write path');
assert(src.includes('private func committedBytesMatch(_ data:Data,offset:Int64)->Bool'),'Receiver must verify retry byte equality directly');
assert(src.includes('const laneSteps=[8];'),'HTTP Parallel must stay capped at 8 lanes');
console.log('PASS hash-free HTTP Parallel 8 segment contract');
