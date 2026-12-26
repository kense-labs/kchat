import std;
import server.infrastructure.activity_proxy;
import server.infrastructure.redis_cache;
fn main() {
 var c = redis_cache::Client { .. };
 var out: u8[>..] = []; var err: u8[>..] = [];
 let ok = activity_proxy::read(c, "github", out, err);
 print("ok=", ok, " out=", out.len, " err=", err[..], "\n");
 if ok { print(out[..], "\n"); }
}
