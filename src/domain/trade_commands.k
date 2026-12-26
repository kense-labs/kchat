namespace trade_commands;
import std;
import src.domain.cli_contract;

fn register(ops: cli_contract::Operation[>..]&) {
    cli_contract::add(ops, "trade.quote", "Fetch deterministic KTrade quote and card envelope", "symbol?:string,tf?:string", false, false);
    cli_contract::add(ops, "trade.ta", "Compute technical indicators (EMA, RSI, MACD, VPVR) and card envelope", "symbol?:string,tf?:string", false, false);
    cli_contract::add(ops, "trade.backtest", "Run sandboxed KTrade Pine strategy backtest", "symbol?:string,tf?:string,script?:string", false, false);
    cli_contract::add(ops, "trade.send_card", "Publish a KTrade analytics card (kchat:card) to a peer or group", "target:string,channel:string,symbol?:string,tf?:string", true, true);
}
