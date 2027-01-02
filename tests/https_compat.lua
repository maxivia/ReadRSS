package.path="readrss.koplugin/?.lua;"..package.path
local n=0
local valid=true
local body="RSS"
local response_code=200
local verify_context,do_sent,chosen_sni=false,false,nil
local sock={sni=function(self,host)chosen_sni=host end,checkhostname=function(self,host)return valid and chosen_sni==host end,close=function()end}
local crypto={ssl_create_client_context=function()return 0,{}end,
 ssl_new=function()return sock end,ssl_do_handshake=function()return true end}
local orig_context,orig_new,orig_handshake=crypto.ssl_create_client_context,crypto.ssl_new,crypto.ssl_do_handshake
package.loaded["socket.url"]={parse=function(url)return {scheme="https",host="rss.example"} end}
package.loaded["socket.http"]={}
package.loaded.ssl={get_system_ca=function()return "root.pem" end,
 newcontext=function(o)verify_context=o.verify[1]=="peer" and o.cafile=="root.pem" and o.alpn[1]=="http/1.1";return {}end}
package.loaded["turbo.crypto_luasec"]=crypto
package.loaded["turbo.crypto"]=crypto
local categories={success=true,error=true,warning=true}
package.loaded.turbo={log={categories=categories},ioloop={IOLoop=function()
  return {add_callback=function(self,fn)self.fn=fn end,close=function()end,
  wait=function(self,seconds)
    local co=coroutine.create(self.fn)
    local ok,err=coroutine.resume(co);assert(ok,err)
    assert(coroutine.resume(co,err))
  end}
end},async={HTTPClient=function(ssl_options,loop,limit)
 assert(ssl_options.verify_ca and ssl_options.ca_path=="root.pem" and limit<=8*1024*1024+65536)
 return {_chunked_data=function()end,fetch=function(self,url,options)
    n=n+1
    assert(not options.allow_redirects and options.max_redirects==0 and not options.use_gzip)
    assert(not categories.success and not categories.error)
    local _,ctx=crypto.ssl_create_client_context()
    local tls=crypto.ssl_new(ctx,nil,true)
    local verified=crypto.ssl_do_handshake({_ssl=tls})
    if verified then do_sent=true;return {code=response_code,body=body,headers={get=function(_,k)return k=="CF-Ray" and "hex-SEA" or nil end}} end
    return {error={message="hostname mismatch"}}
 end}
end}}
local M=require("readrss/data/https_compat")
local code,raw=M.get("https://rss.example/SECRET/rss",{total=10})
assert(code==200 and raw=="RSS" and verify_context and do_sent and chosen_sni=="rss.example")
assert(categories.success and categories.error and crypto.ssl_create_client_context==orig_context and crypto.ssl_new==orig_new and crypto.ssl_do_handshake==orig_handshake)
valid=false;do_sent=false
code,raw=M.get("https://rss.example/SECRET/rss",{total=10})
assert(not code and raw=="hostname_mismatch" and not do_sent)
valid=true;response_code=302
code,raw=M.get("https://rss.example/SECRET/rss",{total=10})
assert(not code and raw=="redirect_refused")
response_code=200;body=string.rep("a",11)
code,raw=M.get("https://rss.example/SECRET/rss",{total=10,limit=10})
assert(not code and raw=="oversize")
package.loaded["socket.http"].PROXY="http://proxy"
local before=n
assert(not M.get("https://rss.example/SECRET/rss",{total=10}) and n==before)
package.loaded["socket.http"].PROXY=nil
print("PASS: Turbo compatibility enforces CA and hostname, no unverified sends, no redirects, bounded body, preserves explicit proxy")
package.loaded.socketutil={set_timeout=function()end,reset_timeout=function()end}
local tries=0
package.loaded["ssl.https"]={request=function(req)tries=tries+1;return nil,"Connection reset by peer" end}
local N=require("readrss/data/network")
local count=0
package.loaded["readrss/data/https_compat"]={get=function(url,opts)count=count+1;return 200,"RSS",{} end}
local data=N.get("https://rss.example/SECRET/rss",{total=25})
assert(not data and tries==2 and count==0)
data=N.get("https://rss.example/SECRET/rss",{total=25,compat_https=true})
assert(data=="RSS" and tries==4 and count==1)
package.loaded["ssl.https"].request=function()return 1,403,{} end
assert(not N.get("https://rss.example/SECRET/rss",{total=25,compat_https=true}) and count==1)
print("PASS: fallback only on explicitly enabled private HTTPS reset, not normal public or HTTP rejection")
