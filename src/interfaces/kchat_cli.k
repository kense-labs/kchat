namespace kchat_cli;
import std;
import os;
import kcli;
import src.domain.release_info;
import src.infrastructure.preferences;
import src.application.cli_runner;

root struct Options {
    @kcli::Flag("input","JSON object. Use --stdin for large or private input")
    @kcli::Sensitive
    @kcli::Conflicts("stdin")
    input: u8[>..] = [],
    @kcli::Flag("stdin","Read one JSON object from stdin")
    stdin: bool = false,
    @kcli::Flag("profile","Local profile directory, defaults to the KChat desktop profile")
    @kcli::Env("KCHAT_PROFILE")
    profile: u8[>..] = [],
    @kcli::Flag("server","Gateway URL. Credentials are bound to their original server")
    @kcli::Env("KCHAT_SERVER_URL")
    server: u8[>..] = [],
    @kcli::Flag("schema","Print the selected command's input schema")
    schema: bool = false,
    @kcli::Flag("dry-run","Check the shape of the input without I/O or execution")
    dry_run: bool = false,
    @kcli::Flag("confirm","Authorize a mutating or externally visible operation")
    confirm: bool = false,
    @kcli::Flag("json","Emit JSON (default for command results)")
    json_output: bool = false,
}

fn run(out: u8[>..]&) -> i32 {
    var c = cli_runner::Catalog { .. };
    cli_runner::catalog(c);
    var app = kcli::AppSpec { .. };
    kcli::app_init(app,"kchat",release_info::APP_VERSION,"KChat CLI. Discover KChat operations with kchat schema");
    kcli::register_fields_of<Options>(app,0,true);
    let schema_id = kcli::ensure_command_path(app,"schema","List machine-readable operations, input schemas and confirmation policies");
    var indices: i64[>..] = [];
    for op in c.ops {
        let split = find(op.name[..],".");
        let path = str(op.name[..split]," ",op.name[split+1..]);
        let help = str(op.summary[..], if op.writes { " [--confirm]" } else { "" });
        let command = kcli::ensure_command_path(app,path[..],help[..]);
        let resource = app.commands[command].parent;
        app.commands[resource].require_subcommand = false;
        indices.push(command);
    }
    var ctx = kcli::Context { .. };
    kcli::ctx_init_stdio(ctx);
    var inv = kcli::Invocation { .. };
    let argv = args();
    if argv.len <= 1 {
        kcli::render_help(app,0,100,false,out);
        return 0;
    }
    var ok = kcli::parse_argv(app,argv[1..],inv);
    if ok && inv.action == kcli::ACTION_EXECUTE {
        var cfg: kcli::ConfigEntry[>..] = [];
        ok = kcli::resolve_and_check(app,ctx,cfg[..],inv);
    }
    if !ok { return cli_runner::error(out,"invalid_arguments","Invalid command or flags. See kchat schema or --help",2); }
    if inv.action != kcli::ACTION_EXECUTE { return kcli::handle_builtin_or_error(app,ctx,inv,true); }
    if inv.command == schema_id { cli_runner::describe(c,out); return 0; }
    var opts = Options { .. };
    if !kcli::bind_struct(app,inv,opts) { return cli_runner::error(out,"invalid_arguments","Invalid CLI options",2); }
    if inv.command == 0 || app.commands[inv.command].parent == 0 {
        if opts.schema {
            cli_runner::describe(c,out,if inv.command == 0 { "" } else { app.commands[inv.command].name[..] });
        } else {
            kcli::render_help(app,inv.command,100,false,out);
        }
        return 0;
    }
    if opts.stdin && !opts.schema {
        if opts.input.len > 0 { return cli_runner::error(out,"invalid_arguments","Use either --stdin or --input",2); }
        let _ = read_stdin(opts.input,1048577);
        if opts.input.len == 0 { return cli_runner::error(out,"invalid_input","Empty standard input",2); }
    }
    if opts.input.len == 0 { opts.input.append("{}"); }
    if opts.profile.len == 0 { opts.profile = preferences::directory(); }
    for i in indices.len {
        if indices[i] == inv.command {
            return cli_runner::execute(c,i,opts.input[..],opts.profile[..],opts.server[..],opts.confirm,opts.dry_run,opts.schema,out);
        }
    }
    return cli_runner::error(out,"unknown_operation","See kchat schema",2);
}
