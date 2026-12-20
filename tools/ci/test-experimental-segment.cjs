const fs=require('node:fs'),assert=require('node:assert/strict'),crypto=require('node:crypto'),vm=require('node:vm');
const src=fs.readFileSync('clipboard-lab/PhoneManager.swift','utf8');
const fn=src.split('async function segmentSHA256(data){')[1].split('async function uploadFiles(prepare)')[0];
const ctx=vm.createContext({Uint8Array,Uint32Array,Math,Array});
vm.runInContext('async function segmentSHA256(data){'+fn,ctx);
(async()=>{for(const n of [0,1,55,56,63,64,65,1024,4194304]){const data=crypto.randomBytes(n);assert.equal(await ctx.segmentSHA256(data),crypto.createHash('sha256').update(data).digest('hex'));}console.log('PASS LAN SHA256 fallback vectors')})().catch(e=>{console.error(e);process.exitCode=1});
