// KChat Client Domain Layer: Persian (فارسی) Localization Dictionary.
// Pure lookup (zero I/O); falls back gracefully to English for any unmapped technical string.

namespace i18n_fa;

import std;

fn lookup(en: const u8[:]) -> const u8[:] {
    // Navigation & primary chrome
    if en == "Chats" { return "گفتگوها"; }
    if en == "Contacts" { return "مخاطبین"; }
    if en == "Groups" { return "گروه‌ها"; }
    if en == "Settings" { return "تنظیمات"; }
    if en == "Search" { return "جستجو"; }
    if en == "All" { return "همه"; }
    if en == "Unread" { return "خوانده‌نشده"; }
    if en == "Pinned" { return "سنجاق‌شده"; }
    if en == "Saved" { return "ذخیره‌شده"; }
    if en == "Add" { return "افزودن"; }
    if en == "Add contact" { return "افزودن مخاطب"; }
    if en == "New group" { return "گروه جدید"; }
    if en == "New friends" { return "درخواست‌های دوستی"; }
    if en == "Online" { return "آنلاین"; }
    if en == "Offline" { return "آفلاین"; }
    if en == "Connected" { return "متصل"; }
    if en == "Connecting…" { return "در حال اتصال…"; }
    if en == "Disconnected" { return "قطع شده"; }
    if en == "Reconnecting…" { return "در حال اتصال مجدد…"; }
    if en == "Reconnect" { return "اتصال مجدد"; }
    if en == "Sync" { return "همگام‌سازی"; }
    if en == "Check" { return "بررسی"; }
    if en == "Cancel" { return "لغو"; }
    if en == "Close" { return "بستن"; }
    if en == "Done" { return "انجام شد"; }
    if en == "Save" { return "ذخیره"; }
    if en == "Create" { return "ساختن"; }
    if en == "Invite" { return "دعوت"; }
    if en == "Delete" { return "حذف"; }
    if en == "Edit" { return "ویرایش"; }
    if en == "Copy" { return "کپی"; }
    if en == "Copied" { return "کپی شد"; }
    if en == "Copy failed" { return "کپی ناموفق بود"; }
    if en == "Quote" { return "نقل‌قول"; }
    if en == "Forward" { return "ارسال به دیگری"; }
    if en == "Recall" { return "بازپس‌گیری"; }
    if en == "Pin" { return "سنجاق"; }
    if en == "Unpin" { return "برداشتن سنجاق"; }
    if en == "Select multiple" { return "انتخاب چندتایی"; }
    if en == "Remove saved" { return "حذف از ذخیره‌شده"; }
    if en == "Translate" { return "ترجمه"; }
    if en == "Hide translation" { return "پنهان کردن ترجمه"; }
    if en == "Hide" { return "پنهان"; }
    if en == "Retry" { return "تلاش مجدد"; }
    if en == "Restore" { return "بازیابی"; }
    if en == "Send" { return "ارسال"; }
    if en == "Open" { return "باز کردن"; }
    if en == "Preview" { return "پیش‌نمایش"; }
    if en == "Download" { return "دانلود"; }
    if en == "Details" { return "جزئیات"; }
    if en == "Clear" { return "پاک کردن"; }
    if en == "Choose" { return "انتخاب"; }
    if en == "Test" { return "آزمایش"; }
    if en == "Later" { return "بعداً"; }
    if en == "Update" { return "به‌روزرسانی"; }
    if en == "Restart" { return "راه‌اندازی مجدد"; }
    if en == "Accept" { return "پذیرفتن"; }
    if en == "Decline" { return "رد کردن"; }
    if en == "Review" { return "بررسی"; }
    if en == "Pending" { return "در انتظار"; }
    if en == "Me" { return "من"; }
    if en == "Jump" { return "پرش"; }
    if en == "Who" { return "جزئیات"; }
    if en == "Latest" { return "جدیدترین"; }
    if en == "↓  Latest" { return "↓ جدیدترین"; }
    if en == "‹  Results" { return "‹ نتایج"; }

    // Auth & Intro
    if en == "Connecting Humans & Intelligence" { return "اتصال انسان‌ها و هوش مصنوعی"; }
    if en == "Sign in with KChat Wallet  ›" { return "ورود با کیف‌پول KChat Wallet"; }
    if en == "Reopen KChat Wallet  ›" { return "باز کردن مجدد KChat Wallet"; }
    if en == "Waiting for KChat Wallet signature…" { return "در انتظار امضای KChat Wallet…"; }
    if en == "Copy link" { return "کپی لینک"; }
    if en == "Service API Settings" { return "تنظیمات سرویس API"; }
    if en == "Service API URL" { return "آدرس سرویس API"; }
    if en == "Reset default" { return "بازنشانی پیش‌فرض"; }
    if en == "Local" { return "محلی"; }
    if en == "Workspace ID" { return "شناسه فضای کاری"; }
    if en == "Get Started  ›" { return "شروع کنید"; }
    if en == "Skip  Esc" { return "رد کردن  Esc"; }

    // Sidebar & Chat Stage
    if en == "Select a conversation" { return "یک گفتگو انتخاب کنید"; }
    if en == "Select a conversation on the left." { return "یک گفتگو از فهرست انتخاب کنید."; }
    if en == "Add a contact or start a group to begin." { return "برای شروع مخاطب بیفزایید یا گروه بسازید."; }
    if en == "No matching conversations" { return "گفتگویی یافت نشد"; }
    if en == "No unread chats" { return "گفتگوی خوانده‌نشده‌ای نیست"; }
    if en == "No group chats" { return "گفتگوی گروهی وجود ندارد"; }
    if en == "No pinned chats" { return "گفتگوی سنجاق‌شده‌ای نیست"; }
    if en == "No conversations yet" { return "هنوز گفتگویی وجود ندارد"; }
    if en == "Mark as read" { return "علامت به عنوان خوانده‌شده"; }
    if en == "Mark as unread" { return "علامت به عنوان خوانده‌نشده"; }
    if en == "Pin chat" { return "سنجاق گفتگو"; }
    if en == "Unpin chat" { return "برداشتن سنجاق گفتگو"; }
    if en == "Mute notifications" { return "بی‌صدا کردن اعلان‌ها"; }
    if en == "Unmute" { return "لغو بی‌صدا"; }
    if en == "Open chat" { return "باز کردن گفتگو"; }
    if en == "Delete chat" { return "حذف گفتگو"; }
    if en == "Muted" { return "بی‌صدا"; }
    if en == "Typing…" { return "در حال نوشتن…"; }
    if en == "Typing" { return "در حال نوشتن"; }
    if en == "New message" { return "پیام جدید"; }
    if en == "New messages" { return "پیام‌های جدید"; }
    if en == "[Draft] " { return "[پیش‌نویس] "; }
    if en == "[@All] " { return "[همه] "; }
    if en == "[@Me] " { return "[من] "; }
    if en == "Today" { return "امروز"; }
    if en == "Yesterday" { return "دیروز"; }
    if en == "Reply: " { return "پاسخ: "; }
    if en == "Replying to: " { return "در پاسخ به: "; }
    if en == "Editing message" { return "در حال ویرایش پیام"; }
    if en == "Pinned: " { return "سنجاق‌شده: "; }
    if en == "Notice: " { return "اعلان: "; }
    if en == "Announcement (collapsed) · Expand" { return "اعلان گروه (جمع‌شده) · باز کردن"; }
    if en == "Message recalled" { return "پیام بازپس گرفته شد"; }
    if en == "Chat History" { return "تاریخچه گفتگو"; }
    if en == "Chat history" { return "تاریخچه گفتگو"; }
    if en == "Chat history · " { return "تاریخچه گفتگو · "; }
    if en == "Chat History · " { return "تاریخچه گفتگو · "; }
    if en == " (edited)" { return " (ویرایش‌شده)"; }
    if en == "Sending…" { return "در حال ارسال…"; }
    if en == "Queued" { return "در صف ارسال"; }
    if en == "Failed" { return "ارسال ناموفق"; }
    if en == "Read" { return "خوانده شد"; }
    if en == "Sent" { return "ارسال شد"; }
    if en == "All read" { return "همه خواندند"; }
    if en == "Read " { return "خوانده‌شده "; }
    if en == "  ·  Read" { return "  ·  خوانده شد"; }
    if en == "· View ›" { return "· مشاهده"; }
    if en == "Load earlier messages" { return "بارگذاری پیام‌های قبلی"; }
    if en == "Loading…" { return "در حال بارگذاری…"; }
    if en == "Locating…" { return "در حال یافتن…"; }
    if en == "Selected " { return "انتخاب‌شده "; }
    if en == "Merge fwd" { return "ارسال ترکیبی"; }
    if en == "Sending " { return "در حال ارسال "; }
    if en == " messages" { return " پیام"; }
    if en == " members" { return " عضو"; }
    if en == " results" { return " نتیجه"; }
    if en == " new" { return " جدید"; }

    // Composer & tools
    if en == "Type a message (Enter to send)…" { return "پیام خود را بنویسید (Enter برای ارسال)…"; }
    if en == "Type a message (⌘ + Enter to send)…" { return "پیام خود را بنویسید (⌘ + Enter برای ارسال)…"; }
    if en == "Type a message (Ctrl + Enter to send)…" { return "پیام خود را بنویسید (Ctrl + Enter برای ارسال)…"; }
    if en == "Group is muted · Only owner and admins can send messages" { return "گروه بی‌صدا است · فقط مدیران می‌توانند پیام بفرستند"; }
    if en == "Emoticons" { return "ایموجی‌ها"; }
    if en == "Attach file" { return "پیوست فایل"; }
    if en == "Screenshot (⌃⇧⌘A · right-click hide window)" { return "اسکرین‌شات"; }
    if en == "Mention" { return "منشن"; }
    if en == "Photo" { return "تصویر"; }
    if en == "KChat File" { return "فایل KChat"; }
    if en == "Document" { return "سند"; }

    // Translation & Link Preview
    if en == "Translating…" { return "در حال ترجمه…"; }
    if en == "Translated by Zhipu GLM-4-Flash" { return "ترجمه‌شده توسط Zhipu GLM-4-Flash"; }
    if en == "Translated automatically" { return "ترجمه‌شده به‌صورت خودکار"; }
    if en == "Invalid Zhipu API Key · Retry" { return "کلید API ژیپو نامعتبر است · تلاش مجدد"; }
    if en == "Translation failed · Click to retry" { return "ترجمه ناموفق بود · برای تلاش مجدد کلیک کنید"; }
    if en == "Loading preview…" { return "در حال بارگذاری پیش‌نمایش…"; }

    // Emoji picker
    if en == "Emoji" { return "ایموجی"; }
    if en == "Search emoji" { return "جستجوی ایموجی"; }
    if en == "Recently used" { return "اخیر"; }
    if en == "Favorites" { return "علاقه‌مندی‌ها"; }
    if en == "Choose favorites" { return "انتخاب علاقه‌مندی‌ها"; }
    if en == "Results" { return "نتایج"; }
    if en == "All emoji" { return "همه ایموجی‌ها"; }

    // Settings tabs & controls
    if en == "Account" { return "حساب کاربری"; }
    if en == "Wallet" { return "کیف‌پول"; }
    if en == "General" { return "عمومی"; }
    if en == "Shortcuts" { return "میانبرها"; }
    if en == "Notifications" { return "اعلان‌ها"; }
    if en == "Network" { return "شبکه و ذخیره"; }
    if en == "Appearance" { return "ظاهر"; }
    if en == "Theme" { return "پوسته"; }
    if en == "Auto" { return "خودکار"; }
    if en == "System" { return "سیستم"; }
    if en == "Dark" { return "تیره"; }
    if en == "Light" { return "روشن"; }
    if en == "Font size" { return "اندازه فونت"; }
    if en == "Small" { return "کوچک"; }
    if en == "Standard" { return "معمولی"; }
    if en == "Large" { return "بزرگ"; }
    if en == "Compact list" { return "فهرست فشرده"; }
    if en == "Compact density" { return "فاصله کمتر بین پیام‌ها"; }
    if en == "Reduce motion" { return "کاهش انیمیشن"; }
    if en == "Accent color" { return "رنگ اصلی"; }
    if en == "Language" { return "زبان"; }
    if en == "Interface language" { return "زبان رابط کاربری"; }
    if en == "Defaults to your system locale." { return "به‌طور پیش‌فرض از زبان سیستم پیروی می‌کند."; }
    if en == "Layout & text direction" { return "جهت چیدمان و متن"; }
    if en == "Follows language automatically (RTL for Persian), or override manually." { return "به‌طور خودکار با زبان هماهنگ می‌شود (راست‌به‌چپ برای فارسی) یا دستی تنظیم کنید."; }
    if en == "LTR" { return "چپ به راست"; }
    if en == "RTL" { return "راست به چپ"; }
    if en == "Message Translation" { return "ترجمه پیام‌ها"; }
    if en == "Zhipu AI API Key (GLM-4-Flash, Free)" { return "کلید رایگان Zhipu AI (GLM-4-Flash)"; }
    if en == "Optional. Leave empty to use the built-in free translator, or paste a key from open.bigmodel.cn." { return "اختیاری. در صورت خالی بودن از مترجم رایگان داخلی استفاده می‌شود."; }
    if en == "Paste Zhipu API Key (optional)" { return "کلید API ژیپو را وارد کنید (اختیاری)"; }
    if en == "Zhipu translation API Key saved" { return "کلید ترجمه Zhipu ذخیره شد"; }
    if en == "Language set to follow system" { return "زبان روی حالت خودکار سیستم تنظیم شد"; }
    if en == "Display name" { return "نام نمایشی"; }
    if en == "Nickname" { return "نام مستعار"; }
    if en == "Profile photo" { return "تصویر پروفایل"; }
    if en == "Copy ID" { return "کپی شناسه"; }
    if en == "Saved messages" { return "پیام‌های ذخیره‌شده"; }
    if en == "Sign out" { return "خروج از حساب"; }
    if en == "Active devices" { return "دستگاه‌های فعال"; }
    if en == "Revoke others" { return "خروج از سایر دستگاه‌ها"; }
    if en == "Revoke" { return "لغو دسترسی"; }
    if en == "Current" { return "فعلی"; }
    if en == "Keyboard shortcuts" { return "میانبرهای صفحه‌کلید"; }
    if en == "Sending" { return "ارسال پیام"; }
    if en == "Notification sound" { return "صدای اعلان"; }
    if en == "Do Not Disturb" { return "مزاحم نشوید"; }
    if en == "App unread badge" { return "نشان خوانده‌نشده روی آیکون"; }
    if en == "Show message preview" { return "نمایش پیش‌نمایش پیام"; }
    if en == "Blocked users" { return "کاربران مسدودشده"; }
    if en == "Unblock" { return "رفع مسدودی"; }
    if en == "Gateway & Connection" { return "درگاه و اتصال"; }
    if en == "Updates & Feedback" { return "به‌روزرسانی و بازخورد"; }
    if en == "Check Updates" { return "بررسی به‌روزرسانی"; }
    if en == "Update Now" { return "به‌روزرسانی اکنون"; }
    if en == "Restart Now" { return "راه‌اندازی مجدد اکنون"; }
    if en == "Downloads" { return "دانلودها"; }

    // Contacts, Inspector & Modals
    if en == "Chat info" { return "اطلاعات گفتگو"; }
    if en == "Group info" { return "اطلاعات گروه"; }
    if en == "Group members" { return "اعضای گروه"; }
    if en == "Group name" { return "نام گروه"; }
    if en == "Group avatar" { return "تصویر گروه"; }
    if en == "Group notice" { return "اعلان گروه"; }
    if en == "Edit notice" { return "ویرایش اعلان"; }
    if en == "No notice" { return "بدون اعلان"; }
    if en == "Mute members" { return "بی‌صدا کردن اعضا"; }
    if en == "Clear history" { return "پاک کردن تاریخچه"; }
    if en == "Leave group" { return "خروج از گروه"; }
    if en == "Dissolve group" { return "انحلال گروه"; }
    if en == "Forward to" { return "ارسال به"; }
    if en == "Invite friends" { return "دعوت از دوستان"; }
    if en == "Search name or wallet" { return "جستجوی نام یا آدرس کیف‌پول"; }
    if en == "Owner" { return "مالک"; }
    if en == "Admin" { return "مدیر"; }
    if en == "Mute" { return "بی‌صدا"; }
    if en == "Kick" { return "حذف از گروه"; }
    if en == "Photos" { return "تصاویر"; }
    if en == "Files" { return "فایل‌ها"; }
    if en == "Links" { return "لینک‌ها"; }
    if en == "Message, sender or filename" { return "پیام، فرستنده یا نام فایل"; }
    if en == "No matching messages" { return "پیامی یافت نشد"; }
    if en == "Edit Profile" { return "ویرایش پروفایل"; }
    if en == "Add Friend" { return "افزودن دوست"; }
    if en == "Read receipts" { return "رسید خوانده‌شدن"; }
    if en == "Read" { return "خوانده‌شده"; }
    if en == "Reactions" { return "واکنش‌ها"; }
    if en == "Loading image…" { return "در حال بارگذاری تصویر…"; }
    if en == "Close (Esc)" { return "بستن (Esc)"; }
    if en == "Previous (←)" { return "قبلی (←)"; }
    if en == "Next (→)" { return "بعدی (→)"; }
    if en == "Zoom out (-)" { return "کوچک‌نمایی (-)"; }
    if en == "Zoom in (+)" { return "بزرگ‌نمایی (+)"; }
    if en == "Rotate 90° (R)" { return "چرخش ۹۰ درجه (R)"; }
    if en == "Copy image (⌘C)" { return "کپی تصویر (⌘C)"; }
    if en == "Save to Downloads (⌘S)" { return "ذخیره در دانلودها (⌘S)"; }
    if en == "No pending requests" { return "درخواست معلقی وجود ندارد"; }
    if en == "Select a contact or group to view details." { return "مخاطب یا گروهی را برای مشاهده جزئیات انتخاب کنید."; }
    if en == "All members" { return "همه اعضا"; }
    if en == "No files" { return "فایلی وجود ندارد"; }
    if en == "Choose attachment" { return "انتخاب فایل پیوست"; }
    if en == "Screen Recording Permission" { return "مجوز ضبط صفحه"; }
    if en == "Open Settings" { return "باز کردن تنظیمات"; }
    // Voice Input
    if en == "Voice input (Hold Fn or ⌘D)" { return "ورودی صوتی (نگه‌داشتن Fn یا ⌘D)"; }
    if en == "Voice input (Hold Ctrl+D)" { return "ورودی صوتی (نگه‌داشتن Ctrl+D)"; }
    if en == "Starting…" { return "در حال شروع…"; }
    if en == "Listening…" { return "در حال گوش دادن…"; }
    if en == "Transcribing…" { return "در حال تبدیل به متن…"; }
    if en == "Hold to talk, release to transcribe" { return "برای صحبت نگه‌دارید، رها کنید تا متن شود"; }
    if en == "No speech recognized" { return "گفتاری شناسایی نشد"; }
    if en == "Voice Input" { return "ورودی صوتی"; }
    if en == "Speech engine" { return "موتور تشخیص گفتار"; }
    if en == "Uses Zhipu GLM-ASR when API Key is set, or built-in macOS Speech offline." { return "در صورت تنظیم کلید ژیپو از GLM-ASR یا از تشخیص گفتار سیستم استفاده می‌کند."; }
    if en == "System" { return "سیستم"; }
    if en == "Zhipu ASR" { return "ژیپو ASR"; }
    if en == "Microphone" { return "میکروفون"; }
    if en == "System default" { return "پیش‌فرض سیستم"; }
    if en == "Select audio input device for voice-to-text dictation." { return "دستگاه ورودی صدا را برای تبدیل گفتار به متن انتخاب کنید."; }
    if en == "Stop & transcribe" { return "توقف و تبدیل به متن"; }
    if en == "Cancel voice input" { return "لغو ورودی صوتی"; }
    // Pre-send composer translation
    if en == "Translate before sending (⇧⌘T)" { return "ترجمه پیش از ارسال (⇧⌘T)"; }
    if en == "Translate before sending (Ctrl+Shift+T)" { return "ترجمه پیش از ارسال (Ctrl+Shift+T)"; }
    if en == "Bilingual" { return "دوزبانه"; }
    if en == "Replace" { return "جایگزینی"; }
    if en == "Send translated" { return "ارسال ترجمه"; }
    if en == "Type a message first to translate" { return "ابتدا پیامی برای ترجمه بنویسید"; }
    if en == "Retry" { return "تلاش مجدد"; }
    // Aster-style speech models & voice translation
    if en == "Speech models" { return "مدل‌های گفتار"; }
    if en == "Download a speech model first to enable voice input" { return "ابتدا یک مدل گفتار دانلود کنید تا ورودی صوتی فعال شود"; }
    if en == "Download" { return "دانلود"; }
    if en == "Remove" { return "حذف"; }
    if en == "Use" { return "استفاده"; }
    if en == "In use" { return "در حال استفاده"; }
    if en == "Downloading…" { return "در حال دانلود…"; }
    if en == "Download cancelled" { return "دانلود لغو شد"; }
    if en == "Speech model ready" { return "مدل گفتار آماده است"; }
    if en == "Speech model removed" { return "مدل گفتار حذف شد"; }
    if en == "Auto-translate voice" { return "ترجمه خودکار گفتار"; }
    if en == "Translate" { return "ترجمه"; }
    if en == "99 languages (incl. ZH / EN / FA)" { return "۹۹ زبان (شامل فارسی / انگلیسی / چینی)"; }
    // Settings categories & section groups
    if en == "Profile" { return "پروفایل"; }
    if en == "Security & Devices" { return "امنیت و دستگاه‌ها"; }
    if en == "Preferences" { return "ترجیحات"; }
    if en == "Language & Translation" { return "زبان و ترجمه"; }
    if en == "Voice & Audio" { return "صدا و گفتار"; }
    if en == "General & Appearance" { return "عمومی و ظاهر"; }
    if en == "Translation & Voice" { return "ترجمه و صدا"; }
    if en == "Direction" { return "جهت چینش"; }
    if en == "Font Size" { return "اندازه قلم"; }
    if en == "Small" { return "کوچک"; }
    if en == "Standard" { return "استاندارد"; }
    if en == "Large" { return "بزرگ"; }
    if en == "Notifications & Privacy" { return "اعلان‌ها و حریم خصوصی"; }
    if en == "Network & Storage" { return "شبکه و حافظه"; }
    if en == "About KChat" { return "درباره KChat"; }
    if en == "Reading & Motion" { return "خواندن و انیمیشن"; }
    if en == "Privacy & Blocked" { return "حریم خصوصی و مسدودها"; }
    if en == "Local Storage" { return "حافظه محلی"; }
    if en == "Version & Updates" { return "نسخه و به‌روزرسانی"; }
    if en == "Feedback" { return "بازخورد"; }
    if en == "Content" { return "محتوا"; }
    if en == "Voice input" { return "ورودی صوتی"; }
    if en == "Translate draft" { return "ترجمه پیش‌نویس"; }

    // Activity / WeChat-style Subscription Feed (Desktop + Mobile)
    if en == "Activity" { return "فید"; }
    if en == "Feed" { return "فید"; }
    if en == "Subscriptions" { return "اشتراک‌ها"; }
    if en == "Official feeds & engineering updates" { return "کانال‌های رسمی و گزارش‌های مهندسی"; }
    if en == "Refresh" { return "به‌روزرسانی"; }
    if en == "Refreshing…" { return "در حال به‌روزرسانی…"; }
    if en == "Sources" { return "منابع"; }
    if en == "Manage sources" { return "مدیریت منابع"; }
    if en == "Subscribed accounts" { return "حساب‌های دنبال‌شده"; }
    if en == "All feeds" { return "همه فیدها"; }
    if en == "Updated " { return "به‌روزرسانی "; }
    if en == "Waiting for first sync" { return "در انتظار نخستین همگام‌سازی"; }
    if en == " articles" { return " مطلب"; }
    if en == "Read original" { return "اصل مطلب"; }
    if en == "View repo" { return "مشاهده مخزن"; }
    if en == "Open" { return "باز کردن"; }
    if en == "comments" { return "دیدگاه"; }
    if en == "Hacker News" { return "هکر نیوز"; }
    if en == "GitHub Trending" { return "ترند گیت‌هاب"; }
    if en == "Today's trending" { return "ترندهای امروز"; }
    if en == "Connect an X feed URL in Sources to see X updates." { return "برای نمایش پست‌های X، نشانی فید را در منابع تنظیم کنید."; }
    if en == "Translating…" { return "در حال ترجمه…"; }
    if en == "Translation failed" { return "ترجمه ناموفق بود"; }
    if en == "Show all" { return "نمایش همه"; }
    if en == "Clear filter" { return "پاک کردن فیلتر"; }
    if en == "No activity yet" { return "هنوز مطلبی نیست"; }
    if en == "Could not load feed" { return "بارگذاری فید ناموفق بود"; }
    if en == "No matching articles" { return "مطلبی با این فیلتر یافت نشد"; }
    if en == "Try selecting another subscribed source." { return "منبع اشتراکی دیگری را انتخاب کنید."; }
    if en == "Try again" { return "تلاش مجدد"; }
    if en == "X source" { return "منبع X"; }
    if en == "Notify" { return "اعلان"; }
    if en == "Every " { return "هر "; }
    if en == " min" { return " دقیقه"; }
    if en == "GitHub feed URL" { return "آدرس فید GitHub"; }
    if en == "X RSS / API feed URL" { return "آدرس فید RSS/API برای X"; }
    if en == "Configured by gateway admin or public RSS URL" { return "توسط مدیر درگاه یا آدرس عمومی RSS تنظیم می‌شود"; }
    if en == "Feed preferences saved" { return "تنظیمات اشتراک ذخیره شد"; }
    if en == "GitHub is ready. Add a public X RSS/API URL in Sources." { return "GitHub آماده است. آدرس عمومی X را در منابع اضافه کنید."; }
    if en == "Enable at least one source in Sources." { return "حداقل یک منبع را در تنظیمات منابع فعال کنید."; }
    if en == "No feed source is configured." { return "هنوز هیچ منبعی پیکربندی نشده است."; }
    if en == "Tap Refresh to fetch latest updates" { return "برای دریافت آخرین مطالب، به‌روزرسانی را بزنید"; }
    if en == "Powered by free translation" { return "پشتیبانی‌شده توسط مترجم رایگان"; }

    return en;
}
