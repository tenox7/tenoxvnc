/*
 * maccompat.h - the X and Xt names the shared code uses, for the native
 * macOS (Cocoa) build.  vncviewer.h includes it instead of the X headers.
 * POSIX is the real one here, so unlike win32/ there is nothing to shim.
 */

#ifndef MACCOMPAT_H
#define MACCOMPAT_H

#include <stddef.h>

/* The Cocoa headers, which the macos/ files read first, have a Boolean and
   a Cursor of their own. */
#ifdef __OBJC__
#define Boolean XtBoolean
#define Cursor XtCursor
#endif

/* vncviewer.c's main(); the real one in macxt.m sets up and calls it */
#define main MacMain
extern int MacMain(int argc, char **argv);

typedef int Bool;
#define True 1
#define False 0
#define None 0L
#define CurrentTime 0L

typedef char Boolean;
typedef char *String;
typedef unsigned int Cardinal;
typedef unsigned short Dimension;
typedef short Position;
typedef void *XtPointer;
typedef unsigned long XID;
typedef XID Window, Drawable, Cursor, Colormap, Pixmap, KeySym;
typedef unsigned long Atom, Time;
typedef struct _MacWidget *Widget;
typedef struct _MacDisplay Display;
typedef struct _MacGC *GC;
typedef struct _MacVisual Visual;
typedef struct _MacImage XImage;
typedef struct _MacAppContext *XtAppContext;
typedef unsigned long XtInputId, XtIntervalId, XtInputMask;
typedef union { int type; long pad[24]; } XEvent;
typedef struct { int type; } XErrorEvent;

typedef unsigned char CARD8;
typedef unsigned short CARD16;
typedef unsigned int CARD32;		/* long is 64 bits here */

/* argsresources.c's option and resource tables */
typedef enum {
  XrmoptionNoArg, XrmoptionIsArg, XrmoptionStickyArg, XrmoptionSepArg,
  XrmoptionResArg, XrmoptionSkipArg, XrmoptionSkipLine, XrmoptionSkipNArgs
} XrmOptionKind;

typedef struct {
  char *option;
  char *specifier;
  XrmOptionKind argKind;
  XtPointer value;
} XrmOptionDescRec;

typedef struct {
  String resource_name;
  String resource_class;
  String resource_type;
  Cardinal resource_size;
  Cardinal resource_offset;
  String default_type;
  XtPointer default_addr;
} XtResource;

typedef void (*XtActionProc)(Widget, XEvent *, String *, Cardinal *);
typedef struct { String string; XtActionProc proc; } XtActionsRec;
typedef void (*XtInputCallbackProc)(XtPointer, int *, XtInputId *);

#define XtRBool		"Bool"
#define XtRInt		"Int"
#define XtRString	"String"
#define XtRImmediate	"Immediate"
#define XtNborderWidth	"borderWidth"
#define XtNsensitive	"sensitive"
#define XtIMAll		7L
#define XtInputReadMask	1L
#define XtOffsetOf(type, field)	((Cardinal)offsetof(type, field))
#define XtNumber(arr)	((Cardinal)(sizeof(arr) / sizeof((arr)[0])))

typedef struct {
  unsigned long pixel;
  unsigned short red, green, blue;
  char flags, pad;
} XColor;
#define DoRed		1
#define DoGreen		2
#define DoBlue		4

typedef struct { unsigned long foreground; } XGCValues;
#define GCForeground	4L

/* the X and Xt calls themselves, in macxt.m */
extern Widget XtVaAppInitialize(XtAppContext *app, String appClass,
				XrmOptionDescRec *options, Cardinal numOptions,
				int *argc, char **argv, String *fallback, ...);
extern Display *XtDisplay(Widget w);
extern Window XtWindow(Widget w);
extern Atom XInternAtom(Display *dpy, const char *name, Bool onlyIfExists);
extern void XtRealizeWidget(Widget w);
extern void XtGetApplicationResources(Widget w, XtPointer base,
				      XtResource *res, Cardinal num,
				      void *args, Cardinal numArgs);
extern void XtAppAddActions(XtAppContext app, XtActionsRec *actions,
			    Cardinal num);
extern XtInputMask XtAppPending(XtAppContext app);
extern void XtAppProcessEvent(XtAppContext app, XtInputMask mask);
extern XtInputId XtAppAddInput(XtAppContext app, int source,
			       XtPointer condition, XtInputCallbackProc proc,
			       XtPointer closure);
extern void XtRemoveInput(XtInputId id);
extern void XtVaSetValues(Widget w, ...);
extern int XBell(Display *dpy, int percent);
extern int XMapRaised(Display *dpy, Window w);
extern int XSync(Display *dpy, Bool discard);
extern int XStoreColor(Display *dpy, Colormap cmap, XColor *color);
extern int XChangeGC(Display *dpy, GC gc, unsigned long mask,
		     XGCValues *values);
extern int XFillRectangle(Display *dpy, Drawable d, GC gc, int x, int y,
			  unsigned int w, unsigned int h);
extern int XCopyArea(Display *dpy, Drawable src, Drawable dst, GC gc,
		     int srcX, int srcY, unsigned int w, unsigned int h,
		     int dstX, int dstY);

#endif /* MACCOMPAT_H */
