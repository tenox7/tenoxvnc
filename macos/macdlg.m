/*
 * macdlg.m - the connection, password and settings dialogs, as modal
 * panels.  The Cocoa side of dialogs.c: the same fields, the same rules
 * about when each one shows.
 */

#import <Cocoa/Cocoa.h>
#include "vncviewer.h"
#include "macvnc.h"

#define HOST_LEN	255
#define PASS_LEN	63

#define PANEL_W		440
#define MARGIN		20

enum { DLG_CONNECT, DLG_PASSWORD, DLG_SETTINGS };

static Bool dlgInUse = False;
static char dlgHost[HOST_LEN + 1];
static char dlgPass[PASS_LEN + 1];
Bool connectDialogUsed = False;

/* the encoding radio buttons, left to right */
static const int encVals[] = {
  -1, rfbEncodingTight, rfbEncodingZRLE, rfbEncodingHextile, rfbEncodingRaw
};
static NSString *encNames[] = { @"Auto", @"Tight", @"ZRLE", @"Hextile", @"Raw" };
static NSString *colorNames[] = { @"Full", @"Medium", @"Low", @"Very low" };


@interface TVDialog : NSObject
{
@public
  int mode;
  NSPanel *panel;
  NSTextField *server;
  NSSecureTextField *password;
  NSButton *shared, *viewOnly, *continuous, *resize, *jpeg;
  NSButton *enc[5], *color[4];
  NSTextField *qualityLabel;
  NSPopUpButton *quality, *compress;
}
@end

@implementation TVDialog

- (void)ok:(id)sender
{
  [NSApp stopModalWithCode:NSModalResponseOK];
}

- (void)cancel:(id)sender
{
  [NSApp stopModalWithCode:NSModalResponseCancel];
}

- (void)jpeg:(id)sender
{
  BOOL on = [jpeg state] == NSControlStateValueOn;

  [quality setEnabled:on];
  [qualityLabel setTextColor:on ? [NSColor controlTextColor]
				: [NSColor disabledControlTextColor]];
}

- (void)encRadio:(id)sender
{
  int i;

  for (i = 0; i < 5; i++)
    [enc[i] setState:enc[i] == sender ? NSControlStateValueOn
				       : NSControlStateValueOff];
}

- (void)colorRadio:(id)sender
{
  int i;

  for (i = 0; i < 4; i++)
    [color[i] setState:color[i] == sender ? NSControlStateValueOn
					   : NSControlStateValueOff];
}

@end


/*
 * The panel is laid out top down, with each frame's y counted from the top
 * for now; Flip turns them round once the height is known.
 */

static NSTextField *
Label(NSView *v, NSString *s, CGFloat x, CGFloat t, CGFloat w)
{
  NSTextField *f = [[NSTextField alloc]
		     initWithFrame:NSMakeRect(x, t, w, 17)];

  [f setStringValue:s];
  [f setBezeled:NO];
  [f setDrawsBackground:NO];
  [f setEditable:NO];
  [f setSelectable:NO];
  [v addSubview:f];
  return f;
}

static NSButton *
Button(NSView *v, NSString *s, NSButtonType type, CGFloat x, CGFloat t,
       CGFloat w, id target, SEL action)
{
  NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(x, t, w, 18)];

  [b setButtonType:type];
  [b setTitle:s];
  [b setTarget:target];
  [b setAction:action];
  [v addSubview:b];
  return b;
}

static NSPopUpButton *
Popup(NSView *v, CGFloat x, CGFloat t, CGFloat w)
{
  NSPopUpButton *p = [[NSPopUpButton alloc]
		       initWithFrame:NSMakeRect(x, t - 3, w, 25)
			   pullsDown:NO];

  [v addSubview:p];
  return p;
}

static void
Box(NSView *v, NSString *title, CGFloat t, CGFloat h)
{
  NSBox *b = [[NSBox alloc]
	       initWithFrame:NSMakeRect(MARGIN - 3, t, PANEL_W - 2 * MARGIN + 6,
					h)];

  [b setTitle:title];
  [v addSubview:b positioned:NSWindowBelow relativeTo:nil];
}

static void
Flip(NSView *v, CGFloat height)
{
  for (NSView *s in [v subviews]) {
    NSRect f = [s frame];

    f.origin.y = height - f.origin.y - f.size.height;
    [s setFrame:f];
  }
}

static void
SetOn(NSButton *b, Bool on)
{
  [b setState:on ? NSControlStateValueOn : NSControlStateValueOff];
}

static Bool
IsOn(NSButton *b)
{
  return [b state] == NSControlStateValueOn;
}

/* the options, which all three but the password dialog have; t is where
   they start and the return is where they end */
static CGFloat
AddOptions(TVDialog *d, NSView *v, CGFloat t)
{
  CGFloat col2 = MARGIN + 200, x;
  int i;

  Box(v, @"Session", t, 76);
  t += 26;
  d->shared = Button(v, @"Shared", NSButtonTypeSwitch, MARGIN + 10, t, 180,
		     nil, NULL);
  d->viewOnly = Button(v, @"View only", NSButtonTypeSwitch, col2, t, 190,
		       nil, NULL);
  t += 22;
  d->continuous = Button(v, @"Continuous updates", NSButtonTypeSwitch,
			 MARGIN + 10, t, 180, nil, NULL);
  d->resize = Button(v, @"Resize remote desktop", NSButtonTypeSwitch, col2, t,
		     190, nil, NULL);
  t += 36;

  Box(v, @"Encoding", t, 84);
  t += 26;
  for (i = 0, x = MARGIN + 10; i < 5; i++, x += 78)
    d->enc[i] = Button(v, encNames[i], NSButtonTypeRadio, x, t, 76, d,
		       @selector(encRadio:));
  t += 28;
  d->jpeg = Button(v, @"JPEG", NSButtonTypeSwitch, MARGIN + 10, t, 70, d,
		   @selector(jpeg:));
  d->qualityLabel = Label(v, @"Quality:", MARGIN + 84, t, 56);
  d->quality = Popup(v, MARGIN + 140, t, 64);
  Label(v, @"Compress:", MARGIN + 220, t, 70);
  d->compress = Popup(v, MARGIN + 292, t, 86);
  t += 38;

  Box(v, @"Color", t, 52);
  t += 26;
  for (i = 0, x = MARGIN + 10; i < 4; i++, x += 96)
    d->color[i] = Button(v, colorNames[i], NSButtonTypeRadio, x, t, 94, d,
			 @selector(colorRadio:));
  t += 34;

  return t;
}

static void
InitOptions(TVDialog *d)
{
  int i;

  SetOn(d->shared, appData.shareDesktop);
  SetOn(d->viewOnly, appData.viewOnly);
  SetOn(d->continuous, appData.useContinuousUpdates);
  SetOn(d->resize, appData.useRemoteResize);

  for (i = 0; i < 5; i++)
    SetOn(d->enc[i], encVals[i] == appData.preferredEncoding);

  SetOn(d->jpeg, appData.enableJPEG);
  for (i = 0; i <= 9; i++)
    [d->quality addItemWithTitle:[NSString stringWithFormat:@"%d", i]];
  [d->quality selectItemAtIndex:
		(appData.qualityLevel >= 0 && appData.qualityLevel <= 9)
		? appData.qualityLevel : 5];
  [d jpeg:nil];

  /* the first entry asks the server for nothing, as -1 does */
  [d->compress addItemWithTitle:@"Auto"];
  for (i = 0; i <= 9; i++)
    [d->compress addItemWithTitle:[NSString stringWithFormat:@"%d", i]];
  [d->compress selectItemAtIndex:
		 (appData.compressLevel >= 0 && appData.compressLevel <= 9)
		 ? appData.compressLevel + 1 : 0];

  for (i = 0; i < 4; i++)
    SetOn(d->color[i], i == appData.colorLevel);

  /* what a session we did not dial ourselves cannot change */
  if (d->mode == DLG_SETTINGS) {
    [d->shared setEnabled:!listenSpecified];
    for (i = 0; i < 4; i++)
      [d->color[i] setEnabled:!listenSpecified && ColorLevelSettable()];
  }
}

static void
ReadOptions(TVDialog *d)
{
  int i;

  appData.shareDesktop = IsOn(d->shared);
  appData.viewOnly = IsOn(d->viewOnly);
  appData.useContinuousUpdates = IsOn(d->continuous);
  appData.useRemoteResize = IsOn(d->resize);

  for (i = 0; i < 5; i++)
    if (IsOn(d->enc[i]))
      appData.preferredEncoding = encVals[i];

  appData.enableJPEG = IsOn(d->jpeg);
  appData.qualityLevel = (int)[d->quality indexOfSelectedItem];
  appData.compressLevel = (int)[d->compress indexOfSelectedItem] - 1;

  for (i = 0; i < 4; i++)
    if (IsOn(d->color[i]))
      appData.colorLevel = i;
}

static void
CopyField(NSTextField *f, char *buf, size_t size)
{
  const char *s = [[f stringValue] UTF8String];

  strncpy(buf, s ? s : "", size - 1);
  buf[size - 1] = '\0';
}

static int
DlgRun(int mode, const char *message)
{
  static NSString *titles[] = { @"Connect", @"Password", @"Settings" };
  TVDialog *d;
  NSView *v;
  NSButton *ok, *cancel;
  NSTextField *first = nil;
  CGFloat t = MARGIN, labelW = 76;
  NSModalResponse res;

  if (dlgInUse)
    return NSModalResponseCancel;

  if (mode == DLG_CONNECT && dlgHost[0] == '\0' && vncServerHost[0] != '\0') {
    if (vncServerPort >= SERVER_PORT_OFFSET &&
	vncServerPort < SERVER_PORT_OFFSET + 100)
      snprintf(dlgHost, sizeof(dlgHost), "%.240s:%d", vncServerHost,
	       vncServerPort - SERVER_PORT_OFFSET);
    else
      snprintf(dlgHost, sizeof(dlgHost), "%.240s::%d", vncServerHost,
	       vncServerPort);
  }

  dlgInUse = True;

  @autoreleasepool {
    d = [[TVDialog alloc] init];
    d->mode = mode;
    d->panel = [[NSPanel alloc]
		 initWithContentRect:NSMakeRect(0, 0, PANEL_W, 100)
			   styleMask:NSWindowStyleMaskTitled
			     backing:NSBackingStoreBuffered defer:YES];
    [d->panel setTitle:[NSString stringWithFormat:@"TenoxVNC %s - %@",
			TENOXVNC_VERSION, titles[mode]]];
    [d->panel setAutorecalculatesKeyViewLoop:YES];
    v = [d->panel contentView];

    if (mode == DLG_CONNECT) {
      NSTextField *msg = Label(v, message ? [NSString stringWithUTF8String:
					      message] : @"",
			       MARGIN, t, PANEL_W - 2 * MARGIN);

      [msg setTextColor:[NSColor systemRedColor]];
      [[msg cell] setLineBreakMode:NSLineBreakByTruncatingTail];
      [msg setToolTip:[msg stringValue]];
      t += 26;

      Label(v, @"Server:", MARGIN, t + 2, labelW);
      d->server = [[NSTextField alloc]
		    initWithFrame:NSMakeRect(MARGIN + labelW, t,
					     PANEL_W - 2 * MARGIN - labelW,
					     22)];
      [d->server setStringValue:[NSString stringWithUTF8String:dlgHost]];
      [v addSubview:d->server];
      first = d->server;
      t += 30;
    }

    if (mode != DLG_SETTINGS) {
      Label(v, @"Password:", MARGIN, t + 2, labelW);
      d->password = [[NSSecureTextField alloc]
		      initWithFrame:NSMakeRect(MARGIN + labelW, t,
					       PANEL_W - 2 * MARGIN - labelW,
					       22)];
      [d->password setStringValue:[NSString stringWithUTF8String:dlgPass]];
      [v addSubview:d->password];
      /* a message means the last try failed, nearly always the password */
      if (!first || message)
	first = d->password;
      t += 34;
    }

    if (mode != DLG_PASSWORD) {
      t = AddOptions(d, v, t);
      InitOptions(d);
    }

    t += 6;
    cancel = [[NSButton alloc]
	       initWithFrame:NSMakeRect(PANEL_W - MARGIN - 200, t, 96, 32)];
    [cancel setBezelStyle:NSBezelStyleRounded];
    [cancel setTitle:@"Cancel"];
    [cancel setKeyEquivalent:@"\033"];
    [cancel setTarget:d];
    [cancel setAction:@selector(cancel:)];
    [v addSubview:cancel];

    ok = [[NSButton alloc]
	   initWithFrame:NSMakeRect(PANEL_W - MARGIN - 100, t, 104, 32)];
    [ok setBezelStyle:NSBezelStyleRounded];
    [ok setTitle:mode == DLG_CONNECT ? @"Connect" :
		 mode == DLG_SETTINGS ? @"Apply" : @"OK"];
    [ok setKeyEquivalent:@"\r"];
    [ok setTarget:d];
    [ok setAction:@selector(ok:)];
    [v addSubview:ok];
    t += 32 + MARGIN - 6;

    [d->panel setContentSize:NSMakeSize(PANEL_W, t)];
    Flip(v, t);

    if (macWindow && [macWindow isVisible] && ![macWindow isMiniaturized]) {
      NSRect o = [macWindow frame], p = [d->panel frame];

      [d->panel setFrameOrigin:
		  NSMakePoint(NSMidX(o) - p.size.width / 2,
			      NSMidY(o) - p.size.height / 2)];
    } else {
      [d->panel center];
    }

    MacActivate();
    [d->panel makeKeyAndOrderFront:nil];
    if (first)
      [d->panel makeFirstResponder:first];

    res = [NSApp runModalForWindow:d->panel];

    if (res == NSModalResponseOK) {
      if (mode == DLG_CONNECT)
	CopyField(d->server, dlgHost, sizeof(dlgHost));
      if (mode != DLG_SETTINGS)
	CopyField(d->password, dlgPass, sizeof(dlgPass));
      if (mode != DLG_PASSWORD)
	ReadOptions(d);
    }

    [d->panel orderOut:nil];
  }

  dlgInUse = False;
  return res == NSModalResponseOK ? NSModalResponseOK : NSModalResponseCancel;
}

char *
DoConnectDialog(const char *message)
{
  char *name;

  for (;;) {
    if (DlgRun(DLG_CONNECT, message) != NSModalResponseOK) {
      macQuietExit = True;
      Cleanup();
      exit(1);
    }

    if (dlgHost[0] != '\0')
      break;

    message = "Enter the VNC server to connect to.";
  }

  connectDialogUsed = True;
  name = malloc(strlen(dlgHost) + 1);
  if (name)
    strcpy(name, dlgHost);
  return name;
}

void
AskForServer(const char *message)
{
  for (;;) {
    char *name = DoConnectDialog(message);
    Bool ok = name && SetServerName(name);

    free(name);
    if (ok)
      return;

    message = connErrorMsg;
  }
}

char *
DoPasswordDialog()
{
  if (connectDialogUsed)
    return dlgPass;

  if (DlgRun(DLG_PASSWORD, NULL) != NSModalResponseOK) {
    macQuietExit = True;
    Cleanup();
    exit(1);
  }

  return dlgPass;
}

void
ForgetPassword(void)
{
  memset(dlgPass, 0, sizeof(dlgPass));
  ForgetSessionPassword();
}

Bool
DoSettingsDialog(void)
{
  return DlgRun(DLG_SETTINGS, NULL) == NSModalResponseOK;
}

void
CancelDialog(Widget w, XEvent *event, String *params, Cardinal *num_params)
{
}
