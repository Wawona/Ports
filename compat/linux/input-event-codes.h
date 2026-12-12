/* Subset of Linux UAPI input-event-codes.h (GPL-2.0 WITH Linux-syscall-note).
 * Values copied from the kernel header used by Wayland clients. They are
 * protocol numbers, not a Darwin kernel evdev driver. Linux 6.12:
 * BTN_LEFT 0x110, BTN_RIGHT 0x111, BTN_MIDDLE 0x112, BTN_SIDE 0x113,
 * BTN_EXTRA 0x114, BTN_FORWARD 0x115, BTN_BACK 0x116, BTN_TASK 0x117,
 * BTN_TOOL_PEN 0x140 through BTN_TOOL_QUADTAP 0x14f, including
 * BTN_STYLUS3 0x149, BTN_STYLUS 0x14b, BTN_STYLUS2 0x14c.
 * Darwin has no linux/input.h. */
#ifndef _INPUT_EVENT_CODES_H
#define _INPUT_EVENT_CODES_H
#define BTN_MISC 0x100
#define BTN_MOUSE 0x110
#define BTN_LEFT 0x110
#define BTN_RIGHT 0x111
#define BTN_MIDDLE 0x112
#define BTN_SIDE 0x113
#define BTN_EXTRA 0x114
#define BTN_FORWARD 0x115
#define BTN_BACK 0x116
#define BTN_TASK 0x117
#define BTN_DIGI 0x140
#define BTN_TOOL_PEN 0x140
#define BTN_TOOL_RUBBER 0x141
#define BTN_TOOL_BRUSH 0x142
#define BTN_TOOL_PENCIL 0x143
#define BTN_TOOL_AIRBRUSH 0x144
#define BTN_TOOL_FINGER 0x145
#define BTN_TOOL_MOUSE 0x146
#define BTN_TOOL_LENS 0x147
#define BTN_TOOL_QUINTTAP 0x148
#define BTN_STYLUS3 0x149
#define BTN_TOUCH 0x14a
#define BTN_STYLUS 0x14b
#define BTN_STYLUS2 0x14c
#define BTN_TOOL_DOUBLETAP 0x14d
#define BTN_TOOL_TRIPLETAP 0x14e
#define BTN_TOOL_QUADTAP 0x14f
#endif
