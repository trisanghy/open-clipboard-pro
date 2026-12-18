package app.funput.funput.ocp;

import java.io.*;
import java.nio.*;
import java.security.KeyPair;
import java.util.*;

/** JVM-only regression gate: independent OCP1 known answer, framing, crypto, limits. */
public final class OcpWireChecks {
    private static void check(boolean value){if(!value)throw new AssertionError();}
    private static void reject(Throwing f)throws Exception {try{f.run();}catch(Exception expected){return;}throw new AssertionError("accepted invalid input");}
    private interface Throwing {void run()throws Exception;}
    public static void main(String[] args)throws Exception {
        byte[] key=new byte[32];for(int i=0;i<32;i++)key[i]=(byte)i;
        byte[] vector=HexFormat.of().parseHex("4f435031000102030405060708090a0b1302bf1b7afbac1bea41b78be7e9116d44c8f3341e873cb592c91a32ea31165bb8aedb02");
        byte[] text="Tiếng Việt".getBytes(java.nio.charset.StandardCharsets.UTF_16LE);
        check(OcpWire.eq(OcpWire.open(key,vector,1024),text));
        check(OcpWire.eq(OcpWire.open(key,OcpWire.seal(key,text),1024),text));
        vector[vector.length-1]^=1;reject(()->OcpWire.open(key,vector,1024));
        reject(()->OcpWire.open(new byte[32],OcpWire.seal(key,text),1024));
        KeyPair a=OcpWire.keyPair(),b=OcpWire.keyPair();
        byte[] sa=OcpWire.shared(a,OcpWire.publicKey(b)),sb=OcpWire.shared(b,OcpWire.publicKey(a));
        check(OcpWire.eq(sa,sb)); reject(()->OcpWire.shared(a,new byte[65]));
        byte[] h=OcpWire.hash(OcpWire.cat(OcpWire.publicKey(a),OcpWire.publicKey(b)));
        check(!OcpWire.eq(OcpWire.derive(sa,h,"host-to-client"),OcpWire.derive(sb,h,"client-to-host")));
        check(!OcpWire.eq(OcpWire.commitment(h,true),OcpWire.commitment(h,false)));
        check(OcpWire.pin(OcpWire.derive(sa,h,"sas")).matches("[0-9]{6}"));
        byte[] encoded=OcpWire.encodeText("Tiếng Việt 🌿");
        check(OcpWire.decodeTexts(encoded,OcpWire.MIB).equals(List.of("Tiếng Việt 🌿")));
        reject(()->OcpWire.decodeTexts(new byte[]{(byte)255,0,0,0},1024));
        reject(()->OcpWire.encodeText("bad\0text"));
        byte[] frame=OcpWire.seq('H',1,encoded);
        check(OcpWire.eq(OcpWire.body(frame,'H',1),encoded));
        reject(()->OcpWire.body(frame,'H',2));reject(()->OcpWire.body(frame,'C',1));
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        OcpWire.send(new DataOutputStream(bytes),key,frame);
        check(OcpWire.eq(OcpWire.receive(new DataInputStream(new ByteArrayInputStream(bytes.toByteArray())),key,1024),frame));
        reject(()->OcpWire.receive(new DataInputStream(new ByteArrayInputStream(new byte[]{127,127,127,127})),key,1024));
        check(OcpWire.proofCap(OcpWire.proof("host-proof-v3",20*OcpWire.MIB),"host-proof-v3")==20*OcpWire.MIB);
        reject(()->OcpWire.proofCap(OcpWire.proof("host-proof-v3",1),"host-proof-v3"));
        check(OcpWire.decodeMedia(OcpWire.encodeMedia(new OcpWire.Media("ảnh.txt",text,false))).get(0).name.equals("ảnh.txt"));
        for(String bad:new String[]{"../x","..","a/b","a\\b","CON.txt","COM1","file.","x:ads"})
            check(!OcpWire.validName(bad));
        reject(()->OcpWire.encodeMedia(new OcpWire.Media("../x",text,false)));
        reject(()->OcpWire.privateIp("8.8.8.8")); reject(()->OcpWire.privateIp("example.com"));
        check(OcpWire.privateIp("192.168.1.2").getHostAddress().equals("192.168.1.2"));
        OcpLanClient queue=new OcpLanClient();
        for(int i=0;i<16;i++)check(queue.offer(encoded));check(!queue.offer(encoded));queue.close();check(!queue.offer(encoded));
        System.out.println("OCP wire checks passed: OCP1 known answer, GCM tamper, ECDH, text/media, sequence, limits, queue");
    }
}
