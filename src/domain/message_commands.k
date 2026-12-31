namespace message_commands;

import src.domain.cli_contract;

// A target is a peer (1) or group (2). Reject invalid values before narrowing to the wire type.
fn valid_channel(channel: i64) -> bool
    ensures direct_or_group: result == (channel == 1 || channel == 2)
{
    return channel == 1 || channel == 2;
}

fn valid_page(limit: i64, before_seq: i64, before_time: i64) -> bool
    ensures bounded: !result || (limit >= 1 && limit <= 100 && before_seq >= 0 && before_time >= 0)
    ensures unambiguous_cursor: !result || before_seq == 0 || before_time == 0
    ensures accepts_valid_page: limit < 1 || limit > 100 || before_seq < 0 || before_time < 0 ||
                                (before_seq > 0 && before_time > 0) || result
{
    return limit >= 1 && limit <= 100 && before_seq >= 0 && before_time >= 0 &&
        (before_seq == 0 || before_time == 0);
}

fn valid_text_size(text_bytes: i64, payload_bytes: i64) -> bool
    ensures fits_composer: !result || (text_bytes > 0 && text_bytes <= 2048)
    ensures fits_envelope: !result || (payload_bytes >= text_bytes && payload_bytes <= 4096)
    ensures accepts_valid_text: text_bytes <= 0 || text_bytes > 2048 ||
                               payload_bytes < text_bytes || payload_bytes > 4096 || result
{
    return text_bytes > 0 && text_bytes <= 2048 && payload_bytes >= text_bytes && payload_bytes <= 4096;
}

fn register(ops: cli_contract::Operation[>..]&) {
    cli_contract::add(ops, "messages.compose", "Send 1 to 9 local paths (PNG and JPEG as photos), then optional text. Wait for each receipt in order", "target:string,channel?:integer,files:array,text?:string,clientUid?:string", true, true);
    cli_contract::add(ops, "messages.send", "Send text to a peer (channel 1) or group (2), optionally as a reply", "target:string,channel?:integer,text:string,replyTo?:string,replyPreview?:string,mentionAll?:boolean,clientUid?:string", true, true);
    cli_contract::add(ops, "messages.send-file", "Upload and send a local file up to 50 MiB", "target:string,channel?:integer,path:string,clientUid?:string", true, true);
    cli_contract::add(ops, "messages.send-image", "Upload and send a local PNG or JPEG up to 50 MiB", "target:string,channel?:integer,path:string,clientUid?:string", true, true);
    cli_contract::add(ops, "messages.forward", "Forward a visible text, file or image message", "messageId:string,target:string,channel?:integer,clientUid?:string", true, true);
    cli_contract::add(ops, "messages.get", "Get a visible message by ID", "messageId:string", false, true);
    cli_contract::add(ops, "messages.history", "List up to 100 messages before a sequence or Unix time in ms", "target:string,channel?:integer,limit?:integer,beforeSeq?:integer,beforeTime?:integer", false, true);
    cli_contract::add(ops, "messages.search", "Search a chat by text and category (0 all, 1 images, 2 files, 3 links)", "target:string,channel?:integer,query?:string,category?:integer,limit?:integer,beforeSeq?:integer", false, true);
    cli_contract::add(ops, "messages.search-all", "Search all visible chats for a literal query", "query:string", false, true);
    cli_contract::add(ops, "messages.sync", "Read one page of changes since a Unix time in ms", "since?:integer", false, true);
    cli_contract::add(ops, "messages.merged", "Get child messages from a merged forward", "messageId:string", false, true);
    cli_contract::add(ops, "messages.edit", "Edit your own text message", "messageId:string,text:string", true, true);
    cli_contract::add(ops, "messages.recall", "Recall your own message", "messageId:string", true, true);
    cli_contract::add(ops, "messages.delete", "Remove a message from your own history", "messageId:string", true, true);
    cli_contract::add(ops, "messages.mark-read", "Mark one message as read", "messageId:string", true, true);
    cli_contract::add(ops, "messages.read-detail", "Show read and unread recipients", "messageId:string,target:string,channel?:integer", false, true);
    cli_contract::add(ops, "messages.reactions", "List emoji reactions to a message", "messageId:string", false, true);
    cli_contract::add(ops, "messages.react", "Add your emoji reaction", "messageId:string,emoji:string", true, true);
    cli_contract::add(ops, "messages.unreact", "Remove your emoji reaction", "messageId:string,emoji:string", true, true);
    cli_contract::add(ops, "messages.pin", "Pin a message in a chat", "target:string,channel?:integer,messageId:string", true, true);
    cli_contract::add(ops, "messages.unpin", "Remove a chat's pinned message", "target:string,channel?:integer", true, true);
    cli_contract::add(ops, "messages.pinned", "Get the pinned message or null", "target:string,channel?:integer", false, true);
    cli_contract::add(ops, "favorites.list", "List saved messages", "limit?:integer", false, true);
    cli_contract::add(ops, "favorites.add", "Save a message to favorites", "messageId:string", true, true);
    cli_contract::add(ops, "favorites.remove", "Remove a saved message", "messageId:string", true, true);
    cli_contract::add(ops, "conversations.list", "List recent conversations", "limit?:integer,beforeTime?:integer", false, true);
    cli_contract::add(ops, "conversations.sync", "List conversation changes since a Unix time in ms", "since?:integer,limit?:integer", false, true);
    cli_contract::add(ops, "conversations.pinned", "List pinned conversations", "limit?:integer", false, true);
    cli_contract::add(ops, "conversations.get", "Get one conversation", "target:string,channel?:integer", false, true);
    cli_contract::add(ops, "conversations.add", "Add a conversation", "target:string,channel?:integer", true, true);
    cli_contract::add(ops, "conversations.delete", "Remove a conversation from your list", "target:string,channel?:integer", true, true);
    cli_contract::add(ops, "conversations.clear-history", "Clear your history for one conversation", "target:string,channel?:integer", true, true);
    cli_contract::add(ops, "conversations.pin", "Set whether a conversation is pinned", "target:string,channel?:integer,enabled:boolean", true, true);
    cli_contract::add(ops, "conversations.mute", "Set whether a conversation is muted", "target:string,channel?:integer,enabled:boolean", true, true);
    cli_contract::add(ops, "conversations.mark-unread", "Mark one conversation unread", "target:string,channel?:integer", true, true);
    cli_contract::add(ops, "conversations.clear-unread", "Clear one unread counter", "target:string,channel?:integer", true, true);
    cli_contract::add(ops, "conversations.unread-count", "Get the total unmuted unread count", "", false, true);
    cli_contract::add(ops, "conversations.clear-all-unread", "Clear all conversation unread counters", "", true, true);
    cli_contract::add(ops, "conversation-tags.list", "List conversation tags", "", false, true);
    cli_contract::add(ops, "conversation-tags.create", "Create a conversation tag", "tag:string,name:string", true, true);
    cli_contract::add(ops, "conversation-tags.delete", "Delete a conversation tag", "tag:string", true, true);
    cli_contract::add(ops, "conversation-tags.attach", "Attach a tag to a conversation", "tag:string,target:string,channel?:integer", true, true);
    cli_contract::add(ops, "conversation-tags.detach", "Detach a tag from a conversation", "tag:string,target:string,channel?:integer", true, true);
}
