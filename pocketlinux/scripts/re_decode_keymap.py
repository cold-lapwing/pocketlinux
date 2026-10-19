#!/usr/bin/env python3
"""Decode a Linux `linux,keymap` matrix-keypad property.

Cell format (Documentation/devicetree/bindings/input/matrix-keymap.txt):
    32-bit big-endian:  row << 24 | column << 16 | linux-key-code

Usage: re_decode_keymap.py "0xa9 0x100b7 0x20069 ..."
"""
import sys

# Minimal Linux input keycode table (include/uapi/linux/input-event-codes.h)
KEYS = {
    1: "ESC", 2: "1", 3: "2", 4: "3", 5: "4", 6: "5", 7: "6", 8: "7", 9: "8",
    10: "9", 11: "0", 12: "MINUS", 13: "EQUAL", 14: "BACKSPACE", 15: "TAB",
    16: "Q", 17: "W", 18: "E", 19: "R", 20: "T", 21: "Y", 22: "U", 23: "I",
    24: "O", 25: "P", 26: "LEFTBRACE", 27: "RIGHTBRACE", 28: "ENTER",
    29: "LEFTCTRL", 30: "A", 31: "S", 32: "D", 33: "F", 34: "G", 35: "H",
    36: "J", 37: "K", 38: "L", 39: "SEMICOLON", 40: "APOSTROPHE", 41: "GRAVE",
    42: "LEFTSHIFT", 43: "BACKSLASH", 44: "Z", 45: "X", 46: "C", 47: "V",
    48: "B", 49: "N", 50: "M", 51: "COMMA", 52: "DOT", 53: "SLASH",
    54: "RIGHTSHIFT", 55: "KPASTERISK", 56: "LEFTALT", 57: "SPACE",
    58: "CAPSLOCK", 59: "F1", 60: "F2", 61: "F3", 62: "F4", 63: "F5", 64: "F6",
    65: "F7", 66: "F8", 67: "F9", 68: "F10", 86: "KPPLUS", 87: "F11",
    88: "F12", 96: "KPENTER", 98: "/", 102: "HOME", 103: "UP", 104: "PAGEUP",
    105: "LEFT", 106: "RIGHT", 107: "END", 108: "DOWN", 109: "PAGEDOWN",
    110: "INSERT", 111: "DELETE", 113: "MUTE", 114: "VOLUMEDOWN",
    115: "VOLUMEUP", 116: "POWER", 119: "PAUSE", 121: "KPCOMMA",
    125: "LEFTMETA", 126: "RIGHTMETA", 127: "COMPOSE",
    158: "BACK", 159: "FORWARD", 163: "NEXTSONG", 164: "PLAYPAUSE",
    165: "PREVIOUSSONG", 166: "STOPCD", 167: "RECORD", 168: "REWIND",
    169: "PHONE", 172: "HOMEPAGE", 173: "REFRESH", 174: "EXIT", 176: "EDIT",
    177: "SCROLLUP", 178: "SCROLLDOWN",
    183: "F13", 184: "F14", 185: "F15", 186: "F16", 187: "F17", 188: "F18",
    189: "F19", 190: "F20", 191: "F21", 192: "F22", 193: "F23", 194: "F24",
    222: "ALTERASE",
    0x20a: "(vendor 0x20a?)",
}


def main(argv):
    cells = []
    for a in argv[1:]:
        cells += [int(x, 0) for x in a.replace(",", " ").split()]
    print("| row | col | keycode | name |")
    print("|-----|-----|---------|------|")
    seen = set()
    for c in cells:
        row = (c >> 24) & 0xFF
        col = (c >> 16) & 0xFF
        code = c & 0xFFFF
        name = KEYS.get(code, "?")
        print("| %d | %d | 0x%x (%d) | %s |" % (row, col, code, code, name))
        seen.add((row, col))
    rows = sorted({r for r, _ in seen})
    cols = sorted({c for _, c in seen})
    print()
    print("matrix: %d rows x %d cols = %d positions, %d defined keys"
          % (len(rows), len(cols), len(rows) * len(cols), len(cells)))


if __name__ == "__main__":
    main(sys.argv)
