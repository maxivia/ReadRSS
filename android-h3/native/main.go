package main
import (
 "bufio"
 "context"
 "crypto/tls"
 "crypto/x509"
 "encoding/base64"
 "flag"
 "fmt"
 "io"
 "net"
 "net/http"
 "net/url"
 "os"
 "path/filepath"
 "strings"
 "time"
 "github.com/quic-go/quic-go"
 "github.com/quic-go/quic-go/http3"
)
func main() {
 ip:=flag.String("ip","","resolved edge IP; original host is verified")
 flag.Parse()
 line,_:=bufio.NewReader(io.LimitReader(os.Stdin,8192)).ReadString('\n')
 u,err:=url.Parse(strings.TrimSpace(line))
 if err!=nil||u.Scheme!="https"||u.Hostname()==""||u.User!=nil||net.ParseIP(*ip)==nil {os.Exit(2)}
 roots:=x509.NewCertPool(); loaded:=0
 for _,dir:=range []string{"/system/etc/security/cacerts","/apex/com.android.conscrypt/cacerts"} {
  files,_:=os.ReadDir(dir)
  for _,f:=range files {if f.IsDir(){continue};pem,e:=os.ReadFile(filepath.Join(dir,f.Name()));if e==nil&&roots.AppendCertsFromPEM(pem){loaded++}}
 }
 if loaded==0{os.Exit(2)}
 port:=u.Port();if port==""{port="443"}
 tr:=&http3.Transport{
  TLSClientConfig:&tls.Config{RootCAs:roots,MinVersion:tls.VersionTLS13,ServerName:u.Hostname()},
  QUICConfig:&quic.Config{HandshakeIdleTimeout:5*time.Second,MaxIdleTimeout:12*time.Second},
  Dial:func(ctx context.Context,addr string,tlsCfg *tls.Config,cfg *quic.Config)(*quic.Conn,error){return quic.DialAddr(ctx,net.JoinHostPort(*ip,port),tlsCfg,cfg)},
 }
 defer tr.Close()
 cl:=&http.Client{Transport:tr,Timeout:15*time.Second,CheckRedirect:func(*http.Request,[]*http.Request)error{return http.ErrUseLastResponse}}
 req,e:=http.NewRequest("GET",u.String(),nil);if e!=nil{os.Exit(2)}
 req.Header.Set("User-Agent","ReadRSS-H3 (KOReader)")
 req.Header.Set("Accept","application/rss+xml, application/atom+xml, application/xml, text/xml, */*;q=0.5")
 resp,e:=cl.Do(req);if e!=nil{os.Exit(3)}
 defer resp.Body.Close()
 body,e:=io.ReadAll(io.LimitReader(resp.Body,8*1024*1024+1));if e!=nil||len(body)>8*1024*1024{os.Exit(4)}
 cache:=strings.ToUpper(resp.Header.Get("rsshub-cache-status"));if cache!="HIT"&&cache!="MISS"{cache="-"}
 loc:="-";if s:=resp.Header.Get("Location");len(s)>0&&len(s)<=2048&&!strings.ContainsAny(s,"\r\n"){loc=base64.RawURLEncoding.EncodeToString([]byte(s))}
 fmt.Printf("READRSS-H3 %d %d %s %s\n",resp.StatusCode,len(body),cache,loc)
 if _,e:=os.Stdout.Write(body);e!=nil{os.Exit(5)}
}
