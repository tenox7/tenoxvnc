/*
 * macxt.m - the X and Xt calls the shared code makes, done with Cocoa: the
 * command line options, the resources, the event loop and the socket input.
 * Also the real main(), which keeps stderr for an alert at exit.
 *
 * The viewer keeps its own loop, as under Xt: NSApp is never run, events
 * are pulled one at a time while the viewer waits for the server.
 */

#import <Cocoa/Cocoa.h>
#include <sys/time.h>
#include <limits.h>
#include "vncviewer.h"
#include "macvnc.h"

#undef main

Bool macQuietExit = False;

struct _MacWidget { int unused; };
struct _MacDisplay { int unused; };
struct _MacAppContext { int unused; };
static struct _MacWidget toplevelRec;
static struct _MacDisplay displayRec;
static struct _MacAppContext appRec;

/* resources set on the command line, by name without the leading '*' */
#define MAX_CMD_RES 64
static struct { char *name; char *value; } cmdRes[MAX_CMD_RES];
static int nCmdRes = 0;

/* the one input source: the server socket */
static XtInputCallbackProc inputProc = NULL;
static XtPointer inputClosure;
static int inputSock = -1;
static CFFileDescriptorRef inputFd = NULL;
static CFRunLoopSourceRef inputSource = NULL;

/* an event of our own, posted to end the wait for the next one */
#define WAKE_SUBTYPE 0x7e57

/* stderr goes to a temp file, shown at exit unless quitting was asked for */
#define LOG_LINES_EARLY	60	/* before the window is up: usage and the like */
#define LOG_LINES_LATE	3	/* after: what ended the session */
static Bool logging = False;
static Bool windowShown = False;


/*
 * Command line options, as XtVaAppInitialize parses them: an option may be
 * cut down to any prefix that is still unique.
 */

static XrmOptionDescRec *
FindOption(XrmOptionDescRec *opts, Cardinal n, const char *arg)
{
  XrmOptionDescRec *found = NULL;
  size_t len = strlen(arg);
  Cardinal i;

  for (i = 0; i < n; i++)
    if (strcmp(opts[i].option, arg) == 0)
      return &opts[i];

  for (i = 0; i < n; i++) {
    if (strncmp(opts[i].option, arg, len) == 0) {
      if (found)
	return NULL;		/* ambiguous */
      found = &opts[i];
    }
  }

  return found;
}

static void
AddCmdRes(char *specifier, char *value)
{
  if (nCmdRes == MAX_CMD_RES)
    return;

  if (*specifier == '*' || *specifier == '.')
    specifier++;
  cmdRes[nCmdRes].name = specifier;
  cmdRes[nCmdRes].value = value;
  nCmdRes++;
}

static char *
CmdRes(const char *name)
{
  int i;

  for (i = nCmdRes - 1; i >= 0; i--)	/* the last one given wins */
    if (strcmp(cmdRes[i].name, name) == 0)
      return cmdRes[i].value;

  return NULL;
}

Widget
XtVaAppInitialize(XtAppContext *app, String appClass,
		  XrmOptionDescRec *opts, Cardinal numOpts,
		  int *argc, char **argv, String *fallback, ...)
{
  int i = 1, j;

  while (i < *argc) {
    XrmOptionDescRec *o;
    int used = 1;

    if (strcmp(argv[i], "-geometry") == 0 && i + 1 < *argc) {
      MacSetGeometry(argv[i + 1]);
      used = 2;
    } else if (argv[i][0] == '-' &&
	       (o = FindOption(opts, numOpts, argv[i])) != NULL) {
      if (o->argKind == XrmoptionSepArg) {
	if (i + 1 >= *argc) {
	  i++;			/* left for usage() */
	  continue;
	}
	AddCmdRes(o->specifier, argv[i + 1]);
	used = 2;
      } else {
	AddCmdRes(o->specifier, (char *)o->value);
      }
    } else {
      i++;
      continue;
    }

    for (j = i; j + used < *argc; j++)
      argv[j] = argv[j + used];
    *argc -= used;
    argv[*argc] = NULL;
  }

  *app = &appRec;
  return &toplevelRec;
}

void
XtGetApplicationResources(Widget w, XtPointer base, XtResource *res,
			  Cardinal num, void *args, Cardinal numArgs)
{
  Cardinal i;

  for (i = 0; i < num; i++) {
    char *field = (char *)base + res[i].resource_offset;
    char *value = CmdRes(res[i].resource_name);

    if (strcmp(res[i].resource_type, XtRString) == 0) {
      char *s = value ? value : (char *)res[i].default_addr;

      memcpy(field, &s, sizeof(s));
    } else {
      int n;

      if (!value)
	n = (int)(long)res[i].default_addr;
      else if (strcmp(res[i].resource_type, XtRBool) == 0)
	n = (strcasecmp(value, "true") == 0 || strcasecmp(value, "on") == 0 ||
	     strcasecmp(value, "yes") == 0 || strcmp(value, "1") == 0);
      else
	n = atoi(value);
      memcpy(field, &n, sizeof(n));
    }
  }
}

void
XtAppAddActions(XtAppContext app, XtActionsRec *actions, Cardinal num)
{
}


/*
 * The event loop.  Dispatching is all the viewer ever does while it waits
 * for the server, the same as under Xt.  Keys for the desktop window go
 * straight to mackey.m: NSApp would eat the key ups of Command keys.
 */

static void
PostWake(void)
{
  NSEvent *e = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
			 location:NSZeroPoint modifierFlags:0 timestamp:0
		     windowNumber:0 context:nil subtype:WAKE_SUBTYPE
			    data1:0 data2:0];
  [NSApp postEvent:e atStart:NO];
}

static Bool
DesktopKeyEvent(NSEvent *e)
{
  NSEventType t = [e type];
  NSMenu *main;
  NSInteger i;

  if (t != NSEventTypeKeyDown && t != NSEventTypeKeyUp &&
      t != NSEventTypeFlagsChanged)
    return False;

  if (!macWindow || [e window] != macWindow || ![macWindow isKeyWindow])
    return False;

  /* Command keys for the menus here; any other goes to the server as Alt.
     The Edit menu is left out: Command-C is Alt-C over there. */
  if (t == NSEventTypeKeyDown &&
      ([e modifierFlags] & NSEventModifierFlagCommand)) {
    main = [NSApp mainMenu];
    for (i = 0; i < [main numberOfItems]; i++) {
      NSMenu *sub = [[main itemAtIndex:i] submenu];

      if (sub && ![[sub title] isEqualToString:@"Edit"] &&
	  [sub performKeyEquivalent:e])
	return True;
    }
  }

  if (t == NSEventTypeKeyDown && [e keyCode] == 100) {	/* F8 */
    if (![e isARepeat])
      ShowPopup(NULL, NULL, NULL, NULL);
    return True;
  }
  if (t == NSEventTypeKeyUp && [e keyCode] == 100)
    return True;

  MacKeyEvent(e);
  return True;
}

static void
Dispatch(NSEvent *e)
{
  if (!e)
    return;

  if ([e type] == NSEventTypeApplicationDefined &&
      [e subtype] == WAKE_SUBTYPE)
    return;

  if (DesktopKeyEvent(e))
    return;

  [NSApp sendEvent:e];
}

static double
Now(void)
{
  struct timeval tv;

  gettimeofday(&tv, NULL);
  return tv.tv_sec + tv.tv_usec / 1e6;
}

/* Asking the window server costs more than asking Xt does, and the main
   loop asks between every two server messages: a few times a frame is
   plenty to keep the input flowing.  Once there is one, the rest of them
   are asked for at once. */
XtInputMask
XtAppPending(XtAppContext app)
{
  static double last = 0;
  static Bool hadOne = False;
  double now = Now();
  NSEvent *e;

  if (!hadOne && now - last < 0.004 && now >= last)
    return 0;
  last = now;

  @autoreleasepool {
    e = [NSApp nextEventMatchingMask:NSEventMaskAny
			   untilDate:[NSDate distantPast]
			      inMode:NSDefaultRunLoopMode dequeue:NO];
  }
  hadOne = e != nil;
  return hadOne ? XtIMAll : 0;
}

void
XtAppProcessEvent(XtAppContext app, XtInputMask mask)
{
  @autoreleasepool {
    Dispatch([NSApp nextEventMatchingMask:NSEventMaskAny
				untilDate:[NSDate distantFuture]
				   inMode:NSDefaultRunLoopMode dequeue:YES]);
  }
}

static void
SocketReady(CFFileDescriptorRef f, CFOptionFlags types, void *info)
{
  XtInputCallbackProc proc = inputProc;
  int fd = inputSock;
  XtInputId id = 1;

  if (proc && f == inputFd)
    proc(inputClosure, &fd, &id);

  PostWake();			/* or the wait goes on until the next event */
}

XtInputId
XtAppAddInput(XtAppContext app, int source, XtPointer condition,
	      XtInputCallbackProc proc, XtPointer closure)
{
  if (inputFd && inputSock != source) {
    CFRunLoopRemoveSource(CFRunLoopGetMain(), inputSource,
			  kCFRunLoopCommonModes);
    CFRelease(inputSource);
    CFFileDescriptorInvalidate(inputFd);
    CFRelease(inputFd);
    inputFd = NULL;
  }

  if (!inputFd) {
    inputFd = CFFileDescriptorCreate(NULL, source, false, SocketReady, NULL);
    if (!inputFd) {
      fprintf(stderr, "Cannot watch the server socket\n");
      exit(1);
    }
    inputSource = CFFileDescriptorCreateRunLoopSource(NULL, inputFd, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), inputSource,
		       kCFRunLoopCommonModes);
  }

  inputProc = proc;
  inputClosure = closure;
  inputSock = source;

  /* off and on again every time: a socket may reuse a closed one's number */
  CFFileDescriptorDisableCallBacks(inputFd, kCFFileDescriptorReadCallBack);
  CFFileDescriptorEnableCallBacks(inputFd, kCFFileDescriptorReadCallBack);
  return 1;
}

void
XtRemoveInput(XtInputId id)
{
  inputProc = NULL;
  if (inputFd)
    CFFileDescriptorDisableCallBacks(inputFd, kCFFileDescriptorReadCallBack);
}


/*
 * The rest of what the shared code asks of X.  There is one window, so the
 * widgets, windows and the display are all just tokens.
 */

Display *
XtDisplay(Widget w)
{
  return &displayRec;
}

Window
XtWindow(Widget w)
{
  return 1;
}

Atom
XInternAtom(Display *dpy, const char *name, Bool onlyIfExists)
{
  return 1;
}

void
XtRealizeWidget(Widget w)
{
  [macWindow makeKeyAndOrderFront:nil];
  MacActivate();
  windowShown = True;
}

void
XtVaSetValues(Widget w, ...)
{
}

int
XBell(Display *dpy, int percent)
{
  NSBeep();
  return 0;
}

int
XMapRaised(Display *dpy, Window w)
{
  if ([macWindow isMiniaturized])
    [macWindow deminiaturize:nil];
  [macWindow orderFront:nil];
  MacActivate();
  return 0;
}

int
XSync(Display *dpy, Bool discard)
{
  MacFlush(True);
  return 0;
}

int
XStoreColor(Display *dpy, Colormap cmap, XColor *color)
{
  return 0;			/* we never ask for a colormapped format */
}

int
XChangeGC(Display *dpy, GC gc, unsigned long mask, XGCValues *values)
{
  return 0;
}

void
MacActivate(void)
{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
  [NSApp activateIgnoringOtherApps:YES];
#pragma clang diagnostic pop
}


/*
 * The application: its menu bar, and the Dock's Quit, which comes here as
 * an Apple event.
 */

@interface TVAppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation TVAppDelegate

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)a
{
  Quit(NULL, NULL, NULL, NULL);
  return NSTerminateNow;
}

- (void)about:(id)sender
{
  NSAlert *a = [[NSAlert alloc] init];

  [a setMessageText:@"TenoxVNC " TENOXVNC_VERSION];
  [a setInformativeText:@"TightVNC 1.3.10 viewer with TigerVNC backports.\n"
			"https://github.com/tenox7/tenoxvnc"];
  [a runModal];
}

- (void)settings:(id)sender
{
  if (macWindow)
    ShowSettings(NULL, NULL, NULL, NULL);
}

- (void)quit:(id)sender
{
  Quit(NULL, NULL, NULL, NULL);
}

@end

static TVAppDelegate *appDelegate;

static NSMenuItem *
AddItem(NSMenu *m, NSString *title, SEL action, NSString *key, id target)
{
  NSMenuItem *it = [m addItemWithTitle:title action:action
			  keyEquivalent:key];

  [it setTarget:target];
  return it;
}

static void
MakeMenuBar(void)
{
  NSMenu *bar = [[NSMenu alloc] init];
  NSMenu *app = [[NSMenu alloc] initWithTitle:@"TenoxVNC"];
  NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
  NSMenu *conn = MacConnectionMenu();
  NSMenu *win = [[NSMenu alloc] initWithTitle:@"Window"];
  NSMenuItem *it;

  AddItem(app, @"About TenoxVNC", @selector(about:), @"", appDelegate);
  [app addItem:[NSMenuItem separatorItem]];
  AddItem(app, @"Settings...", @selector(settings:), @"", appDelegate);
  [app addItem:[NSMenuItem separatorItem]];
  AddItem(app, @"Hide TenoxVNC", @selector(hide:), @"h", nil);
  it = AddItem(app, @"Hide Others", @selector(hideOtherApplications:),
	       @"h", nil);
  [it setKeyEquivalentModifierMask:NSEventModifierFlagCommand |
				   NSEventModifierFlagOption];
  AddItem(app, @"Show All", @selector(unhideAllApplications:), @"", nil);
  [app addItem:[NSMenuItem separatorItem]];
  AddItem(app, @"Quit TenoxVNC", @selector(quit:), @"q", appDelegate);

  /* for the text fields of the dialogs */
  AddItem(edit, @"Cut", @selector(cut:), @"x", nil);
  AddItem(edit, @"Copy", @selector(copy:), @"c", nil);
  AddItem(edit, @"Paste", @selector(paste:), @"v", nil);
  AddItem(edit, @"Select All", @selector(selectAll:), @"a", nil);

  AddItem(win, @"Minimize", @selector(performMiniaturize:), @"", nil);
  AddItem(win, @"Zoom", @selector(performZoom:), @"", nil);
  [NSApp setWindowsMenu:win];

  [[bar addItemWithTitle:@"" action:NULL keyEquivalent:@""] setSubmenu:app];
  [[bar addItemWithTitle:@"" action:NULL keyEquivalent:@""] setSubmenu:edit];
  [[bar addItemWithTitle:@"" action:NULL keyEquivalent:@""] setSubmenu:conn];
  [[bar addItemWithTitle:@"" action:NULL keyEquivalent:@""] setSubmenu:win];
  [NSApp setMainMenu:bar];
}


/*
 * stderr has nowhere to go when the app is started from the Finder, so it
 * goes to a temp file, and what it says is put up when the viewer exits on
 * its own: usage, a failed connection, a dropped one.  Started from a
 * terminal it stays there.
 */

static void
OpenLog(void)
{
  char path[PATH_MAX];
  const char *dir = getenv("TMPDIR");
  int fd;

  if (isatty(2))
    return;

  snprintf(path, sizeof(path), "%s/tenoxvnc.XXXXXX", dir ? dir : "/tmp");
  if ((fd = mkstemp(path)) < 0)
    return;
  close(fd);

  if (!freopen(path, "w+", stderr)) {
    unlink(path);
    return;
  }
  unlink(path);			/* gone once stderr is closed */
  setvbuf(stderr, NULL, _IONBF, 0);
  logging = True;
}

static void
ShowLog(void)
{
  char buf[2048];
  long end, start;
  int n, i, lines, maxLines;
  char *p;

  if (!logging)
    return;
  logging = False;

  fflush(stderr);
  end = ftell(stderr);
  if (macQuietExit || end <= 0)
    return;

  start = end > (long)sizeof(buf) - 1 ? end - (long)sizeof(buf) + 1 : 0;
  fseek(stderr, start, SEEK_SET);
  n = (int)fread(buf, 1, sizeof(buf) - 1, stderr);
  buf[n > 0 ? n : 0] = '\0';

  /* keep the last few lines, dropping the one cut in half at the front */
  maxLines = windowShown ? LOG_LINES_LATE : LOG_LINES_EARLY;
  i = (int)strlen(buf);
  while (i > 0 && buf[i - 1] == '\n')
    buf[--i] = '\0';
  for (lines = 0; i > 0; i--)
    if (buf[i - 1] == '\n' && ++lines == maxLines)
      break;
  if (i == 0 && start > 0 && (p = strchr(buf, '\n')) != NULL)
    i = (int)(p - buf) + 1;
  if (!buf[i])
    return;

  @autoreleasepool {
    NSAlert *a = [[NSAlert alloc] init];
    NSString *text = [[NSString alloc] initWithBytes:buf + i
					      length:strlen(buf + i)
					    encoding:NSISOLatin1StringEncoding];

    [macWindow orderOut:nil];	/* nothing is drawn or sent from here on */
    [a setMessageText:@"TenoxVNC"];
    [a setInformativeText:text ? text : @""];
    MacActivate();
    [a runModal];
  }
}


/*
 * The real main.  vncviewer.c's own main is MacMain, which it is once the
 * application and the log are ready.
 */

int
main(int argc, char **argv)
{
  char *name;
  int i, j;

  @autoreleasepool {
    /* the Finder of old passes the process serial number */
    for (i = j = 1; i < argc; i++)
      if (strncmp(argv[i], "-psn_", 5) != 0)
	argv[j++] = argv[i];
    argc = j;
    argv[argc] = NULL;

    /* messages and usage name the program, not the path it was run from */
    name = strrchr(argv[0], '/');
    argv[0] = name ? name + 1 : argv[0];

    OpenLog();
    atexit(ShowLog);

    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    appDelegate = [[TVAppDelegate alloc] init];
    [NSApp setDelegate:appDelegate];
    MakeMenuBar();
    [NSApp finishLaunching];
    MacActivate();

    return MacMain(argc, argv);
  }
}
