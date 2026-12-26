import std;
import http.client;
fn one(u: const u8[:]) {
 var req = http::Request { .. }; req.method.append("GET"); req.url.append(u); req.follow_redirects = true; req.allow_private = false; req.connect_timeout_ms = 3000; req.timeout_ms = 10000; req.max_response_bytes = 524288; req.headers.append("Accept: application/atom+xml,application/xml,text/xml;q=0.9,*/*;q=0.2\r\n"); req.headers.append("User-Agent: KChat-ActivityProxy/1.0\r\n"); var resp = http::Response { .. }; var err: u8[>..] = []; let ok=http::request(req,resp,err); print(u," ok=",ok," status=",resp.status," body=",resp.body.len," err=",err[..],"\n"); }
fn main(){one("https://github.com/kense-labs/kchat/commits/main.atom");one("https://github.com");one("http://github.com/kense-labs/kchat/commits/main.atom");}
