import std;
import http.client;
fn one(u: const u8[:], ca: const u8[:]) { var req=http::Request { .. }; req.method.append("GET"); req.url.append(u); req.follow_redirects=true; req.connect_timeout_ms=3000; req.timeout_ms=10000; req.max_response_bytes=524288; req.ca_file.append(ca); var resp=http::Response { .. }; var err:u8[>..]=[]; let ok=http::request(req,resp,err); print(ca," ok=",ok," status=",resp.status," body=",resp.body.len," err=",err[..],"\n"); }
fn main(){one("https://github.com","/etc/ssl/cert.pem");one("https://github.com","/etc/ssl/certs/ca-certificates.crt");one("https://github.com","");}
