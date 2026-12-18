package app.funput.funput.ocp;

import java.io.*;
import java.math.BigInteger;
import java.net.*;
import java.nio.*;
import java.nio.charset.*;
import java.security.*;
import java.security.interfaces.ECPublicKey;
import java.security.spec.*;
import java.util.*;
import javax.crypto.*;
import javax.crypto.spec.*;

/** Desktop OCP LAN v3 wire primitives. No Android or UI dependencies. */
public final class OcpWire {
    private OcpWire() {}
    public static final int MIB = 1024 * 1024;
    public static final int MEDIA = 20 * MIB;
    public static final int WIRE = MEDIA + 65536;
    private static final byte[] MAGIC = ascii("OCP1"), MEDIA_MAGIC = ascii("OCPM");
    private static final SecureRandom RANDOM = new SecureRandom();
    public static byte[] ascii(String s) { return s.getBytes(StandardCharsets.US_ASCII); }
    public static byte[] random(int n) { byte[] b = new byte[n]; RANDOM.nextBytes(b); return b; }
    public static byte[] cat(byte[]... values) {
        int size = 0; for (byte[] b : values) size = Math.addExact(size, b.length);
        byte[] result = new byte[size]; int pos = 0;
        for (byte[] b : values) { System.arraycopy(b, 0, result, pos, b.length); pos += b.length; }
        return result;
    }
    public static byte[] hash(byte[] b) throws GeneralSecurityException {
        return MessageDigest.getInstance("SHA-256").digest(b);
    }
    public static byte[] derive(byte[] secret, byte[] transcript, String label) throws GeneralSecurityException {
        return hash(cat(ascii("OCP-LAN-v1/"), ascii(label), secret, transcript));
    }
    public static byte[] commitment(byte[] reveal, boolean host) throws GeneralSecurityException {
        return hash(cat(ascii(host ? "OCP-LAN-v1/host" : "OCP-LAN-v1/client"), reveal));
    }
    public static boolean eq(byte[] a, byte[] b) { return MessageDigest.isEqual(a, b); }
    public static byte[] seal(byte[] key, byte[] plain) throws GeneralSecurityException {
        if (key.length != 32 || plain.length == 0 || plain.length > WIRE + 32) throw new GeneralSecurityException("length");
        byte[] nonce = random(12);
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE, new SecretKeySpec(key, "AES"), new GCMParameterSpec(128, nonce));
        c.updateAAD(MAGIC);
        return cat(MAGIC, nonce, c.doFinal(plain));
    }
    public static byte[] open(byte[] key, byte[] packet, int cap) throws GeneralSecurityException {
        if (key.length != 32 || packet.length <= 32 || packet.length > cap + 32 || !eq(Arrays.copyOf(packet,4),MAGIC))
            throw new GeneralSecurityException("frame");
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE, new SecretKeySpec(key,"AES"), new GCMParameterSpec(128,packet,4,12));
        c.updateAAD(MAGIC);
        return c.doFinal(packet,16,packet.length-16);
    }
    public static byte[] read(DataInputStream in, int n) throws IOException {
        if (n < 0 || n > WIRE + 64) throw new IOException("frame length");
        byte[] b = new byte[n]; in.readFully(b); return b;
    }
    public static void send(DataOutputStream out, byte[] key, byte[] p) throws Exception {
        byte[] box = seal(key,p); out.writeInt(box.length); out.write(box); out.flush();
    }
    public static byte[] receive(DataInputStream in, byte[] key, int cap) throws Exception {
        int n = in.readInt(); if (n <= 32 || n > cap + 32) throw new IOException("frame length");
        return open(key,read(in,n),cap);
    }
    public static KeyPair keyPair() throws GeneralSecurityException {
        KeyPairGenerator g = KeyPairGenerator.getInstance("EC");
        g.initialize(new ECGenParameterSpec("secp256r1")); return g.generateKeyPair();
    }
    private static byte[] coordinate(BigInteger p) {
        byte[] b=p.toByteArray(), out=new byte[32];
        int n=Math.min(32,b.length); System.arraycopy(b,b.length-n,out,32-n,n); return out;
    }
    public static byte[] publicKey(KeyPair p) {
        ECPoint w=((ECPublicKey)p.getPublic()).getW();
        return cat(new byte[]{4}, coordinate(w.getAffineX()),coordinate(w.getAffineY()));
    }
    public static byte[] shared(KeyPair p, byte[] remote) throws GeneralSecurityException {
        if(remote.length!=65 || remote[0]!=4)throw new GeneralSecurityException("point");
        ECParameterSpec params=((ECPublicKey)p.getPublic()).getParams();
        BigInteger x=new BigInteger(1,Arrays.copyOfRange(remote,1,33)), y=new BigInteger(1,Arrays.copyOfRange(remote,33,65));
        BigInteger prime=((ECFieldFp)params.getCurve().getField()).getP();
        if(x.compareTo(prime)>=0 || y.compareTo(prime)>=0 ||
          !y.multiply(y).mod(prime).equals(x.multiply(x).multiply(x).add(params.getCurve().getA().multiply(x)).add(params.getCurve().getB()).mod(prime)))
            throw new GeneralSecurityException("invalid point");
        PublicKey pub=KeyFactory.getInstance("EC").generatePublic(new ECPublicKeySpec(new ECPoint(x,y),params));
        KeyAgreement k=KeyAgreement.getInstance("ECDH"); k.init(p.getPrivate()); k.doPhase(pub,true);
        byte[] secret=k.generateSecret(); if(secret.length!=32)throw new GeneralSecurityException("secret"); return secret;
    }
    public static String pin(byte[] sas) {
        long n=ByteBuffer.wrap(sas).getInt() & 0xffffffffL; return String.format(Locale.ROOT,"%06d",n%1000000);
    }
    public static InetAddress privateIp(String s) throws IOException {
        String[] parts=s.split("\\.",-1); if(parts.length!=4)throw new IOException("IPv4");
        byte[] b=new byte[4];
        for(int i=0;i<4;i++){if(!parts[i].matches("[0-9]{1,3}"))throw new IOException("IPv4"); int n=Integer.parseInt(parts[i]);if(n>255)throw new IOException("IPv4");b[i]=(byte)n;}
        int a=b[0]&255,c=b[1]&255;
        if(!(a==10 || a==172&&c>=16&&c<=31 || a==192&&c==168 || a==169&&c==254))
            throw new IOException("private IPv4 required");
        return InetAddress.getByAddress(b);
    }
    public static byte[] seq(int kind,long n,byte[] data) {
        return cat(ByteBuffer.allocate(9).put((byte)kind).putLong(n).array(),data);
    }
    public static byte[] body(byte[] frame,int kind,long n) throws IOException {
        if(frame.length<9 || !eq(Arrays.copyOf(frame,9),seq(kind,n,new byte[0])))throw new IOException("sequence");
        return Arrays.copyOfRange(frame,9,frame.length);
    }
    public static byte[] proof(String label,int cap){return cat(ascii(label),ByteBuffer.allocate(4).putInt(cap).array());}
    public static int proofCap(byte[] p,String label)throws IOException {
        byte[] prefix=ascii(label); if(p.length!=prefix.length+4 || !eq(Arrays.copyOf(p,prefix.length),prefix))throw new IOException("proof");
        int n=ByteBuffer.wrap(p,prefix.length,4).getInt(); if(n<MEDIA||n>1024*MIB)throw new IOException("cap");return n;
    }
    private static byte[] le(int n){return ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(n).array();}
    private static void part(ByteArrayOutputStream b,byte[] data)throws IOException {b.write(le(data.length));b.write(data);}
    private static byte[] part(ByteBuffer b,int cap)throws IOException {
        if(b.remaining()<4)throw new IOException("part");int n=b.getInt();if(n<0||n>cap||n>b.remaining())throw new IOException("part");
        byte[] p=new byte[n];b.get(p);return p;
    }
    private static String utf16(byte[] b)throws CharacterCodingException {
        if(b.length%2!=0)throw new CharacterCodingException();
        return StandardCharsets.UTF_16LE.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(b)).toString();
    }
    public static byte[] encodeText(String text)throws IOException {
        if(text.isEmpty()||text.indexOf(0)>=0)throw new IOException("text");
        byte[] b=text.getBytes(StandardCharsets.UTF_16LE);if(b.length>MIB-4)throw new IOException("text cap");return cat(le(b.length),b);
    }
    public static List<String> decodeTexts(byte[] data,int cap)throws IOException {
        if(data.length==0||data.length>cap)throw new IOException("text cap");
        ByteBuffer b=ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);List<String> list=new ArrayList<>();
        while(b.hasRemaining()){if(list.size()>=1000)throw new IOException("count");String s=utf16(part(b,cap));if(s.isEmpty()||s.indexOf(0)>=0)throw new IOException("text");list.add(s);}
        return list;
    }
    public static boolean isMedia(byte[] data){return data.length>5&&eq(Arrays.copyOf(data,4),MEDIA_MAGIC);}
    public static boolean validName(String n){
        if(n.isEmpty()||n.length()>120||n.equals(".")||n.equals("..")||n.endsWith(".")||n.endsWith(" "))return false;
        for(char c:n.toCharArray())if(Character.isISOControl(c)||"/\\:*?\"<>|".indexOf(c)>=0)return false;
        String base=n.split("\\.",-1)[0].toUpperCase(Locale.ROOT);
        return !base.matches("CON|PRN|AUX|NUL|CONIN\\$|CONOUT\\$|(?:COM|LPT)[1-9¹²³]");
    }
    public static boolean validPng(byte[] data){
        if(data.length<33||!eq(Arrays.copyOf(data,8),new byte[]{(byte)137,80,78,71,13,10,26,10})||
            !eq(Arrays.copyOfRange(data,12,16),ascii("IHDR")))return false;
        ByteBuffer b=ByteBuffer.wrap(data);int w=b.getInt(16),h=b.getInt(20);
        return w>0&&h>0&&w<=8192&&h<=8192&&(long)w*h<=16000000;
    }
    public static final class Media {
        public final String name;public final byte[] data;public final boolean png;
        public Media(String n,byte[] d,boolean p){name=n;data=d;png=p;}
    }
    public static byte[] encodeMedia(Media m)throws IOException {
        if(!validName(m.name)||m.data.length>5*MIB)throw new IOException("file cap/name");
        if(m.png){if(!validPng(m.data))throw new IOException("PNG");return cat(MEDIA_MAGIC,new byte[]{1},m.data);}
        ByteArrayOutputStream out=new ByteArrayOutputStream();out.write(MEDIA_MAGIC);out.write(2);
        part(out,m.name.getBytes(StandardCharsets.UTF_16LE));part(out,m.data);return out.toByteArray();
    }
    public static List<Media> decodeMedia(byte[] data)throws IOException {
        if(!isMedia(data)||data.length>WIRE)throw new IOException("media");
        if(data[4]==1){byte[] png=Arrays.copyOfRange(data,5,data.length);if(!validPng(png))throw new IOException("PNG");return Collections.singletonList(new Media("image.png",png,true));}
        if(data[4]!=2)throw new IOException("type");
        ByteBuffer b=ByteBuffer.wrap(data,5,data.length-5).slice().order(ByteOrder.LITTLE_ENDIAN);
        List<Media> list=new ArrayList<>();long total=0;
        while(b.hasRemaining()){
            if(list.size()>=32)throw new IOException("count");String name=utf16(part(b,240));
            if(!validName(name))throw new IOException("name");byte[] d=part(b,MEDIA);total+=d.length;
            if(total>MEDIA)throw new IOException("media cap");list.add(new Media(name,d,false));
        }
        if(list.isEmpty())throw new IOException("empty");return list;
    }
}
