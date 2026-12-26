// The CLI uses camelCase. Endpoint-specific names belong to the KChat adapter.
namespace social_commands;

import std;
import src.domain.cli_contract;

fn register(ops: cli_contract::Operation[>..]&) {
    cli_contract::add(ops, "users.get", "Get a user profile, defaulting to your own", "userId?:string", false, true);
    cli_contract::add(ops, "users.update", "Change your nickname or uploaded portrait", "nickname?:string,avatar?:string", true, true);
    cli_contract::add(ops, "users.search", "Find users", "keyword:string", false, true);
    cli_contract::add(ops, "users.online", "Check online status for user IDs", "userIds:array", false, true);
    cli_contract::add(ops, "users.blocked", "List blocked users", "", false, true);
    cli_contract::add(ops, "users.block", "Block a user", "userId:string", true, true);
    cli_contract::add(ops, "users.unblock", "Unblock a user", "userId:string", true, true);
    cli_contract::add(ops, "settings.get", "Read synchronized user settings", "", false, true);
    cli_contract::add(ops, "settings.set", "Replace synchronized user settings", "settings:object", true, true);
    cli_contract::add(ops, "contacts.list", "List friends", "", false, true);
    cli_contract::add(ops, "contacts.requests", "List friend requests", "", false, true);
    cli_contract::add(ops, "contacts.apply", "Send a friend request", "userId:string,greeting?:string", true, true);
    cli_contract::add(ops, "contacts.cancel", "Withdraw a friend request", "userId:string", true, true);
    cli_contract::add(ops, "contacts.confirm", "Accept or reject a friend request", "userId:string,agree:boolean", true, true);
    cli_contract::add(ops, "contacts.delete", "Remove a friend", "userId:string", true, true);
    cli_contract::add(ops, "contacts.set-name", "Set a contact alias or omit displayName to clear it", "userId:string,displayName?:string", true, true);
    cli_contract::add(ops, "groups.create", "Create a group with up to 200 invited users", "groupName:string,memberIds:array,groupPortrait?:string", true, true);
    cli_contract::add(ops, "groups.list", "List your groups", "", false, true);
    cli_contract::add(ops, "groups.search", "Find your groups", "keyword:string", false, true);
    cli_contract::add(ops, "groups.get", "Get group details", "groupId:string", false, true);
    cli_contract::add(ops, "groups.members", "List or search group members", "groupId:string,keyword?:string", false, true);
    cli_contract::add(ops, "groups.settings", "Get group announcement, role and mute state", "groupId:string", false, true);
    cli_contract::add(ops, "groups.update", "Change the group name or portrait", "groupId:string,groupName?:string,groupPortrait?:string", true, true);
    cli_contract::add(ops, "groups.invite", "Invite group members", "groupId:string,memberIds:array", true, true);
    cli_contract::add(ops, "groups.kick", "Remove a group member", "groupId:string,memberId:string", true, true);
    cli_contract::add(ops, "groups.quit", "Leave a group", "groupId:string", true, true);
    cli_contract::add(ops, "groups.dissolve", "Dissolve a group you own", "groupId:string", true, true);
    cli_contract::add(ops, "groups.transfer", "Transfer group ownership", "groupId:string,ownerId:string", true, true);
    cli_contract::add(ops, "groups.set-admin", "Grant or remove group administrator rights", "groupId:string,userId:string,add:boolean", true, true);
    cli_contract::add(ops, "groups.set-mute", "Mute or unmute the group", "groupId:string,mute:boolean", true, true);
    cli_contract::add(ops, "groups.mute-member", "Mute or unmute a member, zero seconds means indefinite", "groupId:string,memberId:string,mute:boolean,durationSec?:integer", true, true);
    cli_contract::add(ops, "groups.set-member-name", "Set a group alias, defaulting to your own, or omit displayName to clear", "groupId:string,memberId?:string,displayName?:string", true, true);
    cli_contract::add(ops, "groups.set-announcement", "Set the group announcement or omit content to clear it", "groupId:string,content?:string", true, true);
    cli_contract::add(ops, "applications.list", "List mini apps", "", false, true);
    cli_contract::add(ops, "feedback.submit", "Submit feedback", "content:string", true, true);
    cli_contract::add(ops, "sessions.list", "List signed-in devices", "", false, true);
    cli_contract::add(ops, "sessions.revoke", "Revoke one device session", "sessionId:string", true, true);
    cli_contract::add(ops, "sessions.revoke-others", "Revoke all other device sessions", "", true, true);
    cli_contract::add(ops, "messages.merge-forward", "Forward 1–50 messages as one chat history", "targetId:string,channelType:integer,msgIds:array,title?:string", true, true);
}

fn valid_merge(channel: i64, count: i64) -> bool
    ensures channel_kind: !result || channel == 1 || channel == 2
    ensures batch_limit: !result || (count >= 1 && count <= 50)
    ensures complete: result == ((channel == 1 || channel == 2) && count >= 1 && count <= 50)
{
    return (channel == 1 || channel == 2) && count >= 1 && count <= 50;
}

fn valid_members(count: i64, creating: bool) -> bool
    ensures bounded: !result || (count >= 0 && count <= 200)
    ensures empty_only_at_creation: result == ((count > 0 || (creating && count == 0)) && count <= 200)
{
    if count == 0 { return creating; }
    return count > 0 && count <= 200;
}

// Leave headroom for the server's epoch offset when converting seconds to milliseconds.
const MAX_MUTE_SEC: i64 = 4611686018427387;

fn valid_duration(mute: bool, seconds: i64) -> bool
    ensures unmute_clears_expiry: !result || mute || seconds == 0
    ensures convertible: result == (seconds >= 0 && seconds <= MAX_MUTE_SEC && (mute || seconds == 0))
{
    if !mute { return seconds == 0; }
    return seconds >= 0 && seconds <= MAX_MUTE_SEC;
}

fn valid_id(id: const u8[:]) -> bool {
    if id.len == 0 || id.len > 128 { return false; }
    for b in id {
        if (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') { continue; }
        if b != '-' && b != '_' && b != '.' && b != ':' && b != '@' { return false; }
    }
    return true;
}

fn valid_portrait(ref: const u8[:]) -> bool {
    if ref.len != 41 || !starts_with(ref, "portrait:") { return false; }
    for b in ref[9..] {
        if !(b >= '0' && b <= '9') && !(b >= 'a' && b <= 'f') { return false; }
    }
    return true;
}
