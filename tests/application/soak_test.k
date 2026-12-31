namespace soak_test;

import std;
import tests.application.soak;
import src.domain.message;
import src.infrastructure.ws_client;

fn run() {
    assert(soak::complete(false,30,1,3,30000));
    assert(soak::complete(true,8640,432,24,86400000));
    assert(!soak::complete(false,30,2,3,30000));
    assert(!soak::complete(true,8640,433,24,86400000));
    assert(!soak::complete(true,8640,0,23,86400000));
    assert(!soak::complete(true,8639,0,24,86400000));
    assert(!soak::complete(true,8640,0,24,86399999));
    assert(soak::reconnect_ok(5000000000) && !soak::reconnect_ok(0) && !soak::reconnect_ok(5000000001));

    var ack = ws_client::WsEvent { kind:ws_client::EV_PUBLISH_ACK, client_uid:"soak-0", msg_id:"first", msg_seq:1, .. };
    var down = ws_client::WsEvent { kind:ws_client::EV_INCOMING_MSG, .. };
    down.down_msg.sender_id.append("alice");
    down.down_msg.target_id.append("alice");
    down.down_msg.msg_type.append(message::MSG_TEXT);
    down.down_msg.msg_id = ack.msg_id;
    down.down_msg.msg_seq = 1;
    down.down_msg.client_uid = ack.client_uid;
    down.down_msg.msg_content.append("soak-0");

    var matched = ws_client::WsEvent { .. };
    var batch: ws_client::WsEvent[>..] = [];
    batch.push(ws_client::WsEvent { kind:ws_client::EV_ONLINE_STATUS, .. });
    assert(soak::inspect(batch[..],0,matched));
    batch.push(ack);
    assert(!soak::inspect(batch[..],0,matched));
    assert(soak::inspect(batch[..],ws_client::EV_PUBLISH_ACK,matched) && matched.msg_id[..] == "first");
    batch.push(ack);
    assert(!soak::inspect(batch[..],ws_client::EV_PUBLISH_ACK,matched));
    batch.clear();
    batch.push(down);
    batch.push(down);
    assert(!soak::inspect(batch[..],ws_client::EV_INCOMING_MSG,matched));
    batch.clear();
    batch.push(down);
    batch.push(ws_client::WsEvent { kind:ws_client::EV_DISCONNECTED, .. });
    assert(!soak::inspect(batch[..],ws_client::EV_INCOMING_MSG,matched));

    var ids: soak::MessageId[>..] = [];
    assert(soak::record(ids,"alice","soak-0","soak-0",ack,down));
    ack.client_uid.clear(); ack.client_uid.append("soak-1");
    ack.msg_seq = 2;
    down.down_msg.msg_seq = 2;
    down.down_msg.client_uid = ack.client_uid;
    down.down_msg.msg_content.clear(); down.down_msg.msg_content.append("soak-1");
    assert(!soak::record(ids,"alice","soak-1","soak-1",ack,down)); // reused server ID
    ack.msg_id.clear(); ack.msg_id.append("second");
    down.down_msg.msg_id = ack.msg_id;
    down.down_msg.msg_content.push('0');
    assert(!soak::record(ids,"alice","soak-1","soak-1",ack,down)); // prefix match
    down.down_msg.msg_content.pop();
    assert(!soak::record(ids,"bob","soak-1","soak-1",ack,down));
    down.down_msg.msg_seq = 1;
    assert(!soak::record(ids,"alice","soak-1","soak-1",ack,down));
    down.down_msg.msg_seq = 2;
    assert(soak::record(ids,"alice","soak-1","soak-1",ack,down) && ids.len == 2);
    write_stdout("PASS soak batches, message identity, content, sequence, timings and counts\n");
}
