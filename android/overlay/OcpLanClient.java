package app.funput.funput.ocp;

import java.io.*;
import java.net.*;
import java.security.KeyPair;
import java.util.*;

/** Foreground, client-side implementation of the desktop's pairing and live v3 wire. */
public final class OcpLanClient implements Closeable {
    public interface PinPrompt { String readPin(int attemptsLeft,long deadlineMillis) throws Exception; }
    public interface Receiver { boolean accept(byte[] packet) throws Exception; }
    public interface Status { void update(String value); }
    public static final class Pairing {
        public final byte[] trust, favorites;
        Pairing(byte[] t,byte[] f){trust=t;favorites=f;}
    }
    private volatile boolean closed;
    private volatile Socket active;
    private final ArrayDeque<byte[]> outgoing=new ArrayDeque<>();
    private final LinkedHashSet<String> seen=new LinkedHashSet<>();
    private int queuedBytes;
    public synchronized boolean offer(byte[] packet){
        if(closed||packet.length==0||packet.length>5*OcpWire.MIB+65536||outgoing.size()>=16||
            queuedBytes+packet.length+16>20*OcpWire.MIB)return false;
        byte[] event=OcpWire.cat(OcpWire.random(16),packet);outgoing.add(event);queuedBytes+=event.length;return true;
    }
    private synchronized byte[] next(){byte[] p=outgoing.peek();return p==null?new byte[0]:p;}
    private synchronized void ack(byte[] p){if(outgoing.peek()==p){outgoing.remove();queuedBytes-=p.length;}}
    private boolean receiveEvent(byte[] event,Receiver receiver)throws Exception {
        if(event.length==0)return true;
        if(event.length<=16||event.length>OcpWire.WIRE+16)return false;
        String id=Base64.getEncoder().encodeToString(Arrays.copyOf(event,16));
        synchronized(this){if(seen.contains(id))return true;}
        if(closed||!receiver.accept(Arrays.copyOfRange(event,16,event.length)))return false;
        synchronized(this){if(closed)return false;seen.add(id);if(seen.size()>256)seen.remove(seen.iterator().next());}return true;
    }
    private Socket connect(String ip,int port,int timeout)throws IOException {
        Socket s=new Socket();active=s;
        if(closed){s.close();throw new IOException("closed");}
        try{s.connect(new InetSocketAddress(OcpWire.privateIp(ip),port),5000);s.setSoTimeout(timeout);s.setTcpNoDelay(true);return s;}
        catch(IOException e){s.close();throw e;}
    }

    /** Authenticated LAN discovery compatible with the desktop live worker. */
    private String discover(byte[] trust) throws Exception {
        try (DatagramSocket udp=new DatagramSocket()) {
            udp.setBroadcast(true);
            udp.setSoTimeout(1200);
            byte[] nonce=OcpWire.random(32);
            byte[] message=OcpWire.cat(nonce,OcpWire.derive(trust,nonce,"discover-client-v2"));
            DatagramPacket request=new DatagramPacket(message,message.length,
                InetAddress.getByName("255.255.255.255"),43873);
            udp.send(request);
            long deadline=System.currentTimeMillis()+1200;
            byte[] answer=new byte[32];
            while(System.currentTimeMillis()<deadline&&!closed){
                DatagramPacket response=new DatagramPacket(answer,answer.length);
                try{udp.receive(response);}catch(SocketTimeoutException e){break;}
                if(response.getLength()!=32||!OcpWire.eq(Arrays.copyOf(answer,32),
                    OcpWire.derive(trust,nonce,"discover-host-v2")))continue;
                String candidate=response.getAddress().getHostAddress();
                try{OcpWire.privateIp(candidate);return candidate;}catch(IOException ignored){}
            }
        }
        return null;
    }
    public Pairing pair(String ip,PinPrompt prompt)throws Exception {
        final long end=System.currentTimeMillis()+120000;
        try(Socket s=connect(ip,43872,8000)){
            DataInputStream in=new DataInputStream(new BufferedInputStream(s.getInputStream()));
            DataOutputStream out=new DataOutputStream(new BufferedOutputStream(s.getOutputStream()));
            KeyPair kp=OcpWire.keyPair();byte[] own=OcpWire.cat(OcpWire.publicKey(kp),OcpWire.random(32));
            out.write(OcpWire.commitment(own,false));out.flush();byte[] commit=OcpWire.read(in,32);
            out.write(own);out.flush();byte[] host=OcpWire.read(in,97);
            if(!OcpWire.eq(commit,OcpWire.commitment(host,true)))throw new IOException("commitment");
            byte[] secret=OcpWire.shared(kp,Arrays.copyOf(host,65)), transcript=OcpWire.hash(OcpWire.cat(host,own));
            byte[] hk=OcpWire.derive(secret,transcript,"host-to-client"), ck=OcpWire.derive(secret,transcript,"client-to-host");
            byte[] trust=OcpWire.derive(secret,transcript,"persistent-trust-v2");
            String pin=OcpWire.pin(OcpWire.derive(secret,transcript,"sas"));Arrays.fill(secret,(byte)0);
            boolean ok=false;
            for(int attempts=3;attempts>0&&!closed&&System.currentTimeMillis()<end;attempts--){
                String entered=prompt.readPin(attempts,end);
                if(entered==null)break;
                if(pin.equals(entered)&&System.currentTimeMillis()<end){ok=true;break;}
            }
            if(!ok||closed)throw new IOException("PIN");
            s.setSoTimeout((int)Math.max(1,end-System.currentTimeMillis()));
            OcpWire.send(out,ck,OcpWire.ascii("C"));
            if(!OcpWire.eq(OcpWire.receive(in,hk,1),OcpWire.ascii("H")))throw new IOException("approval");
            byte[] p=OcpWire.receive(in,hk,4*OcpWire.MIB);
            if(p[0]!='S')throw new IOException("favorites");
            byte[] favorites=Arrays.copyOfRange(p,1,p.length);
            if(favorites.length>0)OcpWire.decodeTexts(favorites,4*OcpWire.MIB);
            // Android does not export existing favorites automatically.
            OcpWire.send(out,ck,OcpWire.ascii("R"));
            return new Pairing(trust,favorites);
        }finally{active=null;}
    }
    public void live(String ip,byte[] trust,Receiver receiver,Status status){
        if(trust.length!=32)return;
        while(!closed){
            status.update("Đang kết nối LAN…");
            String target=ip;
            try{
                try{OcpWire.privateIp(target);}
                catch(IOException invalid){target=null;}
                Socket socket=null;
                if(target!=null){try{socket=connect(target,43874,10000);}catch(IOException ignored){}}
                if(socket==null){
                    status.update("Đang tìm máy tính trong LAN…");
                    target=discover(trust);
                    if(target==null)throw new IOException("discovery");
                    socket=connect(target,43874,10000);
                }
                try(Socket s=socket){
                DataInputStream in=new DataInputStream(new BufferedInputStream(s.getInputStream()));
                DataOutputStream out=new DataOutputStream(new BufferedOutputStream(s.getOutputStream()));
                byte[] own=OcpWire.random(32);out.write(own);out.flush();byte[] host=OcpWire.read(in,32);
                byte[] nonce=OcpWire.hash(OcpWire.cat(host,own));
                byte[] hk=OcpWire.derive(trust,nonce,"live-v2-host"),ck=OcpWire.derive(trust,nonce,"live-v2-client");
                OcpWire.send(out,ck,OcpWire.proof("client-proof-v3",OcpWire.MEDIA));
                int cap=OcpWire.proofCap(OcpWire.receive(in,hk,128),"host-proof-v3");
                status.update("Đã kết nối mã hóa");
                for(long seq=1;!closed;seq++){
                    byte[] received=OcpWire.body(OcpWire.receive(in,hk,OcpWire.WIRE+32),'H',seq);
                    if(!receiveEvent(received,receiver))throw new IOException("receive");
                    byte[] sending=next();
                    if(sending.length>Math.min(cap,OcpWire.MEDIA)+65536+16)throw new IOException("cap");
                    OcpWire.send(out,ck,OcpWire.seq('C',seq,sending));
                    if(OcpWire.body(OcpWire.receive(in,hk,128),'A',seq).length!=0)throw new IOException("ACK");
                    ack(sending);
                    if(sending.length>0)status.update("Đã nhận ACK từ máy tính");
                }
                }
            }catch(Exception e){if(!closed)status.update("Mất kết nối · thử lại");}
            finally{active=null;}
            if(!closed)try{Thread.sleep(1200);}catch(InterruptedException e){Thread.currentThread().interrupt();break;}
        }
    }
    @Override public void close(){
        closed=true;Socket s=active;
        if(s!=null)try{s.close();}catch(IOException ignored){}
        synchronized(this){outgoing.clear();queuedBytes=0;seen.clear();}
    }
}
