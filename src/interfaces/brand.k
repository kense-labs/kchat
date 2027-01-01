// Native toolbar and menu vector artwork in a 24-point coordinate system.
namespace brand;

import math;
import kgpui;
import kgpui.desktop;
import src.interfaces.theme;

const HEAT_BTN_KEY: i64 = 15001;
const HEAT_BTN_W:   i64 = 248;
const HEAT_BTN_H:   i64 = 46;
const HEAT_PAD:     i64 = 14;
const HEAT_TEX_W:   i64 = 276;
const HEAT_TEX_H:   i64 = 74;

const AUTH_BG_KEY:    i64 = 15002;
const AUTH_BG_W:      i64 = 320;
const AUTH_BG_H:      i64 = 200;

const ICON_IDS = [
    160, 170, 550, 551, 552, 553, 554, 555, 556, 557, 558, 559, 111, 112,
    202, 311, 102, 103, 117, 104, 105, 106, 107, 210, 224, 227,
    243, 247, 248, 249, 2468, 2469, 250, 252, 24040, 24041, 24042, 2701,
    3060, 3061, 3065, 3066, 3067,
    // Action menu & utility vector icons (901..972)
    901, 902, 903, 904, 905, 906, 907, 908,
    909, 910, 911, 912, 913, 914, 915, 916,
    917, 918, 919, 920, 921, 922, 923, 924,
    925, 926, 927, 928, 929, 930, 931, 932,
    933, 934, 935, 936, 937, 938, 939, 940,
    941, 942, 943, 944, 945, 946, 947, 948,
    949, 950, 951, 952, 953, 954, 955, 956,
    957, 958, 959, 960, 961, 962, 963, 964,
    965, 966, 967, 968, 969, 970, 971, 972, 973, 974,
];

fn path_data(id: i64) -> const u8[:] {
    // Globe (language) & industry-standard 6-tooth gearshape (Settings / API settings)
    if id == 160 || id == 556 { return "M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12ZM2 12H22M12 2Q17 12 12 22Q7 12 12 2Z"; }
    if id == 558 { return "M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12ZM12 16V11.5M12 8V8.5"; }
    if id == 170 || id == 105 { return "M9.42 5.28Q10.10 4.64 10.30 2.35Q12.00 1.90 13.70 2.35Q13.90 4.64 14.58 5.28Q15.55 5.85 16.53 6.40Q17.42 6.67 19.51 5.70Q20.75 6.95 21.21 8.65Q19.32 9.97 19.11 10.87Q19.10 12.00 19.11 13.13Q19.32 14.03 21.21 15.35Q20.75 17.05 19.51 18.30Q17.42 17.33 16.53 17.60Q15.55 18.15 14.58 18.72Q13.90 19.36 13.70 21.65Q12.00 22.10 10.30 21.65Q10.10 19.36 9.42 18.72Q8.45 18.15 7.47 17.60Q6.58 17.33 4.49 18.30Q3.25 17.05 2.79 15.35Q4.68 14.03 4.89 13.13Q4.90 12.00 4.89 10.87Q4.68 9.97 2.79 8.65Q3.25 6.95 4.49 5.70Q6.58 6.67 7.47 6.40Q8.45 5.85 9.42 5.28ZM15 12A3 3 0 1 1 9 12A3 3 0 1 1 15 12Z"; }
    if id == 3060 { return "M3 6H21M6 12H18M10 18H14"; }
    if id == 208 || id == 905 { return "M15 4L20 9L16 13L17 17L13 13L6 20L11 13L7 9L11 10Z"; }
    if id == 554 { return "M18 8A6 6 0 1 0 6 8V15L3 18H21L18 15ZM10 21H14"; }
    if id == 555 { return "M4 6H20V10H4ZM4 14H20V18H4ZM7 8H7.5M7 16H7.5"; }
    // ActivityBar top Search button (KStack shell search).
    if id == 111 { return "M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10ZM15 15L22 22"; }
    // ActivityBar Theme toggle (Sun in light mode; Moon rendered for dark variant in load_icons).
    if id == 112 { return "M16 12A4 4 0 1 1 8 12A4 4 0 1 1 16 12ZM12 2.5V4.8M12 19.2V21.5M4.8 12H2.5M21.5 12H19.2M5.4 5.4L7.0 7.0M17.0 17.0L18.6 18.6M18.6 5.4L17.0 7.0M7.0 17.0L5.4 18.6"; }
    if id == 3061 || id == 902 { return "M14 8A4 4 0 1 1 6 8A4 4 0 1 1 14 8ZM2 20C2 12 18 12 18 20ZM17 10H23M20 7V13"; }
    if id == 3065 { return "M5 9L12 16L19 9"; }
    if id == 3066 || id == 3067 { return "M9 5L16 12L9 19"; }
    if id == 2701 {
        return "M8 12H16M12 8V16M5 1.5H19Q22.5 1.5 22.5 5V19Q22.5 22.5 19 22.5H5Q1.5 22.5 1.5 19V5Q1.5 1.5 5 1.5Z";
    }
    if id == 249 {
        return "M16 12A4 4 0 1 1 8 12A4 4 0 1 1 16 12ZM16 8V13.5C16 15.8 18 16.5 19.8 15.5C21.5 14.5 22 12 21.5 9.5C20.5 4.8 16.5 2 11.8 2C6.4 2 2 6.4 2 11.8C2 17.4 6.5 22 12.2 22C15 22 17.2 21.2 19 19.8";
    }
    if id == 553 { return "M15 6V18A3 3 0 1 0 18 15H6A3 3 0 1 0 9 18V6A3 3 0 1 0 6 9H18A3 3 0 1 0 15 6Z"; }
    if id == 550 { return "M17 7A5 5 0 1 1 7 7A5 5 0 1 1 17 7ZM3 21C3 11 21 11 21 21Z"; }
    if id == 551 { return "M12 2L21 6V11Q21 18 12 22Q3 18 3 11V6ZM8 12L11 15L16 9"; }
    if id == 552 { return "M3 6H8M12 6H21M3 12H14M18 12H21M3 18H6M10 18H21M12 6A2 2 0 1 1 8 6A2 2 0 1 1 12 6ZM18 12A2 2 0 1 1 14 12A2 2 0 1 1 18 12ZM10 18A2 2 0 1 1 6 18A2 2 0 1 1 10 18Z"; }
    if id == 102 { return "M6 19C0 16 0 4 12 4C25 4 25 20 12 20L9 19.6L5 22Z"; }
    if id == 103 { return "M13 7A4 4 0 1 1 5 7A4 4 0 1 1 13 7ZM1 20C1 12 17 12 17 20ZM16 8H23M17 12H22M19 16H22"; }
    if id == 559 || id == 117 { return "M2 7L12 2L22 7L12 12ZM2 12L12 17L22 12M2 17L12 22L22 17"; }
    if id == 104 { return "M12 4V15M7.5 10.5L12 15L16.5 10.5M5 19H19"; }
    if id == 106 { return "M20 12A8 8 0 1 1 17.4 6.2M20 4V9H15"; }
    if id == 107 { return "M3 6.5Q3 4.5 5 4.5H18Q20 4.5 20 6.5V8H20.5Q22 8 22 9.5V17.5Q22 19.5 20 19.5H5Q3 19.5 3 17.5ZM3 8H20M16.8 13.75A1.3 1.3 0 1 1 14.2 13.75A1.3 1.3 0 1 1 16.8 13.75Z"; }
    if id == 24042 { return "M12 21L3 12C-1 5 6 0 12 6C18 0 25 5 21 12Z"; }
    if id == 202 || id == 311 || id == 24040 || id == 916 { return "M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10ZM15 15L22 22"; }
    if id == 210 { return "M12 6V18M6 12H18"; }
    if id == 224 { return "M18 11A7 7 0 1 1 4 11A7 7 0 1 1 18 11ZM16.65 16.65L21 21"; }
    if id == 247 { return "M2 6Q2 4 4 4H9L12 7H20Q22 7 22 9V18Q22 20 20 20H4Q2 20 2 18ZM2 10H22"; }
    if id == 248 { return "M9 6A3 3 0 1 1 3 6A3 3 0 1 1 9 6ZM9 18A3 3 0 1 1 3 18A3 3 0 1 1 9 18ZM20 4L8.1 15.9M14.5 14.5L20 20M8.1 8.1L12 12"; }
    // Voice message and dictation have distinct silhouettes at toolbar size.
    if id == 2469 { return "M5 3H19Q22 3 22 6V18Q22 21 19 21H5Q2 21 2 18V6Q2 3 5 3ZM2 17L8 11L13 16L16 13L22 19M17 8A2 2 0 1 1 13 8A2 2 0 1 1 17 8Z"; }
    if id == 2468 { return "M21.5 12A9.5 9.5 0 1 1 2.5 12A9.5 9.5 0 1 1 21.5 12ZM8 11Q9 12 8 13M10.6 9Q13 12 10.6 15M13.3 6.8Q17.6 12 13.3 17.2"; }
    // 250 / 557: Microphone (WeChat / KCode voice dictation & Voice settings)
    if id == 250 || id == 557 { return "M12 2.5A3.2 3.2 0 0 1 15.2 5.7V11.3A3.2 3.2 0 0 1 8.8 11.3V5.7A3.2 3.2 0 0 1 12 2.5ZM5.5 11.2A6.5 6.5 0 0 0 18.5 11.2M12 17.7V21.5M8.5 21.5H15.5"; }
    if id == 252 { return "M5 3H19Q21 3 21 5V19Q21 21 19 21H5Q3 21 3 19V5Q3 3 5 3ZM3 8Q12 13 21 8M14 11A2 2 0 1 1 10 11A2 2 0 1 1 14 11Z"; }
    if id == 227 { return "M7.65 12A1.65 1.65 0 1 1 4.35 12A1.65 1.65 0 1 1 7.65 12ZM13.65 12A1.65 1.65 0 1 1 10.35 12A1.65 1.65 0 1 1 13.65 12ZM19.65 12A1.65 1.65 0 1 1 16.35 12A1.65 1.65 0 1 1 19.65 12Z"; }
    // Menu & action vector icons (901..916)
    // 901: New group (two users)
    if id == 901 { return "M12 8A3.5 3.5 0 1 1 5 8A3.5 3.5 0 1 1 12 8ZM2 19.5C2 14.2 15 14.2 15 19.5M18 9.2A2.8 2.8 0 1 1 15 6.4M16.5 14.5C19.8 14.8 22 16.5 22 19.5"; }
    // 903: Saved / Bookmark ribbon
    if id == 903 { return "M6 4H18V20L12 15.8L6 20Z"; }
    // 904: Mark read / unread (circle check)
    if id == 904 { return "M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12ZM8.5 12.2L11 14.8L15.8 9.6"; }
    // 906: Mute notifications (bell with slash)
    if id == 906 { return "M3 3L21 21M7 10V14L5 17H14M8.5 5.6Q15.5 2 17.5 9V13.5M10 20H14"; }
    // 907: Open chat (speech bubble)
    if id == 907 { return "M5 5H19Q21 5 21 7V15Q21 17 19 17H10L6 20.5V17H5Q3 17 3 15V7Q3 5 5 5Z"; }
    // 908: Delete (trash can)
    if id == 908 { return "M4 6.5H20M9.5 6.5V4.2H14.5V6.5M6.5 6.5L7.4 19.5H16.6L17.5 6.5M10.2 10.5V16M13.8 10.5V16"; }
    // 909: Copy (overlapping sheets)
    if id == 909 { return "M9 9H19V19H9ZM5 15H4V5H14V6"; }
    // 910: Quote / Reply (left curved arrow)
    if id == 910 { return "M9 7L4 12L9 17M4 12H15Q20 12 20 17V18.5"; }
    // 911: Forward (right curved arrow)
    if id == 911 { return "M15 7L20 12L15 17M20 12H9Q4 12 4 17V18.5"; }
    // 912: Multi-select (checked box + lines)
    if id == 912 { return "M4 5H10V11H4ZM5.6 8L7.2 9.5L9.2 6.8M13 8H20M4 15H10V20H4ZM13 17.5H20"; }
    // 913: Edit (pencil)
    if id == 913 { return "M4 20H8L19 9L15 5L4 16ZM13.5 6.5L17.5 10.5"; }
    // 914: Recall / Undo (counter-clockwise arc + head)
    if id == 914 { return "M5 9H14.5Q20 9 20 14Q20 19 14.5 19H9M8.5 5.5L5 9L8.5 12.5"; }
    // 915: Alert sound (speaker + waves)
    if id == 915 { return "M4 9.5H8L13 5.5V18.5L8 14.5H4ZM16.5 9.2Q18.8 12 16.5 14.8M19 6.8Q22.5 12 19 17.2"; }
    // 917: Rotate 90° clockwise (image viewer)
    if id == 917 { return "M20 12A8 8 0 1 1 17.4 6.2M20 4V9H15"; }
    // 918: Download / Save (image viewer)
    if id == 918 { return "M12 4V15M7.5 10.5L12 15L16.5 10.5M5 19H19"; }
    // 919: Translate (Lucide-style Languages glyph)
    if id == 919 { return "M4 7.5H14M9 4.5V7.5M5.5 7.5Q7 12.8 12.5 15M11.5 7.5Q9.8 12.5 5 15M13 19.5L16.8 10.5L20.5 19.5M14.3 16.5H19.2"; }
    // 920..924: Geometrically centered UI control glyphs (Close ×, Minus −, Plus +, Chevron ‹, Chevron ›)
    if id == 920 { return "M6.5 6.5L17.5 17.5M17.5 6.5L6.5 17.5"; }
    if id == 921 { return "M5.5 12H18.5"; }
    if id == 922 { return "M12 5.5V18.5M5.5 12H18.5"; }
    if id == 923 { return "M14.5 6L8.5 12L14.5 18"; }
    if id == 924 { return "M9.5 6L15.5 12L9.5 18"; }
    // 925: Crisp read/sent checkmark; 926: Bold white checkmark for badges/dots
    if id == 925 { return "M4.5 12.8L9.5 17.8L19.5 6.8"; }
    if id == 926 { return "M5 12.6L9.8 17.4L19 7"; }
    // 927: Locate / Crosshair target (Jump to message)
    if id == 927 { return "M12 3V6.5M12 17.5V21M3 12H6.5M17.5 12H21M18 12A6 6 0 1 1 6 12A6 6 0 1 1 18 12Z"; }
    // 928: Send / Paper plane
    if id == 928 { return "M21 3L10 14M21 3L14.5 21L10 14L3 9.5Z"; }
    // 929: Replace / Swap arrows
    if id == 929 { return "M4 9H19M15 5L19 9L15 13M20 15H5M9 11L5 15L9 19"; }
    // 930: History / Clock
    if id == 930 { return "M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12ZM12 7V12L15.5 14"; }
    // 931: Log out / Leave group
    if id == 931 { return "M9 21H5Q3 21 3 19V5Q3 3 5 3H9M16 17L21 12L16 7M21 12H9"; }
    // 932: Block / Ban circle-slash
    if id == 932 { return "M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12ZM5.6 5.6L18.4 18.4"; }
    // 933: Shield / Permission
    if id == 933 { return "M12 2.5L20 6V11.5Q20 18 12 21.5Q4 18 4 11.5V6Z"; }
    // 934: Smile / Reactions
    if id == 934 { return "M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12ZM8.5 9.5V10.5M15.5 9.5V10.5M8 14.5Q12 18.5 16 14.5"; }
    // 935: Microphone (Settings Voice section)
    if id == 935 { return "M12 2.5A3.2 3.2 0 0 1 15.2 5.7V11.3A3.2 3.2 0 0 1 8.8 11.3V5.7A3.2 3.2 0 0 1 12 2.5ZM5.5 11.2A6.5 6.5 0 0 0 18.5 11.2M12 17.7V21.5M8.5 21.5H15.5"; }
    // 936: Horizontal ellipsis (More actions ···)
    if id == 936 { return "M6.2 12A1.2 1.2 0 1 1 3.8 12A1.2 1.2 0 1 1 6.2 12ZM13.2 12A1.2 1.2 0 1 1 10.8 12A1.2 1.2 0 1 1 13.2 12ZM20.2 12A1.2 1.2 0 1 1 17.8 12A1.2 1.2 0 1 1 20.2 12Z"; }
    // 937: Thumbs-up quick reaction
    if id == 937 { return "M7 11V20H4Q3 20 3 19V12Q3 11 4 11ZM7 11L11.2 3.8Q12 2.5 13.4 3.2Q14.5 3.8 14.2 5.4L13.2 9.5H19Q21 9.5 20.6 11.6L19.4 18.2Q19.1 20 17.2 20H7"; }
    // 938: Repository source badge. 939: X source badge. 940: Back-to-top arrow (FAB).
    if id == 938 { return "M5 3H19Q21 3 21 5V19Q21 21 19 21H5Q3 21 3 19V5Q3 3 5 3ZM7 7H17V10H7ZM7 12H17V14H7ZM7 16H13V18H7Z"; }
    if id == 939 { return "M5 4L19 20M19 4L5 20M8 4H5L16 20H19Z"; }
    if id == 940 { return "M12 19V5M6 11L12 5L18 11"; }
    // 941: Sidebar left panel (collapse/expand). 942: Inspector right panel.
    if id == 941 { return "M4 4H20Q21 4 21 5V19Q21 20 20 20H4Q3 20 3 19V5Q3 4 4 4ZM9 4V20"; }
    if id == 942 { return "M4 4H20Q21 4 21 5V19Q21 20 20 20H4Q3 20 3 19V5Q3 4 4 4ZM15 4V20"; }
    // 943: Git branch / Fork. 944: Split pane (2 columns).
    if id == 943 { return "M9.2 6.8A2.2 2.2 0 1 1 4.8 6.8A2.2 2.2 0 1 1 9.2 6.8ZM9.2 17.2A2.2 2.2 0 1 1 4.8 17.2A2.2 2.2 0 1 1 9.2 17.2ZM19.2 7.8A2.2 2.2 0 1 1 14.8 7.8A2.2 2.2 0 1 1 19.2 7.8ZM7 9V15M17 10Q17 15.2 9.2 16.5"; }
    if id == 944 { return "M4 4H20Q21 4 21 5V19Q21 20 20 20H4Q3 20 3 19V5Q3 4 4 4ZM12 4V20"; }
    // 945: Archive box. 946: Settings gear.
    if id == 945 { return "M3 5H21V9H3ZM5 9V18.5Q5 20 6.5 20H17.5Q19 20 19 18.5V9M9.5 13H14.5"; }
    if id == 946 { return "M15.4 12A3.4 3.4 0 1 1 8.6 12A3.4 3.4 0 1 1 15.4 12ZM10.4 3H13.6L14.2 5.4L15.7 6.3L18.1 5.6L19.7 8.4L17.9 10.1V13.9L19.7 15.6L18.1 18.4L15.7 17.7L14.2 18.6L13.6 21H10.4L9.8 18.6L8.3 17.7L5.9 18.4L4.3 15.6L6.1 13.9V10.1L4.3 8.4L5.9 5.6L8.3 6.3L9.8 5.4Z"; }
    // 947: Folder / Files. 948: Terminal / PTY.
    if id == 947 { return "M3 6.5Q3 5 4.5 5H9.5L11.5 7.5H19.5Q21 7.5 21 9V17.5Q21 19 19.5 19H4.5Q3 19 3 17.5Z"; }
    if id == 948 { return "M4 5H20Q21 5 21 6V18Q21 19 20 19H4Q3 19 3 18V6Q3 5 4 5ZM7.5 9.5L10.5 12L7.5 14.5M12.5 14.5H16.5"; }
    // 949: Sparkles / AI skills. 950: Sliders / Reasoning effort.
    if id == 949 { return "M11 3L12.7 8.4L18 10L12.7 11.6L11 17L9.3 11.6L4 10L9.3 8.4ZM17.8 14.2L18.6 16.6L21 17.4L18.6 18.2L17.8 20.6L17 18.2L14.6 17.4L17 16.6Z"; }
    if id == 950 { return "M4 7H8.5M13.5 7H20M13 7A2 2 0 1 1 9 7A2 2 0 1 1 13 7ZM4 17H12.5M17.5 17H20M17 17A2 2 0 1 1 13 17A2 2 0 1 1 17 17Z"; }
    // 951: Diff / Code changes. 952: Briefcase emblem. 953: Agent chip (CPU). 954: Chevron down.
    if id == 951 { return "M6 3H14L19 8V19Q19 21 17 21H6Q4 21 4 19V5Q4 3 6 3ZM9 11H15M12 8V14M9 17H15"; }
    if id == 952 { return "M4 7.5H20Q22 7.5 22 9.5V18Q22 20 20 20H4Q2 20 2 18V9.5Q2 7.5 4 7.5ZM8.5 7.5V5.5Q8.5 3.8 10.2 3.8H13.8Q15.5 3.8 15.5 5.5V7.5M2.5 12.6Q12 15.0 21.5 12.6"; }
    if id == 953 { return "M7 7H17V17H7ZM10 10H14V14H10ZM9.5 3.5V7M14.5 3.5V7M9.5 17V20.5M14.5 17V20.5M3.5 9.5H7M3.5 14.5H7M17 9.5H20.5M17 14.5H20.5"; }
    if id == 954 { return "M6 9L12 15L18 9"; }
    // 955: Pin. 956: Paperclip attach. 957: Parent dir corner-up. 958: Chevron right small.
    if id == 955 { return "M12 17V22M8 4H16L15 10L18 13V15H6V13L9 10Z"; }
    if id == 956 { return "M18 10L11 17A3.5 3.5 0 0 1 6 12L14 4A2.2 2.2 0 0 1 17 7L9.5 14.5A1 1 0 0 1 8 13L15 6"; }
    if id == 957 { return "M9 14L4 9L9 4M4 9H15Q20 9 20 14V20"; }
    if id == 958 { return "M9 6L15 12L9 18"; }
    // 959: Code file. 960: Plan list. 961: Stop square. 962: Git commit.
    if id == 959 { return "M6 3H14L19 8V19Q19 21 17 21H6Q4 21 4 19V5Q4 3 6 3ZM14 3V8H19"; }
    if id == 960 { return "M9 6H20M9 12H20M9 18H20M4.5 6H5.2M4.5 12H5.2M4.5 18H5.2"; }
    if id == 961 { return "M7 7H17V17H7Z"; }
    if id == 962 { return "M15.5 12A3.5 3.5 0 1 1 8.5 12A3.5 3.5 0 1 1 15.5 12ZM3 12H8.5M15.5 12H21"; }
    // 963: Open/jump file. 964: Clear/trash. 965: Access lock. 966: Display filter options.
    if id == 963 { return "M14 4H20V10M20 4L11 13M18 14V19Q18 20 17 20H5Q4 20 4 19V7Q4 6 5 6H10"; }
    if id == 964 { return "M4 6.5H20M9.5 6.5V4.2H14.5V6.5M6.5 6.5L7.4 19.5H16.6L17.5 6.5"; }
    if id == 965 { return "M6 11H18Q19.5 11 19.5 12.5V19Q19.5 20.5 18 20.5H6Q4.5 20.5 4.5 19V12.5Q4.5 11 6 11ZM8 11V7.5A4 4 0 0 1 16 7.5V11"; }
    // 967: OpenAI / Codex official knot. 968: Git branch. 969: Diff. 970: More. 971: Shield.
    // 972: Claude official 12-ray sunburst. 973: DeepSeek Harness (DSH) whale silhouette. 974: Search loupe.
    if id == 967 { return "M9.205 8.658V6.398C9.205 6.208 9.277 6.065 9.443 5.97L13.986 3.354C14.605 2.997 15.342 2.831 16.103 2.831C18.957 2.831 20.765 5.043 20.765 7.397C20.765 7.564 20.765 7.754 20.741 7.944L16.031 5.185C15.77 5.03 15.436 5.03 15.175 5.185L9.205 8.658ZM19.814 17.458V12.06C19.814 11.727 19.671 11.49 19.385 11.323L13.415 7.85L15.365 6.732C15.508 6.649 15.698 6.649 15.841 6.732L20.384 9.349C21.693 10.11 22.573 11.727 22.573 13.297C22.573 15.105 21.503 16.77 19.813 17.46ZM7.802 12.703L5.852 11.561C5.685 11.466 5.613 11.323 5.613 11.133V5.899C5.613 3.354 7.563 1.427 10.204 1.427C11.204 1.427 12.131 1.76 12.916 2.355L8.23 5.067C7.945 5.233 7.802 5.471 7.802 5.804V12.702ZM12 15.128L9.205 13.558V10.228L12 8.658L14.795 10.228V13.558L12 15.128ZM13.796 22.358C12.796 22.358 11.869 22.026 11.084 21.431L15.77 18.719C16.055 18.553 16.198 18.315 16.198 17.982V11.084L18.172 12.226C18.339 12.321 18.41 12.464 18.41 12.654V17.887C18.41 20.432 16.436 22.359 13.796 22.359ZM8.159 17.055L3.615 14.438C2.307 13.677 1.427 12.06 1.427 10.49C1.427 8.682 2.497 7.017 4.21 6.327V11.75C4.21 12.083 4.353 12.321 4.638 12.488L10.585 15.937L8.635 17.055C8.492 17.138 8.302 17.138 8.159 17.055ZM7.897 20.955C5.209 20.955 3.235 18.934 3.235 16.436C3.235 16.246 3.259 16.056 3.282 15.866L7.968 18.576C8.254 18.743 8.539 18.743 8.824 18.576L14.794 15.128V17.388C14.794 17.578 14.724 17.721 14.557 17.816L10.014 20.432C9.395 20.789 8.658 20.955 7.897 20.955ZM13.796 23.785C16.65 23.785 19.04 21.74 19.623 19.029C22.287 18.339 24 15.84 24 13.296C24 11.631 23.287 10.014 22.002 8.848C22.121 8.348 22.192 7.849 22.192 7.35C22.192 3.949 19.433 1.403 16.246 1.403C15.604 1.403 14.986 1.498 14.366 1.713C13.27 0.62 11.79 0 10.205 0C7.35 0 4.96 2.045 4.378 4.757C1.713 5.447 0 7.945 0 10.49C0 12.156 0.713 13.773 1.998 14.938C1.879 15.438 1.808 15.938 1.808 16.437C1.808 19.838 4.567 22.383 7.754 22.383C8.396 22.383 9.014 22.288 9.634 22.074C10.73 23.167 12.21 23.787 13.796 23.787Z"; }
    if id == 968 { return "M6 7V17M6 14C6 9 18 15 18 7M8.5 4.5A2.5 2.5 0 1 1 3.5 4.5A2.5 2.5 0 1 1 8.5 4.5ZM20.5 4.5A2.5 2.5 0 1 1 15.5 4.5A2.5 2.5 0 1 1 20.5 4.5ZM8.5 19.5A2.5 2.5 0 1 1 3.5 19.5A2.5 2.5 0 1 1 8.5 19.5Z"; }
    if id == 969 { return "M5 3H19V21H5ZM9 9H15M12 6V12M9 16H15"; }
    if id == 970 { return "M4 12H5M11.5 12H12.5M19 12H20"; }
    if id == 971 { return "M12 2L20 5V11Q20 18 12 22Q4 18 4 11V5ZM9 12L11 14L15.5 9.5"; }
    if id == 972 { return "M4.71 15.96L9.43 13.31L9.51 13.08L9.43 12.95H9.2L8.41 12.9L5.71 12.83L3.37 12.73L1.11 12.61L0.54 12.49L0 11.78L0.06 11.43L0.54 11.11L1.22 11.17L2.74 11.27L5.02 11.43L6.67 11.53L9.12 11.78H9.51L9.56 11.63L9.43 11.53L9.33 11.43L6.97 9.84L4.42 8.15L3.08 7.18L2.36 6.69L1.99 6.22L1.84 5.22L2.49 4.49L3.37 4.55L3.6 4.61L4.49 5.3L6.4 6.78L8.89 8.61L9.26 8.91L9.4 8.81L9.42 8.74L9.26 8.46L7.9 6.02L6.45 3.53L5.81 2.5L5.64 1.88L5.54 1.15L6.28 0.13L6.7 0L7.69 0.13L8.11 0.5L8.73 1.91L9.73 4.14L11.29 7.17L11.75 8.07L11.99 8.9L12.08 9.16H12.24V9.01L12.37 7.3L12.6 5.21L12.83 2.51L12.91 1.75L13.29 0.84L14.04 0.35L14.62 0.63L15.1 1.32L15.03 1.76L14.75 3.61L14.19 6.51L13.82 8.46H14.04L14.28 8.21L15.26 6.91L16.92 4.84L17.65 4.02L18.5 3.12L19.04 2.69H20.08L20.84 3.82L20.5 4.98L19.43 6.33L18.55 7.47L17.29 9.17L16.5 10.53L16.57 10.64L16.76 10.62L19.61 10.02L21.16 9.74L23 9.42L23.83 9.81L23.92 10.2L23.59 11.01L21.62 11.5L19.32 11.96L15.88 12.77L15.84 12.8L15.88 12.86L17.43 13.01L18.1 13.05H19.72L22.74 13.27L23.53 13.79L24 14.43L23.92 14.92L22.71 15.54L21.07 15.15L17.24 14.24L15.93 13.91H15.74V14.02L16.84 15.09L18.84 16.9L21.35 19.23L21.48 19.81L21.16 20.26L20.82 20.21L18.61 18.56L17.76 17.81L15.84 16.19H15.71V16.36L16.15 17.01L18.5 20.53L18.62 21.61L18.45 21.96L17.84 22.17L17.17 22.05L15.8 20.13L14.38 17.96L13.24 16.02L13.1 16.1L12.43 23.35L12.11 23.72L11.38 24L10.77 23.54L10.45 22.79L10.77 21.32L11.16 19.39L11.48 17.86L11.76 15.96L11.93 15.33L11.92 15.29L11.78 15.31L10.35 17.27L8.17 20.22L6.44 22.06L6.03 22.23L5.31 21.86L5.38 21.19L5.78 20.6L8.17 17.57L9.61 15.69L10.54 14.6L10.53 14.44H10.48L4.13 18.56L3 18.71L2.52 18.25L2.58 17.5L2.81 17.26L4.71 15.96Z"; }
    if id == 973 { return "M19.8 6.4C18.5 5.2 16.2 4.6 13.6 4.8C10.4 5.1 7.8 6.9 6.2 9.4C5.3 8.1 3.7 7.1 2 7.2C2.6 8.8 3.5 10.2 4.7 11.2C3.3 12.1 2.2 13.3 1.7 14.8C3.5 14.6 5.1 13.9 6.3 12.9C7.4 16.2 10.5 18.6 14.4 18.8C18.1 19 21.4 16.8 22.3 13.3C22.7 11.8 22.4 10.4 21.5 9.6C21.1 8.3 20.6 7.2 19.8 6.4ZM17.6 12.2A1.3 1.3 0 1 1 15 12.2A1.3 1.3 0 1 1 17.6 12.2Z"; }
    if id == 974 { return "M16.5 10.5A6 6 0 1 1 4.5 10.5A6 6 0 1 1 16.5 10.5ZM15 15L20.5 20.5"; }
    if id == 966 { return "M4 6H20M7 12H17M10 18H14"; }
    return "M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12ZM8 9V11M16 9V11M7 14Q12 21 17 14Z";
}

fn is_menu_icon(id: i64) -> bool {
    return id >= 901 && id <= 974;
}

// Pure-white mask asset for dynamic tinting via scene.draw(..., color, Paint.Asset { ... }).
fn glyph(id: i64) -> kgpui::Asset {
    return kgpui::Asset { 13000 + id, 1, 72, 72 };
}

fn is_rail_icon(id: i64) -> bool {
    return id == 117 || id == 102 || id == 103 || id == 105 || id == 107 || id == 111 || id == 112;
}

fn is_accent_icon(id: i64) -> bool {
    return id == 104 || id == 227 || id == 925 || (id >= 550 && id <= 558);
}

fn icon(id: i64, active: bool, accent: i32 = theme::ACCENT_NEUTRAL, dark: bool = true) -> kgpui::Asset {
    if is_rail_icon(id) {
        let dark_off: i64 = if dark { 2000 } else { 0 };
        let act_off: i64 = if active { 1000 } else { 0 };
        return kgpui::Asset { 40000 + dark_off + act_off + id, 1, 72, 72 };
    }
    if active && is_accent_icon(id) {
        let a: i64 = if accent >= 0 && accent < 6 { accent } else { theme::ACCENT_NEUTRAL };
        let theme_off: i64 = if dark { 0 } else { 10000 };
        return kgpui::Asset { 16000 + theme_off + a * 1000 + id, 1, 72, 72 };
    }
    return kgpui::Asset { 10000 + id + (if active { 1000 } else { 0 }), 1, 72, 72 };
}

fn load_icons(images: desktop::Images&) -> bool {
    for id in ICON_IDS {
        var path = kgpui::SvgPath { .. };
        if !path.svg_path(path_data(id), 3) { return false; }
        for active in [false, true] {
            let rail_ic = is_rail_icon(id);
            let acc_count: i64 = if !rail_ic && active && is_accent_icon(id) { 6 } else { 1 };
            let dark_variants: i64 = if rail_ic || (active && is_accent_icon(id)) { 2 } else { 1 };
            for dv in dark_variants {
                let is_dark = dv == 0;
                for acc in acc_count {
                    var mask = kgpui::StrokeMask { .. };
                    if !mask.reset(72, 72) { return false; }
                    if active && id == 2468 {
                        var check = kgpui::SvgPath { .. };
                        if !check.svg_path("M12 20V4M5.5 10.5L12 4L18.5 10.5",3) || !mask.stroke_svg(check,4.8) { return false; }
                    } else if active && id == 102 {
                        if !mask.fill_svg(path) { return false; }
                    } else if active && id == 103 {
                        var body = kgpui::SvgPath { .. };
                        var bars = kgpui::SvgPath { .. };
                        if !body.svg_path("M13.5 7A4.5 4.5 0 1 1 4.5 7A4.5 4.5 0 1 1 13.5 7ZM0.5 20.5C0.5 11.5 17.5 11.5 17.5 20.5Z", 3) ||
                           !bars.svg_path("M16 8H23M17 12H22M19 16H22", 3) { return false; }
                        if !mask.fill_svg(body) || !mask.stroke_svg(bars, 5.4) { return false; }
                    } else if active && id == 117 {
                        var layers = kgpui::SvgPath { .. };
                        if !layers.svg_path("M1 7L12 1.5L23 7L12 12.5ZM1 12L4 10.5L12 14.5L20 10.5L23 12L12 17.5ZM1 17L4 15.5L12 19.5L20 15.5L23 17L12 22.5Z",3) ||
                           !mask.fill_svg(layers) { return false; }
                    } else if active && id == 105 {
                        if !mask.fill_svg(path, kgpui::FillRule.EvenOdd) { return false; }
                    } else if active && id == 111 {
                        var ring = kgpui::SvgPath { .. };
                        var handle = kgpui::SvgPath { .. };
                        if !ring.svg_path("M17.5 10A7.5 7.5 0 1 1 2.5 10A7.5 7.5 0 1 1 17.5 10ZM13.8 10A3.8 3.8 0 1 1 6.2 10A3.8 3.8 0 1 1 13.8 10Z", 3) ||
                           !handle.svg_path("M15 15L22 22", 3) { return false; }
                        if !mask.fill_svg(ring, kgpui::FillRule.EvenOdd) || !mask.stroke_svg(handle, 5.6) { return false; }
                    } else if id == 112 && is_dark {
                        var moon = kgpui::SvgPath { .. };
                        if !moon.svg_path("M20.5 13.2A8.5 8.5 0 1 1 10.8 3.5A6.7 6.7 0 0 0 20.5 13.2Z", 3) { return false; }
                        if !mask.stroke_svg(moon, 4.4) { return false; }
                    } else if id == 967 || id == 973 {
                        if !mask.fill_svg(path, kgpui::FillRule.EvenOdd) { return false; }
                    } else if id == 972 || id == 227 {
                        if !mask.fill_svg(path) { return false; }
                    } else {
                        let sw: f32 = if id == 224 { 5.4 }
                            else if id == 2701 { 2.4 }
                            else if id == 926 { 5.8 }
                            else if id == 925 { 5.0 }
                            else if is_menu_icon(id) { 4.2 }
                            else if id == 208 || id == 249 || id == 2468 { 4.2 }
                            else if rail_ic || id == 170 { 4.4 }
                            else if id == 243 || id == 247 || id == 250 || id == 252 || (id >= 550 && id <= 558) { 4.5 }
                            else { 4.8 };
                        if !mask.stroke_svg(path, sw) { return false; }
                    }
                    let tint = if rail_ic {
                        theme::hex(theme::rail_icon_hex(active, is_dark))
                    } else if id == 908 {
                        if active { theme::hex(0xdc2626) } else { theme::hex(0xf87171) }
                    } else if id == 106 {
                        if active { theme::hex(0x059669) } else { theme::hex(0x34d399) }
                    } else if id == 926 {
                        theme::hex(0xffffff)
                    } else if id == 2468 && active { theme::hex(0x102b1e)
                    } else if id == 250 || id == 2468 {
                        if active { theme::hex(0xffffff) } else { kgpui::Color { 154, 154, 164 } }
                    } else if id == 925 {
                        if active { theme::accent_color(acc as! i32, is_dark) } else { kgpui::Color { 154, 154, 164 } }
                    } else if id >= 920 && id <= 924 {
                        if active { kgpui::Color { 82, 82, 92 } } else { kgpui::Color { 226, 226, 234 } }
                    } else if is_menu_icon(id) {
                        // active == false -> dark theme neutral zinc; active == true -> light theme neutral charcoal
                        if active { kgpui::Color { 82, 82, 92 } } else { kgpui::Color { 172, 172, 182 } }
                    } else if id == 3061 {
                        theme::hex(0xffffff)
                    } else if id == 160 {
                        kgpui::Color { 184, 184, 194 }
                    } else if id == 170 {
                        if active { theme::hex(0x9bc0ff) } else { kgpui::Color { 218, 220, 232 } }
                    } else if active {
                        theme::accent_color(acc as! i32, is_dark)
                    } else if id == 2701 {
                        kgpui::Color { 138, 138, 148 }
                    } else {
                        kgpui::Color { 154, 154, 164 }
                    };
                    mask.tint(tint);
                    if !desktop::upload_asset(images, icon(id, active, acc as! i32, is_dark), mask.rgba[..]) { return false; }
                }
            }
        }
        if is_menu_icon(id) {
            var gmask = kgpui::StrokeMask { .. };
            if !gmask.reset(72, 72) { return false; }
            let gsw: f32 = if id == 926 { 5.8 } else if id == 925 { 5.0 } else { 4.4 };
            if !gmask.stroke_svg(path, gsw) { return false; }
            gmask.tint(theme::hex(0xffffff));
            if !desktop::upload_asset(images, glyph(id), gmask.rgba[..]) { return false; }
        }
    }
    // Bubble tail assets: both LTR and RTL orientations (incoming neutral, outgoing accent, outgoing file).
    for dir_r in [false, true] {
        var shape = kgpui::SvgPath { .. };
        if !shape.svg_path(if !dir_r { "M6 0Q6 2 2 5Q0 6 2 7Q6 10 6 12H8V0Z" } else { "M2 0Q2 2 6 5Q8 6 6 7Q2 10 2 12H0V0Z" }, 4) { return false; }
        for side in [0, 1, 2] {
            for dark in [false, true] {
                if side == 1 {
                    for acc in 6 {
                        var mask = kgpui::StrokeMask { .. };
                        if !mask.reset(32, 48) || !mask.fill_svg(shape) { return false; }
                        mask.tint(theme::accent_color(acc as! i32, dark));
                        if !desktop::upload_asset(images, tail(true, dark, false, acc as! i32, dir_r), mask.rgba[..]) { return false; }
                    }
                } else {
                    var mask = kgpui::StrokeMask { .. };
                    if !mask.reset(32, 48) || !mask.fill_svg(shape) { return false; }
                    let neutral_tail = if dark { theme::hex(0x383838) } else if side == 2 { theme::hex(0xffffff) } else { theme::hex(0xeeeeee) };
                    mask.tint(neutral_tail);
                    if !desktop::upload_asset(images, tail(side != 0, dark, side == 2, theme::ACCENT_NEUTRAL, dir_r), mask.rgba[..]) { return false; }
                }
            }
        }
    }
    var bell = kgpui::SvgPath { .. };
    var mute = kgpui::StrokeMask { .. };
    if !bell.svg_path("M3 2L22 21M6 10V14L4 18H15M7 5Q15 -1 18 8V14M10 21H14", 3) ||
        !mute.reset(72, 72) || !mute.stroke_svg(bell, 5) { return false; }
    mute.tint(kgpui::Color { 134, 134, 144 });
    if !desktop::upload_asset(images, icon(209, false), mute.rgba[..]) { return false; }
    // Pure monochrome neutral Kense K glyph watermark for empty chat/contact stages.
    var kmark = kgpui::SvgPath { .. };
    if !kmark.svg_path("M33.8 14.6V46.7L47 35.8L52.2 41.3L38 54H57.4L85.8 86.4H57.3L34 61.2V72.5L17.6 86.8H14.2V34ZM42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4ZM55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5ZM71.8 12.8H84.1L76.5 18.9L71.8 12.8Z", 2) { return false; }
    for dark in [false, true] {
        var wm = kgpui::StrokeMask { .. };
        if !wm.reset(200, 200) || !wm.fill_svg(kmark) { return false; }
        wm.tint(if dark { theme::hex(0x292929) } else { theme::hex(0xd9d9d9) });
        if !desktop::upload_asset(images, watermark(dark), wm.rgba[..]) { return false; }
    }
    return true;
}

fn watermark(dark: bool) -> kgpui::Asset {
    return kgpui::Asset { 14010 + (if dark { 1 } else { 0 }), 1, 200, 200 };
}

fn tail(outgoing: bool, dark: bool, file: bool, accent: i32 = theme::ACCENT_NEUTRAL, point_right: bool = true) -> kgpui::Asset {
    let dir_off: i64 = if point_right { 100 } else { 0 };
    if outgoing && !file {
        let a = if accent >= 0 && accent < 6 { accent } else { theme::ACCENT_NEUTRAL };
        return kgpui::Asset { 14020 + dir_off + (a as i64) * 2 + (if dark { 1 } else { 0 }), 1, 32, 48 };
    }
    return kgpui::Asset { 14001 + dir_off + (if !outgoing { 0 } else if file { 4 } else { 2 }) + (if dark { 1 } else { 0 }), 1, 32, 48 };
}

// Kense website FBM Silk-Caustic Heat-Flow capsule (`kense-pill--heat`) in pure K.
fn hf_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { return lo; }
    if v > hi { return hi; }
    return v;
}

fn hf_fract(v: f32) -> f32 {
    return v - (floor(v as f64) as f32);
}

fn hf_smooth(e0: f32, e1: f32, x: f32) -> f32 {
    let t = hf_clamp((x - e0) / (e1 - e0), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

fn hf_mix(a: f32, b: f32, t: f32) -> f32 {
    return a + (b - a) * t;
}

fn hf_hash(x: f32, y: f32) -> f32 {
    var px = hf_fract(x * 123.34);
    var py = hf_fract(y * 456.21);
    let d = px * (px + 45.32) + py * (py + 45.32);
    px += d;
    py += d;
    return hf_fract(px * py);
}

fn hf_noise(x: f32, y: f32) -> f32 {
    let ix = floor(x as f64) as f32;
    let iy = floor(y as f64) as f32;
    var fx = x - ix;
    var fy = y - iy;
    fx = fx * fx * (3.0 - 2.0 * fx);
    fy = fy * fy * (3.0 - 2.0 * fy);
    let a = hf_hash(ix, iy);
    let b = hf_hash(ix + 1.0, iy);
    let c = hf_hash(ix, iy + 1.0);
    let d = hf_hash(ix + 1.0, iy + 1.0);
    return hf_mix(hf_mix(a, b, fx), hf_mix(c, d, fx), fy);
}

fn hf_fbm(x0: f32, y0: f32) -> f32 {
    var x = x0;
    var y = y0;
    var v: f32 = 0.0;
    var a: f32 = 0.54;
    for _ in 4 {
        v += a * hf_noise(x, y);
        let nx = (0.82 * x + 0.57 * y) * 1.88 + 8.17;
        let ny = (-0.57 * x + 0.82 * y) * 1.88 + 8.17;
        x = nx;
        y = ny;
        a *= 0.5;
    }
    return v;
}

fn hf_int_hash(x: i64, y: i64) -> f32 {
    var h: u64 = ((x as u64) * 73856093) ^ ((y as u64) * 19349663);
    h = (h ^ (h >> 13)) * 1274126177;
    return ((h ^ (h >> 16)) & 1023) / 1024.0;
}

fn hf_dither(ix: i64, iy: i64) -> f32 {
    return (hf_int_hash(ix, iy) - 0.5) * 0.007;
}

fn hf_byte(v: f32) -> u8 {
    let c = hf_clamp(v, 0.0, 1.0) * 255.0 + 0.5;
    if c <= 0.0 { return 0; }
    if c >= 255.0 { return 255; }
    return c as! u8;
}

fn render_heat_pill(t_sec: f32, ptr_x: f32, ptr_y: f32, hover: f32, pressed: bool, dark_bg: bool, out: u8[>..]&) {
    let tw = HEAT_TEX_W;
    let th = HEAT_TEX_H;
    let wf = HEAT_BTN_W as f32;
    let hf = HEAT_BTN_H as f32;
    let margin = HEAT_PAD as f32;
    let aspect = wf / hf;
    let half_h = hf * 0.5;
    let half_span = wf * 0.5 - half_h;
    let t = t_sec * (0.42 + hover * 0.28);
    let px_p = (ptr_x - 0.5) * aspect;
    let py_p = (ptr_y - 0.5);
    let shade: f32 = if pressed { 0.86 } else { 1.0 };
    let shadow_peak: f32 = if dark_bg { 0.50 } else { 0.24 };

    out.clear();
    out.resize(tw * th * 4, 0);
    for iy in th {
        let fy = iy + 0.5 - margin;
        let uv_y = 1.0 - fy / hf;
        let py = uv_y - 0.5;
        let dy_c = fy - half_h;
        let abs_dy = if dy_c < 0.0 { -dy_c } else { dy_c };
        let sh_dy = fy - (half_h + 5.0);
        let abs_sh_dy = if sh_dy < 0.0 { -sh_dy } else { sh_dy };
        for ix in tw {
            let fx = ix + 0.5 - margin;
            let dx_c = fx - wf * 0.5;
            let abs_dx = if dx_c < 0.0 { -dx_c } else { dx_c };
            let qx = if abs_dx > half_span { abs_dx - half_span } else { 0.0 };
            let sdf = (sqrt((qx * qx + abs_dy * abs_dy) as f64) as f32) - (half_h - 0.5);

            // Soft drop shadow outside/underneath the pill capsule
            var sh_a: f32 = 0.0;
            if sdf > -1.0 {
                let sh_sdf = (sqrt((qx * qx + abs_sh_dy * abs_sh_dy) as f64) as f32) - (half_h - 3.5);
                if sh_sdf < 11.0 {
                    let s_d = if sh_sdf < 0.0 { 0.0 } else { sh_sdf };
                    sh_a = shadow_peak * (exp((-(s_d * s_d) / 34.0) as f64) as f32);
                }
            }

            let off = (iy * tw + ix) * 4;
            if sdf >= 0.75 {
                if sh_a > 0.002 {
                    out[off]     = 0;
                    out[off + 1] = 0;
                    out[off + 2] = 0;
                    out[off + 3] = hf_byte(sh_a);
                }
                continue;
            }
            let pill_a = hf_clamp(0.5 - sdf, 0.0, 1.0);

            let uv_x = fx / wf;
            let px = (uv_x - 0.5) * aspect;
            let wx = hf_fbm(px * 0.95 + t * 0.45, py * 0.95 - t * 0.32);
            let wy = hf_fbm(px * 1.15 - t * 0.28 + 4.7, py * 1.15 + t * 0.42 + 4.7);
            let fpx = px * 0.72 + wx * 1.65 + 0.1 * t;
            let fpy = py * 0.72 + wy * 1.65 - 0.55 * t;
            let s1 = sin((fpx * 3.8 + wx * 1.8) as f64) as f32;
            let s2 = sin((fpy * 4.4 - wy * 1.5 + t * 0.4) as f64) as f32;
            let raw_c = s1 + s2;
            let caustic = (if raw_c < 0.0 { -raw_c } else { raw_c }) * 0.5;
            let c_pow = pow(hf_clamp(caustic, 0.0, 1.0) as f64, 1.55) as f32;
            let field = c_pow * 0.62 + hf_fbm(fpx, fpy) * 0.34;

            let dpx = px - px_p;
            let dpy = py - py_p;
            let ptr_heat = (exp((-(dpx * dpx + dpy * dpy) * 2.2) as f64) as f32) * (0.22 + hover * 0.48);

            let edge_norm = (if sdf < 0.0 { -sdf } else { sdf }) / hf;
            let rim = (exp((-edge_norm * 8.5) as f64) as f32) * (0.18 + hover * 0.24);
            let cx = px * 0.55;
            let center_len = sqrt((cx * cx + py * py) as f64) as f32;
            let center_calm = hf_smooth(0.78, 0.14, center_len);
            let heat = hf_clamp(field * (0.50 + hover * 0.32) + ptr_heat + rim - center_calm * 0.16, 0.0, 1.0);

            let t1 = hf_smooth(0.08, 0.36, heat);
            let t2 = hf_smooth(0.32, 0.58, heat);
            let t3 = hf_smooth(0.54, 0.78, heat);
            let t4 = hf_smooth(0.74, 0.98, heat);
            var r = hf_mix(0.075, 0.16, t1);
            var g = hf_mix(0.078, 0.24, t1);
            var b = hf_mix(0.095, 0.44, t1);
            r = hf_mix(r, 0.46, t2); g = hf_mix(g, 0.20, t2); b = hf_mix(b, 0.34, t2);
            r = hf_mix(r, 0.86, t3); g = hf_mix(g, 0.48, t3); b = hf_mix(b, 0.22, t3);
            r = hf_mix(r, 0.24, t4); g = hf_mix(g, 0.52, t4); b = hf_mix(b, 0.92, t4);

            let grain = (hf_hash(ix, iy) - 0.5) * 0.032;
            let top_spec = if sdf < 0.0 && sdf > -1.8 && dy_c < 0.0 { 0.18 * (1.0 - (-sdf) / 1.8) } else { 0.0 };
            let edge_ring = if sdf < 0.0 && sdf > -1.1 { 0.09 } else { 0.0 };
            let boost = top_spec + edge_ring;
            // Subtle dark center scrim behind CTA label to keep WCAG AA contrast over bright caustic peaks
            let text_scrim = 1.0 - 0.24 * center_calm;
            let pr = hf_clamp((r * text_scrim + grain) * shade + boost, 0.0, 1.0);
            let pg = hf_clamp((g * text_scrim + grain) * shade + boost, 0.0, 1.0);
            let pb = hf_clamp((b * text_scrim + grain) * shade + boost, 0.0, 1.0);

            // Porter-Duff source-over: pill over soft shadow
            let out_a = pill_a + sh_a * (1.0 - pill_a);
            if out_a > 0.001 {
                let k = pill_a / out_a;
                out[off]     = hf_byte(pr * k);
                out[off + 1] = hf_byte(pg * k);
                out[off + 2] = hf_byte(pb * k);
                out[off + 3] = hf_byte(out_a);
            }
        }
    }
}

fn upload_heat_pill(images: desktop::Images&, rev: i64&, t_sec: f32, ptr_x: f32, ptr_y: f32,
                    hover: f32, pressed: bool, dark_bg: bool, buf: u8[>..]&) -> kgpui::Asset {
    render_heat_pill(t_sec, ptr_x, ptr_y, hover, pressed, dark_bg, buf);
    rev += 1;
    let asset = kgpui::Asset { HEAT_BTN_KEY, rev, HEAT_TEX_W, HEAT_TEX_H };
    let ok = desktop::upload_asset(images, asset, buf[..]);
    assert(ok);
    return asset;
}

// Live obsidian organza-silk aurora ("Connecting Humans & Intelligence":
// rose-magenta + amber-gold folded silk left, electric sapphire + ice-cyan optical waves right).
fn render_auth_bg(t_sec: f32, ptr_x: f32, ptr_y: f32, out: u8[>..]&) {
    let tw = AUTH_BG_W;
    let th = AUTH_BG_H;
    let need = tw * th * 4;
    if out.len != need { out.resize(need, 0); }

    let t = t_sec;
    let px_shift = (ptr_x - 0.5) * 0.040;
    let py_shift = (ptr_y - 0.5) * 0.026;
    let inv_w = 1.0 / tw;
    let inv_h = 1.0 / th;

    // 14 interlaced organza silk folds:
    // 0..2: left upper rose-magenta, 3..4: left lower amber-gold, 5..6: left faint top/bottom edge veils
    // 7..9: right sapphire silk, 10..11: right ice-cyan filaments, 12..13: right faint top/bottom edge veils
    var ry: f32[14] = [0.0; 14];
    var r_env: f32[14] = [0.0; 14];
    // Constant veil width & razor-sharp filament falloff hoisted out of per-column loop
    let r_veil: f32[14] = [210.0, 260.0, 180.0, 240.0, 290.0, 340.0, 340.0, 210.0, 250.0, 185.0, 270.0, 310.0, 360.0, 360.0];
    let r_sharp: f32[14] = [14500.0, 18500.0, 12000.0, 17500.0, 21000.0, 20000.0, 20000.0, 15500.0, 18500.0, 13000.0, 22000.0, 25000.0, 22000.0, 22000.0];
    let r_side: f32[14] = [1.0, -1.0, 1.0, -1.0, 1.0, 1.0, -1.0, 1.0, -1.0, 1.0, -1.0, 1.0, 1.0, -1.0];

    for ix in tw {
        let u = (ix + 0.5) * inv_w;
        let ul = u + px_shift;
        let ur = (1.0 - u) - px_shift;

        // Keep center pure obsidian: left stream fades before u=0.47, right stream fades before u=0.53
        let l_main = hf_smooth(0.47, 0.0, u);
        let l_sub  = hf_smooth(0.42, 0.0, u);
        let l_edge = hf_smooth(0.56, 0.04, u) * 0.34;
        let r_main = hf_smooth(0.53, 1.0, u);
        let r_sub  = hf_smooth(0.58, 1.0, u);
        let r_edge = hf_smooth(0.44, 0.96, u) * 0.34;
        let has_left = l_edge > 0.0001 || l_main > 0.0001;
        let has_right = r_edge > 0.0001 || r_main > 0.0001;

        if has_left {
            // Left warm organza folds (organic crisscrossing S-curves)
            ry[0] = 0.45 + 0.145 * (sin((ul * 5.2 - t * 0.44 + 0.30) as f64) as f32)
                         + 0.048 * (sin((ul * 9.8 + t * 0.27) as f64) as f32) + py_shift;
            ry[1] = 0.49 + 0.130 * (sin((ul * 4.7 - t * 0.39 + 1.15) as f64) as f32)
                         - 0.040 * (cos((ul * 8.4 - t * 0.24) as f64) as f32) + py_shift * 1.15;
            ry[2] = 0.40 + 0.155 * (sin((ul * 4.1 - t * 0.34 + 2.35) as f64) as f32)
                         + 0.036 * (sin((ul * 9.1 + t * 0.31) as f64) as f32) + py_shift * 0.85;
            ry[3] = 0.56 + 0.125 * (sin((ul * 5.6 - t * 0.46 + 2.05) as f64) as f32)
                         - 0.044 * (sin((ul * 8.7 - t * 0.29) as f64) as f32) + py_shift * 1.25;
            ry[4] = 0.60 + 0.110 * (sin((ul * 4.9 - t * 0.37 + 3.20) as f64) as f32)
                         + 0.038 * (cos((ul * 10.2 + t * 0.22) as f64) as f32) + py_shift * 0.95;
            ry[5] = 0.065 + 0.052 * (sin((ul * 5.2 - t * 0.28 + 0.65) as f64) as f32) + 0.08 * u * u;
            ry[6] = 0.935 - 0.050 * (sin((ul * 5.0 - t * 0.30 + 2.10) as f64) as f32) - 0.07 * u * u;
            for k in 7 {
                let sh_l = 0.68 + 0.32 * (sin((u * 6.5 - t * 0.78 + k * 1.23) as f64) as f32);
                let base_l = if k < 2 { l_main * 0.96 } else if k < 5 { l_sub * 0.88 } else { l_edge };
                r_env[k] = base_l * sh_l;
            }
        }
        if has_right {
            // Right cool optical organza folds (counter-phase S-curves)
            ry[7]  = 0.49 + 0.140 * (sin((ur * 5.0 - t * 0.48 + 0.85) as f64) as f32)
                          + 0.046 * (cos((ur * 9.4 - t * 0.28) as f64) as f32) - py_shift;
            ry[8]  = 0.54 + 0.128 * (sin((ur * 4.5 - t * 0.41 + 1.95) as f64) as f32)
                          - 0.042 * (sin((ur * 8.1 + t * 0.25) as f64) as f32) - py_shift * 1.15;
            ry[9]  = 0.59 + 0.135 * (sin((ur * 4.0 - t * 0.35 + 3.40) as f64) as f32)
                          + 0.035 * (sin((ur * 9.0 - t * 0.22) as f64) as f32) - py_shift * 0.85;
            ry[10] = 0.45 + 0.118 * (sin((ur * 5.8 - t * 0.45 + 2.65) as f64) as f32)
                          + 0.040 * (sin((ur * 10.4 + t * 0.30) as f64) as f32) - py_shift * 1.25;
            ry[11] = 0.51 + 0.105 * (sin((ur * 6.2 - t * 0.50 + 0.15) as f64) as f32)
                          - 0.036 * (cos((ur * 11.0 - t * 0.26) as f64) as f32) - py_shift * 0.95;
            ry[12] = 0.062 + 0.048 * (sin((ur * 4.9 - t * 0.27 + 1.75) as f64) as f32) + 0.075 * (1.0 - u) * (1.0 - u);
            ry[13] = 0.938 - 0.052 * (sin((ur * 5.3 - t * 0.31 + 0.50) as f64) as f32) - 0.075 * (1.0 - u) * (1.0 - u);
            for k in 7 {
                let sh_r = 0.68 + 0.32 * (sin(((1.0 - u) * 6.7 - t * 0.84 + k * 1.31) as f64) as f32);
                let base_r = if k < 2 { r_main * 0.98 } else if k < 5 { r_sub * 0.90 } else { r_edge };
                r_env[k + 7] = base_r * sh_r;
            }
        }

        // Whisper-subtle dark ambient glow far at the outer edges (no muddy brown wash!)
        let neb_l = l_sub * (0.022 + 0.008 * (sin((t * 0.40 + u * 2.0) as f64) as f32));
        let neb_r = r_sub * (0.028 + 0.009 * (cos((t * 0.37 + (1.0 - u) * 2.1) as f64) as f32));
        let dx_c = (u - 0.5) * 1.55;
        let dx_c2 = dx_c * dx_c;
        let lang_u = hf_smooth(0.72, 0.90, u);

        for iy in th {
            let v = (iy + 0.5) * inv_h;
            let dy_c = (v - 0.5) * 1.45;
            let c_d2 = dx_c2 + dy_c * dy_c;
            // Deep velvety obsidian center behind Logo + tagline + KChat Wallet pill
            let center_calm = 1.0 - 0.78 / (1.0 + c_d2 * 4.2);
            let v_neb = 1.0 / (1.0 + (v - 0.5) * (v - 0.5) * 6.0);

            // Deep obsidian floor (#090a0e)
            var r: f32 = 0.036 + neb_l * v_neb * 1.20;
            var g: f32 = 0.038 + neb_l * v_neb * 0.28 + neb_r * v_neb * 0.45;
            var b: f32 = 0.052 + neb_l * v_neb * 0.58 + neb_r * v_neb * 1.65;

            let lang_quiet = if lang_u > 0.0001 { 1.0 - 0.55 * lang_u * hf_smooth(0.20, 0.04, v) } else { 1.0 };
            let wm = center_calm * lang_quiet;

            if has_left {
                var rose_v: f32 = 0.0; var rose_e: f32 = 0.0;
                var gold_v: f32 = 0.0; var gold_e: f32 = 0.0;
                for k in 7 {
                    let e = r_env[k];
                    if e <= 0.0001 { continue; }
                    let d = v - ry[k];
                    let d2 = d * d;
                    if d2 > 0.22 { continue; }
                    let w_mul = if d * r_side[k] > 0.0 { r_veil[k] } else { r_veil[k] * 7.5 };
                    let veil = e / (1.0 + d2 * w_mul);
                    let edge = if d2 < 0.025 { e / (1.0 + d2 * r_sharp[k]) } else { 0.0 };
                    if k < 3 || k == 5 {
                        rose_v += veil;
                        rose_e += edge;
                    } else {
                        gold_v += veil;
                        gold_e += edge;
                    }
                }
                r += (rose_v * 0.24 + rose_e * 0.62 + gold_v * 0.28 + gold_e * 0.72) * wm;
                g += (rose_v * 0.075 + rose_e * 0.28 + gold_v * 0.145 + gold_e * 0.44) * wm;
                b += (rose_v * 0.145 + rose_e * 0.42 + gold_v * 0.065 + gold_e * 0.22) * wm;
            }
            if has_right {
                var saph_v: f32 = 0.0; var saph_e: f32 = 0.0;
                var cyan_v: f32 = 0.0; var cyan_e: f32 = 0.0;
                for k in 7..14 {
                    let e = r_env[k];
                    if e <= 0.0001 { continue; }
                    let d = v - ry[k];
                    let d2 = d * d;
                    if d2 > 0.22 { continue; }
                    let w_mul = if d * r_side[k] > 0.0 { r_veil[k] } else { r_veil[k] * 7.5 };
                    let veil = e / (1.0 + d2 * w_mul);
                    let edge = if d2 < 0.025 { e / (1.0 + d2 * r_sharp[k]) } else { 0.0 };
                    if k < 10 || k == 12 {
                        saph_v += veil;
                        saph_e += edge;
                    } else {
                        cyan_v += veil;
                        cyan_e += edge;
                    }
                }
                r += (saph_v * 0.040 + saph_e * 0.24 + cyan_v * 0.065 + cyan_e * 0.42) * wm;
                g += (saph_v * 0.105 + saph_e * 0.44 + cyan_v * 0.155 + cyan_e * 0.64) * wm;
                b += (saph_v * 0.285 + saph_e * 0.78 + cyan_v * 0.290 + cyan_e * 0.88) * wm;
            }

            // Filmic roll-off + micro dither
            r = r / (1.0 + r * 0.58);
            g = g / (1.0 + g * 0.58);
            b = b / (1.0 + b * 0.58);
            let grain = hf_dither(ix, iy);

            let off = (iy * tw + ix) * 4;
            out[off]     = hf_byte(r + grain);
            out[off + 1] = hf_byte(g + grain);
            out[off + 2] = hf_byte(b + grain);
            out[off + 3] = 255;
        }
    }

    // Stamp 24 tiny pinpoint 1-2px starlight glints delicately along the silk streams (no big blurry bokeh!)
    for m in 24 {
        let mf = m;
        let cool = (m % 3) != 0; // slightly more crisp starry glints on the cool "Intelligence" side
        let speed: f32 = 0.018 + (mf % 5) * 0.005;
        let prog = hf_fract(mf * 0.237 + t * speed);
        let u = if cool { 0.96 - prog * 0.36 } else { 0.04 + prog * 0.36 };
        let v_base = 0.28 + hf_fract(mf * 0.618 + 0.11) * 0.44;
        let v = v_base + 0.028 * (sin((t * 0.60 + mf * 2.3) as f64) as f32) + (if cool { -py_shift } else { py_shift });
        let fade = hf_smooth(0.0, 0.20, prog) * hf_smooth(1.0, 0.70, prog);
        let twk = (0.45 + 0.55 * (sin((t * 2.1 + mf * 3.7) as f64) as f32)) * fade * 0.48;
        if twk <= 0.04 { continue; }

        let cx = u * tw;
        let cy = v * th;
        let rad: i64 = 2;
        let x0 = (cx as! i64) - rad;
        let y0 = (cy as! i64) - rad;
        for dy in -rad..rad + 1 {
            let py = y0 + rad + dy;
            if py < 0 || py >= th { continue; }
            for dx in -rad..rad + 1 {
                let px = x0 + rad + dx;
                if px < 0 || px >= tw { continue; }
                let fx = px + 0.5 - cx;
                let fy = py + 0.5 - cy;
                let d2 = fx * fx + fy * fy;
                let glow = twk / (1.0 + d2 * 6.8);
                if glow < 0.025 { continue; }
                let off = (py * tw + px) * 4;
                let ar = if cool { glow * 0.62 } else { glow * 1.00 };
                let ag = if cool { glow * 0.84 } else { glow * 0.78 };
                let ab = if cool { glow * 1.00 } else { glow * 0.56 };
                out[off]     = hf_byte((out[off] / 255.0) + ar);
                out[off + 1] = hf_byte((out[off + 1] / 255.0) + ag);
                out[off + 2] = hf_byte((out[off + 2] / 255.0) + ab);
            }
        }
    }
}

fn upload_auth_bg(images: desktop::Images&, rev: i64&, t_sec: f32, ptr_x: f32, ptr_y: f32,
                  buf: u8[>..]&) -> kgpui::Asset {
    render_auth_bg(t_sec, ptr_x, ptr_y, buf);
    rev += 1;
    let asset = kgpui::Asset { AUTH_BG_KEY, rev, AUTH_BG_W, AUTH_BG_H };
    let ok = desktop::upload_asset(images, asset, buf[..]);
    assert(ok);
    return asset;
}

// KCode-inspired first-launch atmospheric backdrop:
// - Act 1 (0..2.2s): ragged pixel-block decode curtain sweeps upward across the horizon
// - Timelapse (0..4.2s): deep obsidian night -> indigo blue hour -> KChat dawn silk aurora
// - Leave (leave_p 0..1): smoothly dims/converges into render_auth_bg obsidian center for zero-flash handoff
fn render_intro_bg(t_sec: f32, leave_p: f32, ptr_x: f32, ptr_y: f32, out: u8[>..]&) {
    let tw = AUTH_BG_W;
    let th = AUTH_BG_H;
    let need = tw * th * 4;
    if out.len != need { out.resize(need, 0); }

    let inv_w = 1.0 / (tw as f32);
    let inv_h = 1.0 / (th as f32);
    let t = if t_sec < 0.0 { 0.0 } else { t_sec };
    let lp = hf_clamp(leave_p, 0.0, 1.0);
    let lp_ease = lp * lp * (3.0 - 2.0 * lp);

    // KCode-style sweep progress (0 -> 1.35) + blue-hour & sunrise timelapse envelopes
    let sweep_u = hf_clamp(t / 2.2, 0.0, 1.0);
    let sweep_ease = 1.0 - (1.0 - sweep_u) * (1.0 - sweep_u) * (1.0 - sweep_u);
    let front: f32 = sweep_ease * 1.38;
    let blue_h = hf_smooth(0.55, 2.05, t);
    let sunrise = hf_smooth(1.55, 3.40, t);
    let pan_x = (0.03 - 0.06 * hf_clamp(t / 9.0, 0.0, 1.0)) + (ptr_x - 0.5) * 0.04;
    let pan_y = (ptr_y - 0.5) * 0.03;

    let t_step: i64 = (t * 9.0) as! i64;

    // Precompute per-column ragged frontier & soft silk wave curves
    for ix in tw {
        let u = (ix + 0.5) * inv_w;
        let bxi = ix / 4;
        let bx = bxi as f32;
        let col_rag = (hf_int_hash(bxi, 11) - 0.5) * 0.16 + 0.04 * (sin((bx * 0.45 + t * 1.1) as f64) as f32);
        let u_pan = u + pan_x;
        let w_arc0 = 0.66 - 0.14 * (sin((u_pan * 3.14159) as f64) as f32) + 0.025 * (sin((u_pan * 7.2 + t * 0.55) as f64) as f32) + pan_y;
        let w_arc1 = 0.58 - 0.10 * (cos((u_pan * 2.8 - 0.6) as f64) as f32) + 0.020 * (sin((u_pan * 6.0 - t * 0.48) as f64) as f32) + pan_y * 0.7;
        let w_arc2 = 0.74 - 0.08 * (sin((u_pan * 4.2 + 0.9) as f64) as f32) + 0.018 * (cos((u_pan * 5.4 + t * 0.62) as f64) as f32) - pan_y * 0.6;
        let left_warm = hf_smooth(0.75, 0.12, u);
        let right_cool = hf_smooth(0.25, 0.88, u);
        let dx_c = (u - 0.5) * 1.4;
        let dx_c2 = dx_c * dx_c;
        let hor_r = 0.14 + 0.24 * left_warm;
        let hor_g = 0.09 + 0.11 * left_warm + 0.06 * right_cool;
        let hor_b = 0.20 + 0.22 * right_cool;
        let r0_k = 0.32 + 0.68 * blue_h;
        let r1_k = 0.25 + 0.75 * sunrise;
        let r2_k = 0.20 + 0.80 * sunrise;
        let r0_r = 0.08 + 0.14 * left_warm;
        let r1_r = 0.22 * left_warm;
        let r1_g = 0.11 * left_warm + 0.14 * right_cool;
        let r1_b = 0.18 + 0.28 * right_cool;
        let r2_g = 0.14 * right_cool;

        for iy in th {
            let v = (iy + 0.5) * inv_h;
            let byi = iy / 4;
            let cell_h = hf_int_hash(bxi, byi);
            // Distance behind the rising decode frontier (bottom-up reveal with ragged edge)
            let y_up = 1.0 - v;
            let edge = front + col_rag + (cell_h - 0.5) * 0.12;
            let rev = hf_smooth(edge + 0.24, edge - 0.06, y_up);
            let band = hf_smooth(edge + 0.22, edge + 0.04, y_up) * hf_smooth(edge - 0.10, edge + 0.02, y_up);

            // Base night sky gradient (#070912 -> #0f1630)
            var r: f32 = hf_mix(0.028, 0.058, v);
            var g: f32 = hf_mix(0.034, 0.086, v);
            var b: f32 = hf_mix(0.066, 0.188, v);

            // Blue hour cobalt atmosphere
            let bh_glow = blue_h * (0.35 + 0.65 * hf_smooth(0.10, 0.88, v));
            r += bh_glow * 0.045;
            g += bh_glow * 0.115;
            b += bh_glow * 0.340;

            // Sunrise / KChat dawn horizon + royal indigo/rose-amber silk ribbons
            let hor_d = v - 0.72;
            let horizon = sunrise / (1.0 + hor_d * hor_d * 18.0);
            r += horizon * hor_r;
            g += horizon * hor_g;
            b += horizon * hor_b;

            // Flowing optical silk filaments across the dawn sky
            let d0 = v - w_arc0;
            let d1 = v - w_arc1;
            let d2 = v - w_arc2;
            let rib0 = r0_k / (1.0 + d0 * d0 * 140.0);
            let rib1 = r1_k / (1.0 + d1 * d1 * 220.0);
            let rib2 = r2_k / (1.0 + d2 * d2 * 180.0);

            r += rib0 * r0_r + rib1 * r1_r + rib2 * 0.06;
            g += rib0 * 0.16 + rib1 * r1_g + rib2 * r2_g;
            b += rib0 * 0.42 + rib1 * r1_b + rib2 * 0.36;

            // Subtle dark vignette in center-middle so headline stays razor-legible
            let dy_c = (v - 0.45) * 1.7;
            let calm = 1.0 - 0.34 / (1.0 + (dx_c2 + dy_c * dy_c) * 4.5);
            r *= calm;
            g *= calm;
            b *= calm;

            // Apply pixel-decode veil: unrevealed area stays deep night; active decode band shimmers in quantized cells
            let veil_r: f32 = 0.024;
            let veil_g: f32 = 0.028;
            let veil_b: f32 = 0.052;
            let cell_shimmer = if band > 0.001 { band * (0.45 + 0.55 * hf_int_hash(bxi + 31, byi + t_step * 17)) } else { 0.0 };
            r = hf_mix(veil_r, r, rev) + cell_shimmer * 0.14;
            g = hf_mix(veil_g, g, rev) + cell_shimmer * 0.22;
            b = hf_mix(veil_b, b, rev) + cell_shimmer * 0.48;

            // Leave transition: smooth convergence to obsidian #090a0e for seamless handoff to Auth/Workspace
            if lp_ease > 0.001 {
                r = hf_mix(r, 0.036, lp_ease);
                g = hf_mix(g, 0.038, lp_ease);
                b = hf_mix(b, 0.052, lp_ease);
            }

            // Filmic roll-off + micro dither
            r = r / (1.0 + r * 0.52);
            g = g / (1.0 + g * 0.52);
            b = b / (1.0 + b * 0.52);
            let grain = hf_dither(ix, iy);

            let off = (iy * tw + ix) * 4;
            out[off]     = hf_byte(r + grain);
            out[off + 1] = hf_byte(g + grain);
            out[off + 2] = hf_byte(b + grain);
            out[off + 3] = 255;
        }
    }

    // Pinpoint starlight glints in the upper twilight sky
    let star_vis = (1.0 - lp_ease) * hf_smooth(0.15, 0.90, t);
    if star_vis > 0.05 {
        for m in 28 {
            let mf = m as f32;
            let su = hf_fract(mf * 0.3819 + 0.07);
            let sv = 0.06 + hf_fract(mf * 0.6180 + 0.19) * 0.48;
            let twk = (0.35 + 0.65 * (sin((t * (1.4 + (m % 5) * 0.35) + mf * 2.9) as f64) as f32)) * star_vis * 0.58;
            if twk <= 0.05 { continue; }
            let cx = (su * tw) as! i64;
            let cy = (sv * th) as! i64;
            if cx >= 1 && cx < tw - 1 && cy >= 1 && cy < th - 1 {
                let off = (cy * tw + cx) * 4;
                out[off]     = hf_byte((out[off] / 255.0) + twk * 0.78);
                out[off + 1] = hf_byte((out[off + 1] / 255.0) + twk * 0.86);
                out[off + 2] = hf_byte((out[off + 2] / 255.0) + twk);
            }
        }
    }
}

fn upload_intro_bg(images: desktop::Images&, rev: i64&, t_sec: f32, leave_p: f32,
                   ptr_x: f32, ptr_y: f32, buf: u8[>..]&) -> kgpui::Asset {
    render_intro_bg(t_sec, leave_p, ptr_x, ptr_y, buf);
    rev += 1;
    let asset = kgpui::Asset { AUTH_BG_KEY, rev, AUTH_BG_W, AUTH_BG_H };
    let ok = desktop::upload_asset(images, asset, buf[..]);
    assert(ok);
    return asset;
}
