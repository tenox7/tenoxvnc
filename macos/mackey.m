/*
 * mackey.m - Mac keys to X keysyms.  Keys that type nothing go through a
 * table; the rest through the keyboard layout in use, so dead keys and the
 * characters of the Option layer come out the way the layout means them.
 * A release sends whatever its press did.
 *
 * Command is Alt to the server.  Option is not sent at all: it is how a Mac
 * types the characters other keyboards have AltGr for.  Caps Lock is not
 * sent either, the layout has already made the letters capitals.
 */

#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include "vncviewer.h"
#include "macvnc.h"

#define XK_BackSpace	0xff08
#define XK_Tab		0xff09
#define XK_Return	0xff0d
#define XK_Escape	0xff1b
#define XK_Home		0xff50
#define XK_Left		0xff51
#define XK_Up		0xff52
#define XK_Right	0xff53
#define XK_Down		0xff54
#define XK_Page_Up	0xff55
#define XK_Page_Down	0xff56
#define XK_End		0xff57
#define XK_Insert	0xff63
#define XK_Menu		0xff67
#define XK_Num_Lock	0xff7f
#define XK_KP_Enter	0xff8d
#define XK_KP_Multiply	0xffaa
#define XK_KP_Add	0xffab
#define XK_KP_Subtract	0xffad
#define XK_KP_Decimal	0xffae
#define XK_KP_Divide	0xffaf
#define XK_KP_0		0xffb0
#define XK_KP_Equal	0xffbd
#define XK_F1		0xffbe
#define XK_Shift_L	0xffe1
#define XK_Shift_R	0xffe2
#define XK_Control_L	0xffe3
#define XK_Control_R	0xffe4
#define XK_Alt_L	0xffe9
#define XK_Alt_R	0xffea
#define XK_Delete	0xffff
#define XK_EuroSign	0x20ac

/* the device dependent bits of the modifier flags, for left and right */
#define DEV_LCTL	0x00000001
#define DEV_LSHIFT	0x00000002
#define DEV_RSHIFT	0x00000004
#define DEV_LCMD	0x00000008
#define DEV_RCMD	0x00000010
#define DEV_RCTL	0x00002000

static const struct {
  unsigned short code;
  CARD32 sym;
} keyTable[] = {
  { kVK_Return, XK_Return },		{ kVK_Tab, XK_Tab },
  { kVK_Delete, XK_BackSpace },		{ kVK_Escape, XK_Escape },
  { kVK_ForwardDelete, XK_Delete },	{ kVK_Help, XK_Insert },
  { kVK_Home, XK_Home },		{ kVK_End, XK_End },
  { kVK_PageUp, XK_Page_Up },		{ kVK_PageDown, XK_Page_Down },
  { kVK_LeftArrow, XK_Left },		{ kVK_RightArrow, XK_Right },
  { kVK_UpArrow, XK_Up },		{ kVK_DownArrow, XK_Down },
  { kVK_F1, XK_F1 },			{ kVK_F2, XK_F1 + 1 },
  { kVK_F3, XK_F1 + 2 },		{ kVK_F4, XK_F1 + 3 },
  { kVK_F5, XK_F1 + 4 },		{ kVK_F6, XK_F1 + 5 },
  { kVK_F7, XK_F1 + 6 },		{ kVK_F8, XK_F1 + 7 },
  { kVK_F9, XK_F1 + 8 },		{ kVK_F10, XK_F1 + 9 },
  { kVK_F11, XK_F1 + 10 },		{ kVK_F12, XK_F1 + 11 },
  { kVK_F13, XK_F1 + 12 },		{ kVK_F14, XK_F1 + 13 },
  { kVK_F15, XK_F1 + 14 },		{ kVK_F16, XK_F1 + 15 },
  { kVK_F17, XK_F1 + 16 },		{ kVK_F18, XK_F1 + 17 },
  { kVK_F19, XK_F1 + 18 },		{ kVK_F20, XK_F1 + 19 },
  { kVK_ANSI_Keypad0, XK_KP_0 },	{ kVK_ANSI_Keypad1, XK_KP_0 + 1 },
  { kVK_ANSI_Keypad2, XK_KP_0 + 2 },	{ kVK_ANSI_Keypad3, XK_KP_0 + 3 },
  { kVK_ANSI_Keypad4, XK_KP_0 + 4 },	{ kVK_ANSI_Keypad5, XK_KP_0 + 5 },
  { kVK_ANSI_Keypad6, XK_KP_0 + 6 },	{ kVK_ANSI_Keypad7, XK_KP_0 + 7 },
  { kVK_ANSI_Keypad8, XK_KP_0 + 8 },	{ kVK_ANSI_Keypad9, XK_KP_0 + 9 },
  { kVK_ANSI_KeypadDecimal, XK_KP_Decimal },
  { kVK_ANSI_KeypadMultiply, XK_KP_Multiply },
  { kVK_ANSI_KeypadPlus, XK_KP_Add },
  { kVK_ANSI_KeypadMinus, XK_KP_Subtract },
  { kVK_ANSI_KeypadDivide, XK_KP_Divide },
  { kVK_ANSI_KeypadEquals, XK_KP_Equal },
  { kVK_ANSI_KeypadEnter, XK_KP_Enter },
  { kVK_ANSI_KeypadClear, XK_Num_Lock },	/* where a PC has Num Lock */
  { 0x6e, XK_Menu }			/* a PC keyboard's menu key */
};

static const struct {
  unsigned short code;
  NSUInteger devMask;
  CARD32 sym;
} modTable[] = {
  { kVK_Shift, DEV_LSHIFT, XK_Shift_L },
  { kVK_RightShift, DEV_RSHIFT, XK_Shift_R },
  { kVK_Control, DEV_LCTL, XK_Control_L },
  { kVK_RightControl, DEV_RCTL, XK_Control_R },
  { kVK_Command, DEV_LCMD, XK_Alt_L },
  { kVK_RightCommand, DEV_RCMD, XK_Alt_R }
};

/* what each key sent when it went down, by key code */
#define MAX_KEYS 128
static CARD32 sentSym[MAX_KEYS];
static UInt32 deadKeyState = 0;


static CARD32
SpecialKey(unsigned short code)
{
  int i;

  for (i = 0; i < (int)XtNumber(keyTable); i++)
    if (keyTable[i].code == code)
      return keyTable[i].sym;

  return 0;
}

static CARD32
CharToKeysym(UniChar c)
{
  if ((c >= 0x20 && c < 0x7f) || (c >= 0xa0 && c <= 0xff))
    return c;			/* Latin-1 is its own keysym */
  if (c == 0x20ac)
    return XK_EuroSign;
  if (c < 0x20 || (c >= 0x7f && c < 0xa0) || (c >= 0xf700 && c <= 0xf8ff))
    return 0;			/* control characters, Apple's function keys */
  return 0x01000000 | c;	/* the X keysym for any other Unicode */
}

static void
KeyUp(int code)
{
  if (code < 0 || code >= MAX_KEYS || !sentSym[code])
    return;

  SendKeyEvent(sentSym[code], False);
  sentSym[code] = 0;
}

static void
PressKey(int code, CARD32 sym)
{
  if (code >= 0 && code < MAX_KEYS)
    sentSym[code] = sym;
  SendKeyEvent(sym, True);
}

static void
ModifierEvent(NSEvent *e)
{
  NSUInteger flags = [e modifierFlags];
  int code = [e keyCode];
  int i;

  for (i = 0; i < (int)XtNumber(modTable); i++) {
    if (modTable[i].code != code)
      continue;
    if ((flags & modTable[i].devMask) && !sentSym[code])
      PressKey(code, modTable[i].sym);
    else if (!(flags & modTable[i].devMask))
      KeyUp(code);
    return;
  }
}

/* the characters a key types with the layout in use; Control and Command
   are left out, so Control-C is a C with Control held */
static int
Translate(NSEvent *e, UniChar *chars, int max)
{
  NSUInteger flags = [e modifierFlags];
  TISInputSourceRef src;
  CFDataRef layout;
  UInt32 mods = 0, options = 0, state;
  UInt32 *statep = &deadKeyState;
  UniCharCount n = 0;
  OSStatus err;

  if (flags & NSEventModifierFlagShift)
    mods |= shiftKey;
  if (flags & NSEventModifierFlagCapsLock)
    mods |= alphaLock;
  if (flags & NSEventModifierFlagOption)
    mods |= optionKey;

  /* with Control or Command down it is a shortcut over there: the plain
     key, no Option layer and nothing left half typed */
  if (flags & (NSEventModifierFlagControl | NSEventModifierFlagCommand)) {
    mods &= ~optionKey;
    options = kUCKeyTranslateNoDeadKeysMask;
    state = 0;
    statep = &state;
  }

  src = TISCopyCurrentKeyboardLayoutInputSource();
  if (!src)
    return 0;
  layout = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData);
  if (!layout) {
    CFRelease(src);
    return 0;
  }

  err = UCKeyTranslate((const UCKeyboardLayout *)CFDataGetBytePtr(layout),
		       [e keyCode], kUCKeyActionDown, (mods >> 8) & 0xff,
		       LMGetKbdType(), options, statep, (UniCharCount)max,
		       &n, chars);
  CFRelease(src);

  if (err != noErr)
    return 0;
  return (int)n;
}

void
MacKeyEvent(NSEvent *e)
{
  int code = [e keyCode];
  UniChar chars[8];
  CARD32 sym;
  int n, i;

  if (appData.viewOnly)
    return;

  switch ([e type]) {

  case NSEventTypeFlagsChanged:
    ModifierEvent(e);
    return;

  case NSEventTypeKeyUp:
    KeyUp(code);
    return;

  case NSEventTypeKeyDown:
    break;

  default:
    return;
  }

  /* auto repeat: the same again, without asking the layout twice */
  if ([e isARepeat] && code < MAX_KEYS && sentSym[code]) {
    SendKeyEvent(sentSym[code], True);
    return;
  }

  KeyUp(code);

  if ((sym = SpecialKey(code)) != 0) {
    deadKeyState = 0;
    PressKey(code, sym);
    return;
  }

  n = Translate(e, chars, (int)XtNumber(chars));

  /* the last character goes down and stays there, the ones before it -
     a dead key that did not compose - type */
  for (i = 0; i < n; i++) {
    if ((sym = CharToKeysym(chars[i])) == 0)
      continue;
    if (i < n - 1) {
      SendKeyEvent(sym, True);
      SendKeyEvent(sym, False);
    } else {
      PressKey(code, sym);
    }
  }
}

/* the window lost the keyboard: let go of everything the server holds */
void
MacReleaseKeys(void)
{
  int k, i;

  for (k = 0; k < MAX_KEYS; k++) {
    for (i = 0; i < (int)XtNumber(modTable); i++)
      if (modTable[i].code == k)
	break;
    if (i == (int)XtNumber(modTable))
      KeyUp(k);			/* the modifiers after the rest */
  }
  for (k = 0; k < MAX_KEYS; k++)
    KeyUp(k);
  deadKeyState = 0;
}
