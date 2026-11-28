/*
 * maccurs.m - the local cursor and the remote cursor shape.  macOS can
 * draw a shape of any colors, so the server's becomes an NSCursor unless
 * it is asked to be drawn into the image under the pointer instead.  The
 * Cocoa side of cursor.c.
 */

#import <Cocoa/Cocoa.h>
#include "vncviewer.h"
#include "macvnc.h"

#define RGB24_TO_PIXEL(bpp,r,g,b)                                       \
   ((((CARD##bpp)(r) & 0xFF) * myFormat.redMax + 127) / 255             \
    << myFormat.redShift |                                              \
    (((CARD##bpp)(g) & 0xFF) * myFormat.greenMax + 127) / 255           \
    << myFormat.greenShift |                                            \
    (((CARD##bpp)(b) & 0xFF) * myFormat.blueMax + 127) / 255            \
    << myFormat.blueShift)

#define MAX_NATIVE_CURSOR 256	/* bigger than that is drawn by the viewer */

enum { CURSOR_DOT, CURSOR_ARROW, CURSOR_NONE };
static const char *cursorModeNames[] = { "dot", "arrow", "none" };
static int cursorMode = CURSOR_DOT;
static Bool localCursorChosen = False;
static NSCursor *dotCursorNS = nil, *blankCursor = nil;
static NSCursor *remoteCursor = nil;	/* a shape macOS draws */

/* the shape last sent, kept for drawing it another way */
static CARD8 *curSource = NULL;		/* pixels, server format */
static CARD8 *curMask = NULL;		/* 1 bit, leftmost pixel high */
static int curHotX, curHotY, curWidth, curHeight;
static Bool curShapeSet = False;

/* the shape drawn into the image */
static Bool softSet = False;
static CARD8 *softSaved = NULL;		/* what it covers */
static int rcCursorX = 0, rcCursorY = 0;
static int rcLockX, rcLockY, rcLockWidth, rcLockHeight;
static Bool rcCursorHidden, rcLockSet;

static Bool InstallCursorShape(void);
static void SoftCursorRect(int *x, int *y, int *w, int *h);
static void SoftCursorSave(void);
static void SoftCursorRestore(void);
static void SoftCursorDraw(void);
static void FreeSoftCursor(void);


/*
 * A cursor from RGBA pixels, one pixel to a point as the desktop is.
 */

static NSCursor *
MakeCursor(unsigned char *rgba, int w, int h, int hotX, int hotY)
{
  NSBitmapImageRep *rep;
  NSImage *img;

  rep = [[NSBitmapImageRep alloc]
	  initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
		     bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
			  isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
		       bytesPerRow:w * 4 bitsPerPixel:32];
  if (!rep)
    return nil;
  memcpy([rep bitmapData], rgba, (size_t)w * h * 4);

  img = [[NSImage alloc] initWithSize:NSMakeSize(w, h)];
  [img addRepresentation:rep];

  if (hotX >= w)
    hotX = w - 1;
  if (hotY >= h)
    hotY = h - 1;
  return [[NSCursor alloc] initWithImage:img hotSpot:NSMakePoint(hotX, hotY)];
}

/* 'o' white, '#' black, ' ' clear */
static NSCursor *
PatternCursor(const char *rows[], int n, int hotX, int hotY)
{
  int w = n ? (int)strlen(rows[0]) : 1, h = n ? n : 1;
  unsigned char *rgba = calloc((size_t)w * h, 4);
  NSCursor *c;
  int x, y;

  for (y = 0; y < n; y++) {
    for (x = 0; x < w && rows[y][x]; x++) {
      unsigned char *p = rgba + (y * w + x) * 4;

      if (rows[y][x] == ' ')
	continue;
      p[0] = p[1] = p[2] = (rows[y][x] == 'o') ? 255 : 0;
      p[3] = 255;
    }
  }

  c = MakeCursor(rgba, w, h, hotX, hotY);
  free(rgba);
  return c;
}

void
MacCursorInit(void)
{
  int i;

  for (i = 0; i < 3; i++)
    if (strcasecmp(appData.localCursor, cursorModeNames[i]) == 0)
      cursorMode = i;
}

NSCursor *
MacCursor(void)
{
  static const char *dot[] = { " ooo ", "o###o", "o###o", "o###o", " ooo " };
  static const char *blank[] = { " " };

  if (remoteCursor)
    return remoteCursor;

  if (!dotCursorNS) {
    dotCursorNS = PatternCursor(dot, 5, 2, 2);
    blankCursor = PatternCursor(blank, 1, 0, 0);
  }

  switch (cursorMode) {
  case CURSOR_ARROW:
    return [NSCursor arrowCursor];
  case CURSOR_NONE:
    return blankCursor;
  default:
    return dotCursorNS;
  }
}

const char *
LocalCursorName(void)
{
  return cursorModeNames[cursorMode];
}

Bool
LocalCursorChosen(void)
{
  return localCursorChosen;
}

static void
RestoreLocalCursor(void)
{
  if (!remoteCursor)
    return;

  remoteCursor = nil;
  MacCursorChanged();
}


/*
 * The server's shape as an NSCursor.
 */

static CARD32
ShapePixel(int x, int y)
{
  int bpp = myFormat.bitsPerPixel / 8;
  CARD8 *p = &curSource[(y * curWidth + x) * bpp];

  switch (bpp) {
  case 1:  return *p;
  case 2:  return *(CARD16 *)p;
  default: return *(CARD32 *)p;
  }
}

static Bool
ShapeOpaque(int x, int y)
{
  return (curMask[y * ((curWidth + 7) / 8) + x / 8] & (0x80 >> (x & 7))) != 0;
}

static int
ColorPart(CARD32 pixel, int shift, int max)
{
  return max ? (int)(((pixel >> shift) & max) * 255 / max) : 0;
}

static Bool
TryNativeCursor(void)
{
  unsigned char *rgba;
  NSCursor *c;
  int x, y;

  if (curWidth > MAX_NATIVE_CURSOR || curHeight > MAX_NATIVE_CURSOR)
    return False;

  rgba = calloc((size_t)curWidth * curHeight, 4);
  if (!rgba)
    return False;

  for (y = 0; y < curHeight; y++) {
    for (x = 0; x < curWidth; x++) {
      unsigned char *p = rgba + ((size_t)y * curWidth + x) * 4;
      CARD32 pixel;

      if (!ShapeOpaque(x, y))
	continue;		/* clear, and black as alpha 0 wants */
      pixel = ShapePixel(x, y);
      p[0] = (unsigned char)ColorPart(pixel, myFormat.redShift,
				      myFormat.redMax);
      p[1] = (unsigned char)ColorPart(pixel, myFormat.greenShift,
				      myFormat.greenMax);
      p[2] = (unsigned char)ColorPart(pixel, myFormat.blueShift,
				      myFormat.blueMax);
      p[3] = 255;
    }
  }

  c = MakeCursor(rgba, curWidth, curHeight, curHotX, curHotY);
  free(rgba);
  if (!c)
    return False;

  remoteCursor = c;
  MacCursorChanged();
  return True;
}


/*
 * HandleCursorShape reads an XCursor or RichCursor update, as in cursor.c.
 */

Bool
HandleCursorShape(int xhot, int yhot, int width, int height, CARD32 enc)
{
  int bytesPerPixel = myFormat.bitsPerPixel / 8;
  size_t bytesPerRow = (width + 7) / 8;
  size_t bytesMaskData = bytesPerRow * height;
  size_t pixelBytes;
  rfbXCursorColors rgb;
  CARD32 colors[2];
  CARD8 *source, *mask, *ptr;
  int x, y, b;

  FreeSoftCursor();

  if (width * height == 0) {
    RestoreLocalCursor();	/* the server is hiding the cursor */
    curShapeSet = False;
    return True;
  }

  if (width > RFB_MAX_CURSOR_DIMENSION || height > RFB_MAX_CURSOR_DIMENSION) {
    fprintf(stderr, "Cursor shape too large: %dx%d\n", width, height);
    return False;
  }

  if (!RfbMulSize((size_t)width, (size_t)height, (size_t)bytesPerPixel,
		  &pixelBytes)) {
    fprintf(stderr, "Cursor shape pixel data size overflow\n");
    return False;
  }

  source = malloc(pixelBytes);
  mask = malloc(bytesMaskData);
  if (!source || !mask) {
    free(source);
    free(mask);
    return False;
  }

  if (enc == rfbEncodingXCursor) {
    if (!ReadFromRFBServer((char *)&rgb, sz_rfbXCursorColors) ||
	!ReadFromRFBServer((char *)mask, bytesMaskData)) {
      free(source);
      free(mask);
      return False;
    }
    colors[0] = RGB24_TO_PIXEL(32, rgb.backRed, rgb.backGreen, rgb.backBlue);
    colors[1] = RGB24_TO_PIXEL(32, rgb.foreRed, rgb.foreGreen, rgb.foreBlue);

    /* the 1bpp data, read into mask for now, as pixels */
    ptr = source;
    for (y = 0; y < height; y++) {
      for (x = 0; x < width; x++) {
	b = (mask[y * bytesPerRow + x / 8] >> (7 - (x & 7))) & 1;
	switch (bytesPerPixel) {
	case 1: *ptr = (CARD8)colors[b]; break;
	case 2: *(CARD16 *)ptr = (CARD16)colors[b]; break;
	default: *(CARD32 *)ptr = colors[b]; break;
	}
	ptr += bytesPerPixel;
      }
    }
  } else if (!ReadFromRFBServer((char *)source, pixelBytes)) {
    free(source);
    free(mask);
    return False;
  }

  if (!ReadFromRFBServer((char *)mask, bytesMaskData)) {
    free(source);
    free(mask);
    return False;
  }

  free(curSource);
  free(curMask);
  curSource = source;
  curMask = mask;
  curHotX = xhot;
  curHotY = yhot;
  curWidth = width;
  curHeight = height;
  curShapeSet = True;

  return InstallCursorShape();
}

static Bool
InstallCursorShape(void)
{
  FreeSoftCursor();

  if (!curShapeSet)
    return True;

  if ((appData.useHwCursor || appData.useX11Cursor) && !localCursorChosen &&
      TryNativeCursor())
    return True;

  RestoreLocalCursor();

  if (appData.useX11Cursor)
    return True;		/* only macOS may draw it: the local one then */

  softSaved = malloc((size_t)curWidth * curHeight * (myFormat.bitsPerPixel / 8));
  if (!softSaved)
    return False;

  softSet = True;
  rcLockSet = False;
  rcCursorHidden = True;
  SoftCursorUnlockScreen();	/* save, draw and show it */
  return True;
}

void
ToggleHardwareCursor(Widget w, XEvent *ev, String *params,
		     Cardinal *num_params)
{
  appData.useHwCursor = !appData.useHwCursor;

  InstallCursorShape();

  fprintf(stderr, "Remote cursor drawn by: %s\n",
	  appData.useHwCursor ? "macOS" : "viewer");
}

void
CycleLocalCursor(Widget w, XEvent *ev, String *params, Cardinal *num_params)
{
  cursorMode = (cursorMode + 1) % 3;

  /* stop remote cursor shapes overriding the explicit choice */
  appData.useX11Cursor = False;
  localCursorChosen = True;

  InstallCursorShape();
  RestoreLocalCursor();
  MacCursorChanged();
  fprintf(stderr, "Local cursor: %s\n", cursorModeNames[cursorMode]);
}

void
SetLocalCursorState(Widget w, XEvent *ev, String *params, Cardinal *num_params)
{
}

void
ForgetRemoteCursor(void)
{
  SoftCursorUnlockScreen();
  FreeSoftCursor();
  RestoreLocalCursor();

  free(curSource);
  free(curMask);
  curSource = NULL;
  curMask = NULL;
  curShapeSet = False;
}

Bool
HandleCursorPos(int x, int y)
{
  if (appData.useX11Cursor)
    return True;

  if (x >= si.framebufferWidth)
    x = si.framebufferWidth - 1;
  if (y >= si.framebufferHeight)
    y = si.framebufferHeight - 1;

  SoftCursorMove(x, y);
  return True;
}


/*
 * The cursor drawn into the image.  Locking an area takes it out while a
 * decoder writes there, and unlocking puts it back, as in cursor.c.
 */

static Bool
SoftCursorInLockedArea(void)
{
  return (rcLockX < rcCursorX - curHotX + curWidth &&
	  rcLockY < rcCursorY - curHotY + curHeight &&
	  rcLockX + rcLockWidth > rcCursorX - curHotX &&
	  rcLockY + rcLockHeight > rcCursorY - curHotY);
}

void
SoftCursorLockArea(int x, int y, int w, int h)
{
  int newX, newY;

  if (!softSet)
    return;

  if (!rcLockSet) {
    rcLockX = x;
    rcLockY = y;
    rcLockWidth = w;
    rcLockHeight = h;
    rcLockSet = True;
  } else {
    newX = (x < rcLockX) ? x : rcLockX;
    newY = (y < rcLockY) ? y : rcLockY;
    rcLockWidth = (x + w > rcLockX + rcLockWidth) ?
      (x + w - newX) : (rcLockX + rcLockWidth - newX);
    rcLockHeight = (y + h > rcLockY + rcLockHeight) ?
      (y + h - newY) : (rcLockY + rcLockHeight - newY);
    rcLockX = newX;
    rcLockY = newY;
  }

  if (!rcCursorHidden && SoftCursorInLockedArea()) {
    int cx, cy, cw, ch;

    SoftCursorRestore();
    rcCursorHidden = True;
    SoftCursorRect(&cx, &cy, &cw, &ch);
    PutImageRect(cx, cy, cw, ch);
  }
}

void
SoftCursorUnlockScreen(void)
{
  if (!softSet)
    return;

  if (rcCursorHidden) {
    int cx, cy, cw, ch;

    SoftCursorSave();
    SoftCursorDraw();
    rcCursorHidden = False;
    SoftCursorRect(&cx, &cy, &cw, &ch);
    PutImageRect(cx, cy, cw, ch);
  }
  rcLockSet = False;
}

void
SoftCursorMove(int x, int y)
{
  int ox = 0, oy = 0, ow = 0, oh = 0, nx, ny, nw, nh;

  if (softSet && !rcCursorHidden && x == rcCursorX && y == rcCursorY)
    return;

  if (softSet && !rcCursorHidden) {
    SoftCursorRect(&ox, &oy, &ow, &oh);
    SoftCursorRestore();
    rcCursorHidden = True;
  }

  rcCursorX = x;
  rcCursorY = y;

  if (softSet && !(rcLockSet && SoftCursorInLockedArea())) {
    SoftCursorSave();
    SoftCursorDraw();
    rcCursorHidden = False;
  }

  if (!softSet)
    return;

  /* one put for where it was and where it is, so it does not flicker */
  SoftCursorRect(&nx, &ny, &nw, &nh);
  if (ow <= 0 || oh <= 0) {
    PutImageRect(nx, ny, nw, nh);
  } else if (nw <= 0 || nh <= 0) {
    PutImageRect(ox, oy, ow, oh);
  } else {
    int x0 = ox < nx ? ox : nx, y0 = oy < ny ? oy : ny;
    int x1 = ox + ow > nx + nw ? ox + ow : nx + nw;
    int y1 = oy + oh > ny + nh ? oy + oh : ny + nh;

    PutImageRect(x0, y0, x1 - x0, y1 - y0);
  }
}

/* where the cursor is, cut down to the framebuffer */
static void
SoftCursorRect(int *x, int *y, int *w, int *h)
{
  *x = rcCursorX - curHotX;
  *y = rcCursorY - curHotY;
  *w = curWidth;
  *h = curHeight;

  if (*x < 0) { *w += *x; *x = 0; }
  if (*y < 0) { *h += *y; *y = 0; }
  if (*x + *w > si.framebufferWidth)
    *w = si.framebufferWidth - *x;
  if (*y + *h > si.framebufferHeight)
    *h = si.framebufferHeight - *y;
  if (*w < 0)
    *w = 0;
  if (*h < 0)
    *h = 0;
}

static void
SoftCursorSave(void)
{
  int bpp = myFormat.bitsPerPixel / 8;
  int x, y, w, h, q;

  SoftCursorRect(&x, &y, &w, &h);
  for (q = 0; q < h; q++)
    memcpy(softSaved + (size_t)q * w * bpp, ImageRow(x, y + q),
	   (size_t)w * bpp);
}

static void
SoftCursorRestore(void)
{
  int bpp = myFormat.bitsPerPixel / 8;
  int x, y, w, h, q;

  SoftCursorRect(&x, &y, &w, &h);
  for (q = 0; q < h; q++)
    memcpy(ImageRow(x, y + q), softSaved + (size_t)q * w * bpp,
	   (size_t)w * bpp);
}

static void
SoftCursorDraw(void)
{
  int bpp = myFormat.bitsPerPixel / 8;
  int x0 = rcCursorX - curHotX, y0 = rcCursorY - curHotY;
  int x, y;

  for (y = 0; y < curHeight; y++) {
    if (y0 + y < 0 || y0 + y >= si.framebufferHeight)
      continue;
    for (x = 0; x < curWidth; x++) {
      if (x0 + x < 0 || x0 + x >= si.framebufferWidth || !ShapeOpaque(x, y))
	continue;
      memcpy(ImageRow(x0 + x, y0 + y),
	     &curSource[((size_t)y * curWidth + x) * bpp], (size_t)bpp);
    }
  }
}

static void
FreeSoftCursor(void)
{
  if (!softSet)
    return;

  if (!rcCursorHidden) {
    int cx, cy, cw, ch;

    SoftCursorRestore();
    SoftCursorRect(&cx, &cy, &cw, &ch);
    PutImageRect(cx, cy, cw, ch);
  }

  free(softSaved);
  softSaved = NULL;
  softSet = False;
}
