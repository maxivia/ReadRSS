package com.maxivia.readrss.h3;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.*;
import java.util.concurrent.*;

public final class H3Provider extends ContentProvider {
    private static final int MAX = 8 * 1024 * 1024;
    private static final int MAX_URL = 8192;
    private Session session;
    @Override public boolean onCreate() { return true; }
    @Override public Cursor query(Uri u,String[] p,String s,String[] a,String sort){throw new UnsupportedOperationException();}
    @Override public String getType(Uri u){return null;}
    @Override public Uri insert(Uri u,ContentValues v){throw new UnsupportedOperationException();}
    @Override public int delete(Uri u,String s,String[] a){throw new UnsupportedOperationException();}
    @Override public int update(Uri u,ContentValues v,String s,String[] a){throw new UnsupportedOperationException();}
    private boolean authorized() {
        int uid=Binder.getCallingUid();
        String[] names=getContext().getPackageManager().getPackagesForUid(uid);
        if(names!=null)for(String n:names) if(n.equals("org.koreader.launcher")||n.equals("org.koreader.launcher.fdroid")) return true;
        return false;
    }
    @Override public synchronized Bundle call(String method,String arg,Bundle extras) {
        if(!authorized())throw new SecurityException("Caller not allowed");
        Bundle out=new Bundle();
        if("ping".equals(method)){out.putString("result","ready");return out;}
        if("session".equals(method)){
            try {
                String host=normalizedHost(arg);
                if(session!=null&&!session.closed&&!session.host.equals(host)){
                    if(session.pool.getActiveCount()>0){out.putString("result","busy");return out;}
                    session.close();
                }
                if(session==null||session.closed)session=new Session(host);
                session.lastUse=System.nanoTime();
                out.putInt("port",session.server.getLocalPort());
                out.putString("token",session.token);
                out.putString("result","ready");
            } catch(Exception e){out.putString("result","unavailable");}
            return out;
        }
        throw new IllegalArgumentException("Unsupported method");
    }
    private static final class Response {
        final int status;final byte[] body;final String cache,location;
        Response(int s,byte[] b,String c,String l){status=s;body=b;cache=c;location=l;}
    }
    private static String normalizedHost(String h) throws IOException {
        if(h==null||h.length()>253)throw new IOException("Invalid host");
        h=h.toLowerCase(Locale.ROOT);
        if(!h.matches("[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?")||!h.contains(".")||h.contains(".."))throw new IOException("Invalid host");
        return h;
    }
    private Response fetch(String address,String allowedHost) throws Exception {
        if(address==null||address.length()>MAX_URL)throw new IOException("Invalid URL");
        URI uri=new URI(address);
        if(!"https".equalsIgnoreCase(uri.getScheme())||uri.getHost()==null||uri.getUserInfo()!=null||uri.getFragment()!=null)throw new IOException("HTTPS URL required");
        if(!allowedHost.equals(normalizedHost(uri.getHost())))throw new IOException("Host not permitted");
        if(uri.getPort()!=-1&&uri.getPort()!=443)throw new IOException("Port not permitted");
        InetAddress[] addresses=InetAddress.getAllByName(uri.getHost());
        Arrays.sort(addresses,new Comparator<InetAddress>() {public int compare(InetAddress a,InetAddress b){return Boolean.compare(!(a instanceof Inet4Address),!(b instanceof Inet4Address));}});
        long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(20);
        for(InetAddress ip:addresses){
            if(ip.isAnyLocalAddress()||ip.isLoopbackAddress()||ip.isLinkLocalAddress()||ip.isSiteLocalAddress())continue;
            long remaining=TimeUnit.NANOSECONDS.toMillis(end-System.nanoTime());if(remaining<1000)break;
            Process p=null;
            try{
                String executable=new File(getContext().getApplicationInfo().nativeLibraryDir,"libreadrss_h3.so").getAbsolutePath();
                p=new ProcessBuilder(executable,"-ip",ip.getHostAddress()).redirectError(new File("/dev/null")).start();
                final Process proc=p;
                FutureTask<Response> reader=new FutureTask<Response>(new Callable<Response>(){public Response call() throws Exception {
                    try(BufferedInputStream in=new BufferedInputStream(proc.getInputStream())){
                        String head=readLine(in,4200);
                        if(head==null)throw new IOException("No response");
                        String[] fields=head.split(" ");
                        if(fields.length!=5||!fields[0].equals("READRSS-H3"))throw new IOException("Invalid response");
                        int status=Integer.parseInt(fields[1]);int len=Integer.parseInt(fields[2]);
                        if(status<100||status>599||len<0||len>MAX)throw new IOException("Invalid response");
                        byte[] body=new byte[len];readFully(in,body);
                        String cache=(fields[3].equals("HIT")||fields[3].equals("MISS"))?fields[3]:null;
                        String location=null;
                        if(!fields[4].equals("-")){String l=new String(android.util.Base64.decode(fields[4],android.util.Base64.URL_SAFE|android.util.Base64.NO_PADDING|android.util.Base64.NO_WRAP),StandardCharsets.UTF_8);if(l.length()<=2048&&l.matches("[\\x21-\\x7e]+"))location=l;}
                        return new Response(status,body,cache,location);
                    }
                }});
                new Thread(reader,"readrss-h3-response").start();
                try(OutputStream stdin=p.getOutputStream()){stdin.write((address+"\n").getBytes(StandardCharsets.UTF_8));}
                if(!p.waitFor(Math.min(remaining,16000),TimeUnit.MILLISECONDS))throw new IOException("Deadline");
                if(p.exitValue()!=0)throw new IOException("Transport failed");
                return reader.get(1,TimeUnit.SECONDS);
            } catch(Exception e) { /* next resolved address, within total budget */ }
            finally{if(p!=null&&p.isAlive())p.destroyForcibly();}
        }
        throw new IOException("HTTP3 transport failed");
    }
    private static String readLine(InputStream in,int max)throws IOException{
        ByteArrayOutputStream b=new ByteArrayOutputStream();
        for(int i=0;i<max;i++){int c=in.read();if(c==-1)return b.size()==0?null:throwEof();if(c=='\n')return new String(b.toByteArray(),StandardCharsets.US_ASCII);if(c!='\r')b.write(c);}
        throw new IOException("Line is too long");
    }
    private static String throwEof()throws EOFException{throw new EOFException();}
    private static void readFully(InputStream in,byte[] b)throws IOException{int at=0;while(at<b.length){int n=in.read(b,at,b.length-at);if(n<0)throw new EOFException();at+=n;}}
    private static void response(OutputStream out,int status,byte[] body)throws IOException{response(out,new Response(status,body,null,null),false);}
    private static void response(OutputStream out,Response r,boolean upstream)throws IOException{
        int status=r.status<100||r.status>599?502:r.status;
        String headers="HTTP/1.1 "+status+" Result\r\nContent-Length: "+r.body.length+"\r\nContent-Type: application/octet-stream\r\nX-ReadRSS-Transport: h3\r\nX-ReadRSS-Result: "+(upstream?"upstream":"bridge-error")+"\r\nConnection: close\r\n";
        if(r.cache!=null)headers+="RSSHub-Cache-Status: "+r.cache+"\r\n";
        if(r.location!=null)headers+="Location: "+r.location+"\r\n";
        out.write((headers+"\r\n").getBytes(StandardCharsets.US_ASCII));out.write(r.body);out.flush();
    }
    private final class Session {
        final ServerSocket server;
        final String token,host;
        volatile boolean closed=false;
        volatile long lastUse=System.nanoTime();
        final ThreadPoolExecutor pool=new ThreadPoolExecutor(2,2,15,TimeUnit.SECONDS,new ArrayBlockingQueue<>(4));
        Session(String allowedHost) throws IOException {
            host=allowedHost;
            byte[] key=new byte[32];new SecureRandom().nextBytes(key);
            StringBuilder s=new StringBuilder(64);for(byte b:key)s.append(String.format(Locale.ROOT,"%02x",b&255));token=s.toString();
            server=new ServerSocket(0,4,InetAddress.getByName("127.0.0.1"));
            server.setSoTimeout(2000);
            pool.allowCoreThreadTimeOut(true);
            Thread t=new Thread(new Runnable(){public void run(){accept();}},"readrss-h3-local");t.setDaemon(true);t.start();
        }
        void close(){closed=true;try{server.close();}catch(IOException ignored){}}
        void accept(){
            try {
                while(!closed){
                    if(System.nanoTime()-lastUse>TimeUnit.SECONDS.toNanos(90)&&pool.getActiveCount()==0)break;
                    try {
                        Socket c=server.accept();
                        try {pool.execute(new Runnable(){public void run(){handle(c);}});}catch(RejectedExecutionException e){c.close();}
                    }catch(SocketTimeoutException ignored){}
                }
            }catch(IOException ignored){}
            finally{closed=true;try{server.close();}catch(IOException ignored){}pool.shutdown();}
        }
        void handle(Socket c){
            lastUse=System.nanoTime();
            try(Socket socket=c){
                socket.setSoTimeout(5000);
                BufferedInputStream in=new BufferedInputStream(socket.getInputStream());
                OutputStream out=socket.getOutputStream();
                String first=readLine(in,256);
                if(first==null||!first.startsWith("POST /fetch HTTP/1.")){response(out,400,new byte[0]);return;}
                String auth=null;int length=-1;boolean ended=false;
                for(int i=0;i<32;i++){
                    String h=readLine(in,1024);if(h==null)break;if(h.isEmpty()){ended=true;break;}
                    int split=h.indexOf(':');if(split<0)throw new IOException("Invalid header");
                    String k=h.substring(0,split).trim().toLowerCase(Locale.ROOT);String value=h.substring(split+1).trim();
                    if(k.equals("authorization"))auth=value;
                    else if(k.equals("content-length"))length=Integer.parseInt(value);
                    else if(k.equals("transfer-encoding"))throw new IOException("Unsupported encoding");
                }
                if(!ended||auth==null||!MessageDigest.isEqual(auth.getBytes(StandardCharsets.US_ASCII),("Bearer "+token).getBytes(StandardCharsets.US_ASCII))){response(out,403,new byte[0]);return;}
                if(length<1||length>MAX_URL){response(out,400,new byte[0]);return;}
                byte[] raw=new byte[length];readFully(in,raw);
                Response result;
                try{result=fetch(new String(raw,StandardCharsets.UTF_8),host);}
                catch(Exception e){response(out,502,new byte[0]);return;}
                response(out,result,true);
            }catch(Exception ignored){}
            finally{lastUse=System.nanoTime();}
        }
    }
}
