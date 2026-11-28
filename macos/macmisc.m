/*
 * macmisc.m - the clipboard, and what is left of misc.c and listen.c.
 */

#import <Cocoa/Cocoa.h>
#include "vncviewer.h"
#include "macvnc.h"

Bool listenSpecified = False;
int listenPort = 0;

static NSInteger clipSeen = 0;	/* the pasteboard as last sent or set */
static Bool clipReady = False;	/* not before: what was there is not new */


void
listenForIncomingConnections(int *argc, char **argv, int listenArgIndex)
{
  fprintf(stderr, "-listen is not supported on macOS\n");
  exit(1);
}

void
Msleep(int msec)
{
  usleep((useconds_t)msec * 1000);
}

void
Pause(Widget w, XEvent *event, String *params, Cardinal *num_params)
{
  Msleep(*num_params == 0 ? 100 : atoi(params[0]));
}

void
RunCommand(Widget w, XEvent *event, String *params, Cardinal *num_params)
{
}

void
Quit(Widget w, XEvent *event, String *params, Cardinal *num_params)
{
  macQuietExit = True;
  Cleanup();
  exit(0);
}

void
Cleanup()
{
}


/*
 * The clipboard.  As with the X selection, what is copied here goes to the
 * server when the viewer is next active, and what is copied there comes
 * here when the viewer is left.  Text only, Latin-1 on the wire.
 */

static void
ClipboardToVNC(void)
{
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  NSString *s = [pb stringForType:NSPasteboardTypeString];
  NSData *d;
  NSMutableData *text;
  const char *p;
  NSUInteger i, n;

  clipSeen = [pb changeCount];
  if (!s)
    return;

  d = [s dataUsingEncoding:NSISOLatin1StringEncoding allowLossyConversion:YES];
  if (!d)
    return;

  /* the other side wants Unix line ends */
  p = [d bytes];
  n = [d length];
  text = [NSMutableData dataWithCapacity:n];
  for (i = 0; i < n; i++)
    if (!(p[i] == '\r' && i + 1 < n && p[i + 1] == '\n'))
      [text appendBytes:p[i] == '\r' ? "\n" : &p[i] length:1];

  SendClientCutText((char *)[text mutableBytes], (int)[text length]);
}

static void
ClipboardFromVNC(void)
{
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  NSString *s;

  newServerCutText = False;

  if (!serverCutText)
    return;

  s = [[NSString alloc] initWithBytes:serverCutText
			       length:strlen(serverCutText)
			     encoding:NSISOLatin1StringEncoding];
  if (!s)
    return;

  [pb clearContents];
  [pb setString:s forType:NSPasteboardTypeString];
  clipSeen = [pb changeCount];
}

void
InitialiseSelection()
{
  clipSeen = [[NSPasteboard generalPasteboard] changeCount];
  clipReady = True;
}

void
MacActivated(Bool active)
{
  if (!clipReady)
    return;
  if (active && [[NSPasteboard generalPasteboard] changeCount] != clipSeen)
    ClipboardToVNC();
  else if (!active && newServerCutText)
    ClipboardFromVNC();
}

/* the F8 menu's way of moving it whether it is new or not */

void
SelectionToVNC(Widget w, XEvent *event, String *params, Cardinal *num_params)
{
  if ([[NSPasteboard generalPasteboard] changeCount] != clipSeen ||
      (*num_params == 1 && strcmp(params[0], "always") == 0))
    ClipboardToVNC();
}

void
SelectionFromVNC(Widget w, XEvent *event, String *params,
		 Cardinal *num_params)
{
  if (newServerCutText ||
      (*num_params == 1 && strcmp(params[0], "always") == 0))
    ClipboardFromVNC();
}
