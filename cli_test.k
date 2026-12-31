import std;
import os;
import json;
import src.domain.cli_contract;
import src.domain.json_codec;
import src.application.cli_runner;
import src.infrastructure.preferences;

fn test_policy() {
    for state in 8 {
        let a = (state & 1) != 0;
        let b = (state & 2) != 0;
        let c = (state & 4) != 0;
        assert(cli_contract::allowed(a,b,c) == (!c && (!a || b)));
        assert(cli_contract::session_allowed(a,b,c) == (a && b && !c));
    }
    var err: u8[>..] = [];
    let schema = "id:string,count?:integer";
    assert(cli_contract::validate(schema, "{\"id\":\"a\"}",err));
    assert(!cli_contract::validate(schema, "{}",err));
    assert(!cli_contract::validate(schema, "{\"id\":\" \"}",err));
    assert(!cli_contract::validate(schema, "{\"id\":\"x\",\"id\":\"x\"}",err));
    assert(!cli_contract::validate(schema, "{\"id\":\"x\",\"count\":false}",err));
    assert(!cli_contract::validate(schema, "{\"id\":\"x\",\"extra\":1}",err));
    assert(!cli_contract::validate(schema, "{\"id\":\"x\\u0000y\"}",err));
    assert(!cli_contract::validate("files:array", "{\"files\":[null]}",err));
    assert(!cli_contract::validate("files:array", "{\"files\":[]}",err));
    assert(!cli_contract::validate("files:array", "{\"files\":[\"a\",\"b\",\"c\",\"d\",\"e\",\"f\",\"g\",\"h\",\"i\",\"j\"]}",err));
    let raw = "{\"rows\":[{\"pollSecret\":\"private\",\"AUTHORIZATION\":\"private\",\"kchat_token\":\"private\",\"api-key\":\"private\",\"text\":\"ok\"}],\"password\":\"private\"}";
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let node, issue = json::parse(raw,nodes,dec);
    var encoded: u8[>..] = [];
    assert(issue.len == 0 && cli_contract::encode_public(node,encoded));
    assert(encoded[..] == "{\"rows\":[{\"text\":\"ok\"}]}");
}

fn test_catalog() {
    var c = cli_runner::Catalog { .. };
    cli_runner::catalog(c);
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-contract-",dir));
    defer { let _ = os::remove_dir_all(dir[..]); };
    var out: u8[>..] = [];
    var count: i64 = 0;
    for i in c.ops.len {
        let op = c.ops[i];
        var input: u8[>..] = [];
        input.push('{');
        var pos: i64 = 0;
        while pos < op.schema.len {
            let key, kind, optional = cli_contract::next_field(op.schema[..],pos);
            if optional { continue; }
            json_codec::jb_key(input,key,input.len > 1);
            if kind == "array" { input.append("[\"value\"]"); }
            else if kind == "object" { input.append("{}"); }
            else if kind == "integer" { input.push('1'); }
            else if kind == "boolean" { input.append("true"); }
            else { assert(kind == "string"); input.append("\"value\""); }
        }
        input.push('}');
        assert(cli_runner::execute(c,i,input[..],"","",false,true,false,out) == 0);
        assert(find(out[..],"\"executed\":false") >= 0);
        assert(cli_runner::execute(c,i,"","", "",false,false,true,out) == 0);
        assert(find(out[..],op.name[..]) >= 0 && find(out[..],"\"inputSchema\"") >= 0);
        if op.writes {
            assert(cli_runner::execute(c,i,input[..],"","",false,false,false,out) == 3);
            count += 1;
        }
        if op.authenticated {
            assert(cli_runner::execute(c,i,input[..],dir[..],"",true,false,false,out) == 4);
        }
        if op.name[..] == "auth.status" {
            assert(cli_runner::execute(c,i,"{}",dir[..],"",false,false,false,out) == 0);
            assert(find(out[..],"\"hasSession\":false") >= 0);
        }
    }
    assert(c.ops.len >= 154 && count > 60);
    assert(cli_runner::execute(c,-1,"{}",dir[..],"",true,false,false,out) == 2);
    print("KChat command schemas checked: ",c.ops.len,", protected writes: ",count,"\n");
}

fn main() {
    test_policy();
    test_catalog();
}
