/*
 * macdesk.m - the viewer window: the local copy of the remote desktop,
 * drawing, scrolling, full screen, the pointer and the F8 menu.  The Cocoa
 * side of desktop.c, scroll.c, fullscreen.c and popup.c.
 *
 * One remote pixel is one point, so a Retina screen shows each one as 2x2.
 */

#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#include <sys/time.h>
#include "vncviewer.h"
#include "macvnc.h"

#define XK_Delete	0xffff
#define XK_F8		0xffc5
#define XK_Control_L	0xffe3
#define XK_Alt_L	0xffe9

GC gc = (GC)1;
GC srcGC = (GC)2, dstGC = (GC)3;	/* the CopyRect debugging flashes */
Window desktopWin = 1;
Cursor dotCursor;
Widget form, viewport, desktop, popup;
Dimension dpyWidth, dpyHeight;
Atom wmDeleteWindow;

NSWindow *macWindow = nil;

@class TVDesktopView, TVController;
static NSScrollView *scrollView;
static TVDesktopView *view;
static TVController *controller;
static NSMenu *connMenu;

/* the image, top row first, in the format asked of the server */
static unsigned char *imageBits = NULL;
static int imageStride = 0, imageWidth = 0, imageHeight = 0;
static CGColorSpaceRef imageSpace = NULL;
#define ROW(y)	(imageBits + (size_t)(y) * imageStride)

static Bool trackResizes = False;
static int wantResizeW, wantResizeH;
static NSTimer *resizeTimer = nil;

static int buttonMask = 0, lastX = 0, lastY = 0;
static CGFloat wheelX = 0, wheelY = 0;
static char geometry[64] = "";
static double lastFlush = 0;

static void FillMenu(NSMenu *m, Bool menuBar);
static void RemoteResizeTimer(void);
static void ReleaseButtons(void);


static double
Now(void)
{
  struct timeval tv;

  gettimeofday(&tv, NULL);
  return tv.tv_sec + tv.tv_usec / 1e6;
}

static Bool
IsFullScreen(void)
{
  return macWindow &&
	 ([macWindow styleMask] & NSWindowStyleMaskFullScreen) != 0;
}


/*
 * The desktop view: as big as the remote desktop, inside a scroll view
 * whose bars show only when the window is smaller than that.
 */

@interface TVDesktopView : NSView
@end

@implementation TVDesktopView

- (instancetype)initWithFrame:(NSRect)r
{
  NSTrackingArea *t;

  if ((self = [super initWithFrame:r]) == nil)
    return nil;

  t = [[NSTrackingArea alloc]
	initWithRect:NSZeroRect
	     options:NSTrackingMouseMoved | NSTrackingActiveInKeyWindow |
		     NSTrackingInVisibleRect
	       owner:self userInfo:nil];
  [self addTrackingArea:t];
  return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }

/* the image pixels in r, drawn one remote pixel to a point */
static void
DrawImageRect(CGContextRef ctx, NSRect r)
{
  int x0 = (int)floor(NSMinX(r)), y0 = (int)floor(NSMinY(r));
  int x1 = (int)ceil(NSMaxX(r)), y1 = (int)ceil(NSMaxY(r));
  size_t bpp = visbpp / 8;
  CGDataProviderRef data;
  CGImageRef img;

  if (x0 < 0) x0 = 0;
  if (y0 < 0) y0 = 0;
  if (x1 > imageWidth) x1 = imageWidth;
  if (y1 > imageHeight) y1 = imageHeight;
  if (x1 <= x0 || y1 <= y0)
    return;

  data = CGDataProviderCreateWithData(NULL, ROW(y0) + x0 * bpp,
				      (size_t)(y1 - y0 - 1) * imageStride +
				      (x1 - x0) * bpp, NULL);
  img = CGImageCreate(x1 - x0, y1 - y0, 8, visbpp, imageStride, imageSpace,
		      bpp == 4 ? kCGBitmapByteOrder32Little |
				 kCGImageAlphaNoneSkipFirst
			       : (CGBitmapInfo)kCGImageAlphaNone,
		      data, NULL, false, kCGRenderingIntentDefault);
  CGDataProviderRelease(data);
  if (!img)
    return;

  /* the view is flipped, and an image the right way up is not */
  CGContextSaveGState(ctx);
  CGContextTranslateCTM(ctx, 0, y1);
  CGContextScaleCTM(ctx, 1, -1);
  CGContextDrawImage(ctx, CGRectMake(x0, 0, x1 - x0, y1 - y0), img);
  CGContextRestoreGState(ctx);
  CGImageRelease(img);
}

- (void)drawRect:(NSRect)dirty
{
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  const NSRect *rects;
  NSInteger n, i;

  if (!imageBits) {
    [[NSColor blackColor] setFill];
    NSRectFill(dirty);
    return;
  }

  CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
  [self getRectsBeingDrawn:&rects count:&n];
  for (i = 0; i < n; i++)
    DrawImageRect(ctx, rects[i]);
}

- (void)resetCursorRects
{
  [self addCursorRect:[self visibleRect] cursor:MacCursor()];
}


/*
 * The pointer.  Buttons 1-3 are left, middle and right, the wheel is 4 to
 * 7, the same as an X server makes them.
 */

static void
PointerEvent(NSEvent *e, int bit, Bool down)
{
  NSPoint p = [view convertPoint:[e locationInWindow] fromView:nil];
  int x = (int)floor(p.x), y = (int)floor(p.y);

  if (bit) {
    if (down)
      buttonMask |= bit;
    else
      buttonMask &= ~bit;
  }

  if (appData.viewOnly)
    return;

  if (x >= si.framebufferWidth)
    x = si.framebufferWidth - 1;
  if (y >= si.framebufferHeight)
    y = si.framebufferHeight - 1;
  if (x < 0)
    x = 0;
  if (y < 0)
    y = 0;

  lastX = x;
  lastY = y;
  SendPointerEvent(x, y, buttonMask);
}

- (void)mouseDown:(NSEvent *)e		{ PointerEvent(e, 1, True); }
- (void)mouseUp:(NSEvent *)e		{ PointerEvent(e, 1, False); }
- (void)rightMouseDown:(NSEvent *)e	{ PointerEvent(e, 4, True); }
- (void)rightMouseUp:(NSEvent *)e	{ PointerEvent(e, 4, False); }
- (void)mouseMoved:(NSEvent *)e		{ PointerEvent(e, 0, False); }
- (void)mouseDragged:(NSEvent *)e	{ PointerEvent(e, 0, False); }
- (void)rightMouseDragged:(NSEvent *)e	{ PointerEvent(e, 0, False); }
- (void)otherMouseDragged:(NSEvent *)e	{ PointerEvent(e, 0, False); }

- (void)otherMouseDown:(NSEvent *)e
{
  PointerEvent(e, [e buttonNumber] == 2 ? 2 : 0, True);
}

- (void)otherMouseUp:(NSEvent *)e
{
  PointerEvent(e, [e buttonNumber] == 2 ? 2 : 0, False);
}

static void
WheelClicks(int button, int n)
{
  for (; n > 0; n--) {
    SendPointerEvent(lastX, lastY, buttonMask | button);
    SendPointerEvent(lastX, lastY, buttonMask);
  }
}

/* A trackpad scrolls by the point: a notch is so many of them.  A wheel
   that clicks says how many lines, and each is a notch. */
- (void)scrollWheel:(NSEvent *)e
{
  CGFloat dx = [e scrollingDeltaX], dy = [e scrollingDeltaY];
  const CGFloat step = 12;

  PointerEvent(e, 0, False);	/* the wheel turns where the pointer is */
  if (appData.viewOnly)
    return;

  if (![e hasPreciseScrollingDeltas]) {
    if (dy)
      WheelClicks(dy > 0 ? 8 : 16, (int)ceil(fabs(dy)));
    if (dx)
      WheelClicks(dx > 0 ? 32 : 64, (int)ceil(fabs(dx)));
    return;
  }

  if ([e phase] == NSEventPhaseBegan)
    wheelX = wheelY = 0;
  wheelX += dx;
  wheelY += dy;

  for (; wheelY >= step; wheelY -= step)
    WheelClicks(8, 1);
  for (; wheelY <= -step; wheelY += step)
    WheelClicks(16, 1);
  for (; wheelX >= step; wheelX -= step)
    WheelClicks(32, 1);
  for (; wheelX <= -step; wheelX += step)
    WheelClicks(64, 1);
}

/* macxt.m gives the keys to mackey.m before they get here; these only
   keep AppKit from beeping at the odd one that does not */
- (void)keyDown:(NSEvent *)e {}
- (void)keyUp:(NSEvent *)e {}
- (void)flagsChanged:(NSEvent *)e {}

@end


/*
 * The clip view keeps a desktop smaller than the window in the middle of
 * it, which only happens in full screen.
 */

@interface TVClipView : NSClipView
@end

@implementation TVClipView

- (NSRect)constrainBoundsRect:(NSRect)proposed
{
  NSRect r = [super constrainBoundsRect:proposed];
  NSRect doc = [[self documentView] frame];

  if (doc.size.width < r.size.width)
    r.origin.x = -floor((r.size.width - doc.size.width) / 2);
  if (doc.size.height < r.size.height)
    r.origin.y = -floor((r.size.height - doc.size.height) / 2);
  return r;
}

@end


/*
 * The window's delegate, and the target of both menus.
 */

@interface TVController : NSObject <NSWindowDelegate, NSMenuDelegate>
@end

static void ScheduleRemoteResize(int width, int height);
static void DesktopArea(int *w, int *h);

@implementation TVController

- (void)menuItem:(NSMenuItem *)it
{
  MacMenuCommand((int)[it tag]);
}

- (BOOL)validateMenuItem:(NSMenuItem *)it
{
  if (!macWindow || !imageBits)
    return NO;
  if ([it tag] == M_CONTINUOUS)
    return supportsCU;
  return YES;
}

- (void)menuNeedsUpdate:(NSMenu *)m
{
  [m removeAllItems];
  FillMenu(m, True);
}

- (void)resizeTimer:(NSTimer *)t
{
  resizeTimer = nil;
  RemoteResizeTimer();
}

- (BOOL)windowShouldClose:(NSWindow *)w
{
  Quit(NULL, NULL, NULL, NULL);
  return NO;
}

/* no bigger than the desktop, unless the desktop follows the window */
- (NSSize)windowWillResize:(NSWindow *)w toSize:(NSSize)size
{
  NSSize max;

  if (!imageBits || IsFullScreen() || appData.fullScreen ||
      (supportsSetDesktopSize && appData.useRemoteResize))
    return size;

  max = [w frameRectForContentRect:
	   NSMakeRect(0, 0, si.framebufferWidth, si.framebufferHeight)].size;
  if (size.width > max.width)
    size.width = max.width;
  if (size.height > max.height)
    size.height = max.height;
  return size;
}

- (NSRect)windowWillUseStandardFrame:(NSWindow *)w defaultFrame:(NSRect)def
{
  NSRect f, cur = [w frame];

  if (supportsSetDesktopSize && appData.useRemoteResize)
    return def;			/* all of it: the desktop follows */

  f = [w frameRectForContentRect:
	 NSMakeRect(0, 0, si.framebufferWidth, si.framebufferHeight)];
  if (f.size.width > def.size.width)
    f.size.width = def.size.width;
  if (f.size.height > def.size.height)
    f.size.height = def.size.height;
  f.origin.x = cur.origin.x;
  f.origin.y = NSMaxY(cur) - f.size.height;
  return f;
}

- (void)windowDidResize:(NSNotification *)n
{
  int w, h;

  [macWindow invalidateCursorRectsForView:view];
  if (appData.fullScreen || [macWindow isMiniaturized])
    return;
  DesktopArea(&w, &h);
  ScheduleRemoteResize(w, h);
}

- (void)windowWillEnterFullScreen:(NSNotification *)n
{
  appData.fullScreen = True;
}

- (void)windowDidExitFullScreen:(NSNotification *)n
{
  appData.fullScreen = False;
}

- (void)windowDidBecomeKey:(NSNotification *)n
{
  MacActivated(True);
}

- (void)windowDidResignKey:(NSNotification *)n
{
  MacReleaseKeys();
  ReleaseButtons();
  MacActivated(False);
}

@end


/*
 * The window, made at start-up and shown once there is a desktop.
 */

static void
CreateWindow(void)
{
  NSRect r = NSMakeRect(0, 0, 320, 240);
  NSRect screen = [[NSScreen mainScreen] frame];
  TVClipView *clip;

  if (macWindow)
    return;

  dpyWidth = (Dimension)screen.size.width;
  dpyHeight = (Dimension)screen.size.height;

  if (!controller)
    controller = [[TVController alloc] init];

  macWindow = [[NSWindow alloc]
		initWithContentRect:r
			  styleMask:NSWindowStyleMaskTitled |
				    NSWindowStyleMaskClosable |
				    NSWindowStyleMaskMiniaturizable |
				    NSWindowStyleMaskResizable
			    backing:NSBackingStoreBuffered defer:NO];
  [macWindow setReleasedWhenClosed:NO];
  [macWindow setAcceptsMouseMovedEvents:YES];
  [macWindow setCollectionBehavior:
	       NSWindowCollectionBehaviorFullScreenPrimary];
  [macWindow setBackgroundColor:[NSColor blackColor]];
  [macWindow setDelegate:controller];

  scrollView = [[NSScrollView alloc] initWithFrame:r];
  clip = [[TVClipView alloc] initWithFrame:r];
  [clip setDrawsBackground:YES];
  [clip setBackgroundColor:[NSColor blackColor]];
  [scrollView setContentView:clip];
  [scrollView setBorderType:NSNoBorder];
  [scrollView setHasHorizontalScroller:YES];
  [scrollView setHasVerticalScroller:YES];
  [scrollView setAutohidesScrollers:YES];
  [scrollView setScrollerStyle:NSScrollerStyleLegacy];
  [scrollView setBackgroundColor:[NSColor blackColor]];
  [scrollView setDrawsBackground:YES];

  view = [[TVDesktopView alloc] initWithFrame:NSMakeRect(0, 0, 1, 1)];
  [scrollView setDocumentView:view];
  [macWindow setContentView:scrollView];
  [macWindow makeFirstResponder:view];
}

void
MacSetGeometry(const char *spec)
{
  strncpy(geometry, spec, sizeof(geometry) - 1);
}

/* -geometry WxH+X+Y: the size of the desktop area, where the window goes,
   counted from the top left of the screen as X does */
static void
ApplyGeometry(NSRect *f, NSRect screen)
{
  const char *p = geometry;
  int w, h, x, y;
  char sx, sy;

  if (sscanf(p, "%dx%d", &w, &h) == 2) {
    NSRect c = [macWindow contentRectForFrameRect:*f];

    c.size = NSMakeSize(w, h);
    f->size = [macWindow frameRectForContentRect:c].size;
    p += strspn(p, "0123456789x");
  }

  if (sscanf(p, "%c%d%c%d", &sx, &x, &sy, &y) == 4 &&
      (sx == '+' || sx == '-') && (sy == '+' || sy == '-')) {
    f->origin.x = (sx == '+') ? screen.origin.x + x
			      : NSMaxX(screen) - x - f->size.width;
    f->origin.y = (sy == '+') ? NSMaxY(screen) - y - f->size.height
			      : screen.origin.y + y;
  }
}

/* the window size for the whole desktop, as far as the screen allows */
static void
SizeWindow(Bool place)
{
  NSScreen *s = [macWindow screen] ? [macWindow screen]
				    : [NSScreen mainScreen];
  NSRect work = [s visibleFrame], cur = [macWindow frame];
  NSRect f = [macWindow frameRectForContentRect:
		NSMakeRect(0, 0, si.framebufferWidth, si.framebufferHeight)];

  if (f.size.width > work.size.width)
    f.size.width = work.size.width;
  if (f.size.height > work.size.height)
    f.size.height = work.size.height;

  if (!place) {
    if ([macWindow isZoomed] || IsFullScreen())
      return;
    f.origin.x = cur.origin.x;
    f.origin.y = NSMaxY(cur) - f.size.height;	/* the top stays put */
    [macWindow setFrame:f display:YES];
    return;
  }

  f.origin.x = work.origin.x + floor((work.size.width - f.size.width) / 2);
  f.origin.y = work.origin.y + floor((work.size.height - f.size.height) / 2);
  if (geometry[0])
    ApplyGeometry(&f, [s frame]);

  [macWindow setFrame:f display:NO];
}

void
ToplevelInitBeforeRealization(void)
{
  CreateWindow();
  UpdateWindowTitle();
  SizeWindow(True);
}

void
ToplevelInitAfterRealization(void)
{
  if (appData.fullScreen)	/* once the window is up */
    [macWindow performSelector:@selector(toggleFullScreen:) withObject:nil
		    afterDelay:0];
}

void
UpdateWindowTitle(void)
{
  char info[96], title[400];
  char *name;
  NSString *s;

  if (!macWindow)
    return;

  snprintf(info, sizeof(info), "%s%s%s 3.%d%s%s",
	   titleEncName[0] ? titleEncName : "", titleEncName[0] ? " " : "",
	   ColorModeName(), protocolMinorVersion, tightVncProtocol ? "t" : "",
	   appData.viewOnly ? " ro" : "");

  name = (desktopName && desktopName[0]) ? desktopName : "TenoxVNC";

  snprintf(title, sizeof(title), "%.280s (%s) [F8 Menu]", name, info);
  s = [NSString stringWithUTF8String:title];
  if (!s)
    s = [NSString stringWithCString:title encoding:NSISOLatin1StringEncoding];
  [macWindow setTitle:s];
}


/*
 * The local image.  The pixels are in the format asked of the server, so
 * the decoders write straight into it.
 */

static void
CreateDesktopImage(void)
{
  int w = si.framebufferWidth > 0 ? si.framebufferWidth : 1;
  int h = si.framebufferHeight > 0 ? si.framebufferHeight : 1;
  CGColorSpaceRef rgb;

  free(imageBits);
  imageStride = (w * (int)(visbpp / 8) + 15) & ~15;
  imageBits = calloc((size_t)imageStride, (size_t)h);
  if (!imageBits) {
    fprintf(stderr, "Cannot make a %dx%d image of the desktop\n", w, h);
    exit(1);
  }
  imageWidth = w;
  imageHeight = h;

  if (imageSpace)
    CGColorSpaceRelease(imageSpace);
  rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  if (visbpp == 8) {
    unsigned char table[256 * 3];

    MacColorTable(table);
    imageSpace = CGColorSpaceCreateIndexed(rgb, 255, table);
    CGColorSpaceRelease(rgb);
  } else {
    imageSpace = rgb;
  }

  [view setFrameSize:NSMakeSize(w, h)];
  [view setNeedsDisplay:YES];
  [macWindow invalidateCursorRectsForView:view];
}

void
DesktopInitBeforeRealization(void)
{
  CreateDesktopImage();
}

void
DesktopInitAfterRealization(void)
{
  MacCursorInit();
  ScrollInit();
}

void
ResizeDesktopFramebuffer(int width, int height)
{
  if (width == si.framebufferWidth && height == si.framebufferHeight)
    return;

  fprintf(stderr, "Framebuffer size changed to %dx%d\n", width, height);

  SoftCursorLockArea(0, 0, si.framebufferWidth, si.framebufferHeight);

  si.framebufferWidth = width;
  si.framebufferHeight = height;

  RebuildDesktopFramebuffer();

  SoftCursorUnlockScreen();
}

void
RebuildDesktopFramebuffer(void)
{
  CreateDesktopImage();

  if (!appData.fullScreen)
    SizeWindow(False);
}

/* the window with no scrollbars: what the remote desktop should be */
static void
DesktopArea(int *w, int *h)
{
  NSSize s = [scrollView frame].size;

  *w = (int)s.width;
  *h = (int)s.height;
}

static void
StartResizeTimer(double seconds)
{
  [resizeTimer invalidate];
  resizeTimer = [NSTimer timerWithTimeInterval:seconds target:controller
				      selector:@selector(resizeTimer:)
				      userInfo:nil repeats:NO];
  [[NSRunLoop mainRunLoop] addTimer:resizeTimer forMode:NSRunLoopCommonModes];
}

static void
ScheduleRemoteResize(int width, int height)
{
  wantResizeW = width;
  wantResizeH = height;

  if (!trackResizes || !supportsSetDesktopSize || !appData.useRemoteResize ||
      appData.viewOnly)
    return;

  if (width == si.framebufferWidth && height == si.framebufferHeight)
    return;

  StartResizeTimer(0.25);	/* again: one for the lot */
}

static void
RemoteResizeTimer(void)
{
  if (!supportsSetDesktopSize || !appData.useRemoteResize || appData.viewOnly)
    return;

  if (pendingDesktopResize) {
    StartResizeTimer(0.1);	/* one still in flight */
    return;
  }

  if (wantResizeW == si.framebufferWidth &&
      wantResizeH == si.framebufferHeight)
    return;

  pendingDesktopResize = True;
  SendSetDesktopSize(wantResizeW, wantResizeH);
}

void
TrackDesktopResizes(void)
{
  trackResizes = True;
}

void
DesktopSizeSupportLearned(void)
{
  int w, h;

  if (!appData.useRemoteResize || appData.viewOnly || appData.fullScreen)
    return;

  DesktopArea(&w, &h);
  ScheduleRemoteResize(w, h);
}


/*
 * The image functions the decoders use, as in desktop.c.  What they change
 * is drawn when the loop next waits, or at once when it has not drawn for
 * a frame's time.
 */

void
MacFlush(Bool force)
{
  double now = Now();

  if (!macWindow || (!force && now - lastFlush < 1.0 / 60 && now >= lastFlush))
    return;
  lastFlush = now;

  [macWindow displayIfNeeded];
  [CATransaction flush];
}

static Bool
ClipToImage(int *x, int *y, int *width, int *height)
{
  if (*width <= 0 || *height <= 0)
    return False;

  if (*x < 0) { *width += *x; *x = 0; }
  if (*y < 0) { *height += *y; *y = 0; }
  if (*x + *width > si.framebufferWidth)
    *width = si.framebufferWidth - *x;
  if (*y + *height > si.framebufferHeight)
    *height = si.framebufferHeight - *y;

  return (*width > 0 && *height > 0);
}

void
PutImageRect(int x, int y, int width, int height)
{
  if (!imageBits || !ClipToImage(&x, &y, &width, &height))
    return;

  [view setNeedsDisplayInRect:NSMakeRect(x, y, width, height)];
  MacFlush(False);
}

void
SyncShmPuts(void)
{
  MacFlush(False);		/* an update begins: show the last one */
}

void
CopyDataToImage(char *buf, int x, int y, int width, int height)
{
  int bpp = visbpp / 8;
  int rowBytes = width * bpp;
  int q;

  if (!imageBits)
    return;

  if (appData.rawDelay != 0)
    Msleep(appData.rawDelay);

  for (q = 0; q < height; q++, buf += rowBytes)
    memcpy(ROW(y + q) + x * bpp, buf, (size_t)rowBytes);
}

void
CopyDataToScreen(char *buf, int x, int y, int width, int height)
{
  CopyDataToImage(buf, x, y, width, height);
  PutImageRect(x, y, width, height);
}

void
FillImageRect(int x, int y, int width, int height, unsigned long pixel)
{
  int q, p;

  if (!imageBits || !ClipToImage(&x, &y, &width, &height))
    return;

  for (q = y; q < y + height; q++) {
    unsigned char *row = ROW(q);

    if (visbpp == 8) {
      memset(row + x, (int)(pixel & 0xFF), (size_t)width);
    } else {
      CARD32 *d = (CARD32 *)row + x;
      CARD32 v = (CARD32)pixel;

      for (p = width; p >= 8; p -= 8) {
	d[0] = v; d[1] = v; d[2] = v; d[3] = v;
	d[4] = v; d[5] = v; d[6] = v; d[7] = v;
	d += 8;
      }
      while (p-- > 0)
	*d++ = v;
    }
  }
}

void
CopyImageRect(int srcX, int srcY, int width, int height, int dstX, int dstY)
{
  int bpp = visbpp / 8;
  size_t bytes;
  int q;

  if (!imageBits || width <= 0 || height <= 0)
    return;

  /* clip both ends of the move, keeping them aligned */
  if (srcX < 0) { width += srcX; dstX -= srcX; srcX = 0; }
  if (srcY < 0) { height += srcY; dstY -= srcY; srcY = 0; }
  if (dstX < 0) { width += dstX; srcX -= dstX; dstX = 0; }
  if (dstY < 0) { height += dstY; srcY -= dstY; dstY = 0; }

  if (srcX + width > si.framebufferWidth)
    width = si.framebufferWidth - srcX;
  if (dstX + width > si.framebufferWidth)
    width = si.framebufferWidth - dstX;
  if (srcY + height > si.framebufferHeight)
    height = si.framebufferHeight - srcY;
  if (dstY + height > si.framebufferHeight)
    height = si.framebufferHeight - dstY;

  if (width <= 0 || height <= 0)
    return;

  bytes = (size_t)width * bpp;

  /* a move downward has to start at the bottom */
  if (dstY > srcY) {
    for (q = height - 1; q >= 0; q--)
      memmove(ROW(dstY + q) + dstX * bpp, ROW(srcY + q) + srcX * bpp, bytes);
  } else {
    for (q = 0; q < height; q++)
      memmove(ROW(dstY + q) + dstX * bpp, ROW(srcY + q) + srcX * bpp, bytes);
  }
}

char *
ImageRow(int x, int y)
{
  if (!imageBits)
    return NULL;

  return (char *)ROW(y) + x * (visbpp / 8);
}

int
ImageStride(void)
{
  return imageBits ? imageStride : 0;
}

void
RepaintScreen(Widget w, XEvent *ev, String *params, Cardinal *num_params)
{
  SoftCursorLockArea(0, 0, si.framebufferWidth, si.framebufferHeight);

  if (imageBits)
    memset(imageBits, 0, (size_t)imageStride * imageHeight);
  PutImageRect(0, 0, si.framebufferWidth, si.framebufferHeight);

  SoftCursorUnlockScreen();

  SendFramebufferUpdateRequest(0, 0, si.framebufferWidth,
			       si.framebufferHeight, False);
}

/* rfbproto.c and tight.c draw on the window, which shows the image; the
   CopyRect debugging flashes are not done here */

int
XFillRectangle(Display *dpy, Drawable d, GC g, int x, int y,
	       unsigned int w, unsigned int h)
{
  if (g != srcGC && g != dstGC)
    PutImageRect(x, y, (int)w, (int)h);
  return 0;
}

int
XCopyArea(Display *dpy, Drawable src, Drawable dst, GC g, int srcX, int srcY,
	  unsigned int w, unsigned int h, int dstX, int dstY)
{
  PutImageRect(dstX, dstY, (int)w, (int)h);	/* CopyImageRect moved it */
  return 0;
}

/* a new cursor, shown at once if the pointer is over the desktop */
void
MacCursorChanged(void)
{
  NSPoint p;

  if (!macWindow)
    return;

  [macWindow invalidateCursorRectsForView:view];
  p = [view convertPoint:[macWindow mouseLocationOutsideOfEventStream]
		fromView:nil];
  if ([macWindow isKeyWindow] && NSPointInRect(p, [view visibleRect]))
    [MacCursor() set];
}


/*
 * Scrolling, for a desktop bigger than the window, is the scroll view's.
 */

void
ScrollInit(void)
{
}

void
ScrollResize(void)
{
}

void
ScrollAllowBars(Bool on)
{
}

void
ScrollTo(int x, int y)
{
  [view scrollPoint:NSMakePoint(x, y)];
}

void
ScrollGetPos(int *x, int *y)
{
  NSRect r = [view visibleRect];

  *x = (int)r.origin.x;
  *y = (int)r.origin.y;
}

void
ScrollGetVisible(int *w, int *h)
{
  NSRect r = [view visibleRect];

  *w = (int)r.size.width;
  *h = (int)r.size.height;
}


/*
 * Full screen is the macOS kind, in a space of its own.
 */

void
FullScreenOn(void)
{
  if (!IsFullScreen())
    [macWindow toggleFullScreen:nil];
}

void
FullScreenOff(void)
{
  if (IsFullScreen())
    [macWindow toggleFullScreen:nil];
}

void
ToggleFullScreen(Widget w, XEvent *ev, String *params, Cardinal *num_params)
{
  [macWindow toggleFullScreen:nil];
}

void
SetFullScreenState(Widget w, XEvent *ev, String *params, Cardinal *num_params)
{
}

Bool
BumpScroll(XEvent *ev)
{
  return False;
}

/* stop the server holding a button we can no longer see let go */
static void
ReleaseButtons(void)
{
  if (buttonMask && !appData.viewOnly)
    SendPointerEvent(lastX, lastY, 0);
  buttonMask = 0;
}

void
SendRFBEvent(Widget w, XEvent *ev, String *params, Cardinal *num_params)
{
}


/*
 * The F8 menu, built afresh each time so that it shows the state as it is.
 * The menu bar has the same as its Connection menu.
 */

static void
SendCtrlAltDel(void)
{
  SendKeyEvent(XK_Control_L, True);
  SendKeyEvent(XK_Alt_L, True);
  SendKeyEvent(XK_Delete, True);
  SendKeyEvent(XK_Delete, False);
  SendKeyEvent(XK_Alt_L, False);
  SendKeyEvent(XK_Control_L, False);
}

static void
Add(NSMenu *m, NSString *title, int tag, Bool on)
{
  NSMenuItem *it = [m addItemWithTitle:title action:@selector(menuItem:)
			 keyEquivalent:@""];

  [it setTarget:controller];
  [it setTag:tag];
  [it setState:on ? NSControlStateValueOn : NSControlStateValueOff];
}

static void
FillMenu(NSMenu *m, Bool menuBar)
{
  NSMenuItem *it;

  Add(m, @"Full screen", M_FULLSCREEN, appData.fullScreen);
  if (menuBar) {
    it = [m itemWithTag:M_FULLSCREEN];
    [it setKeyEquivalent:@"f"];
    [it setKeyEquivalentModifierMask:NSEventModifierFlagCommand |
				     NSEventModifierFlagControl];
  }
  Add(m, @"Continuous updates", M_CONTINUOUS, cuActive);
  Add(m, @"Repaint screen", M_REPAINT, False);
  Add(m, @"Request refresh", M_REFRESH, False);
  [m addItem:[NSMenuItem separatorItem]];

  Add(m, [NSString stringWithFormat:@"Local cursor: %s", LocalCursorName()],
      M_CURSOR, False);
  Add(m, @"macOS draws remote cursor", M_HWCURSOR, appData.useHwCursor);
  [m addItem:[NSMenuItem separatorItem]];

  Add(m, @"Clipboard local -> remote", M_CLIP_OUT, False);
  Add(m, @"Clipboard local <- remote", M_CLIP_IN, False);
  [m addItem:[NSMenuItem separatorItem]];

  Add(m, @"Send Ctrl-Alt-Del", M_CTRLALTDEL, False);
  Add(m, @"Send F8", M_SENDF8, False);
  [m addItem:[NSMenuItem separatorItem]];

  Add(m, @"Settings...", M_SETTINGS, False);
  if (!menuBar) {
    Add(m, @"Dismiss", M_DISMISS, False);
    Add(m, @"Quit viewer", M_QUIT, False);
  }
}

NSMenu *
MacConnectionMenu(void)
{
  if (!controller)
    controller = [[TVController alloc] init];

  connMenu = [[NSMenu alloc] initWithTitle:@"Connection"];
  [connMenu setDelegate:controller];
  FillMenu(connMenu, True);
  return connMenu;
}

void
CreatePopup(void)
{
  popup = NULL;
}

void
ShowPopup(Widget w, XEvent *event, String *params, Cardinal *num_params)
{
  NSView *cv = [macWindow contentView];
  NSMenu *m;
  NSPoint p;

  if (!cv)
    return;

  m = [[NSMenu alloc] initWithTitle:@""];
  [m setAutoenablesItems:NO];
  FillMenu(m, False);
  [[m itemWithTag:M_CONTINUOUS] setEnabled:supportsCU];

  p = [cv convertPoint:[macWindow mouseLocationOutsideOfEventStream]
	      fromView:nil];
  if (!NSPointInRect(p, [cv bounds]))
    p = NSMakePoint(NSMidX([cv bounds]), NSMidY([cv bounds]));

  [m popUpMenuPositioningItem:nil atLocation:p inView:cv];
}

void
HidePopup(Widget w, XEvent *event, String *params, Cardinal *num_params)
{
}

void
RefreshPopup(void)
{
}

void
MacMenuCommand(int id)
{
  String always = (String)"always";
  Cardinal one = 1;

  switch (id) {
  case M_FULLSCREEN:
    ToggleFullScreen(NULL, NULL, NULL, NULL);
    break;
  case M_CONTINUOUS:
    ToggleContinuousUpdates(NULL, NULL, NULL, NULL);
    break;
  case M_REPAINT:
    RepaintScreen(NULL, NULL, NULL, NULL);
    break;
  case M_REFRESH:
    SendFramebufferUpdateRequest(0, 0, si.framebufferWidth,
				 si.framebufferHeight, False);
    break;
  case M_CURSOR:
    CycleLocalCursor(NULL, NULL, NULL, NULL);
    break;
  case M_HWCURSOR:
    ToggleHardwareCursor(NULL, NULL, NULL, NULL);
    break;
  case M_CLIP_OUT:
    SelectionToVNC(NULL, NULL, &always, &one);
    break;
  case M_CLIP_IN:
    SelectionFromVNC(NULL, NULL, &always, &one);
    break;
  case M_CTRLALTDEL:
    if (!appData.viewOnly)
      SendCtrlAltDel();
    break;
  case M_SENDF8:
    if (!appData.viewOnly) {
      SendKeyEvent(XK_F8, True);
      SendKeyEvent(XK_F8, False);
    }
    break;
  case M_SETTINGS:
    ShowSettings(NULL, NULL, NULL, NULL);
    break;
  case M_QUIT:
    Quit(NULL, NULL, NULL, NULL);
    break;
  }
}
