import std;
import os;
import src.interfaces.kchat_cli;

fn main() {
    var response: u8[>..] = [];
    let code = kchat_cli::run(response);
    if response.len > 0 { print(trim(response[..])); }
    exit(code);
}
