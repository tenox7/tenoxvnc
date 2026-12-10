/*
 *  Copyright (C) 2026 TenoxVNC.  All Rights Reserved.
 *
 *  This is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This software is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this software; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA  02111-1307,
 *  USA.
 */

/*
 * xui.h - DECwindows XUI, the X of VAX/VMS 5.x.  Its Xt is X11R3, so the
 * R4 calls the viewer makes are in xui.c, done with the R3 ones.  vms.h
 * includes this when Intrinsic.h does not define XtSpecificationRelease.
 */

#ifndef XUI_H
#define XUI_H

#include <stddef.h>

typedef char *XtPointer;		/* R3 says caddr_t */
typedef int (*XErrorHandler)();
typedef int (*XIOErrorHandler)();

#define coreWidgetClass widgetClass
#define XtNvisual "visual"		/* R3's Shell has none: it is ignored */

#define XtOffsetOf(type, field) offsetof(type, field)
#define XtIsWidget(w) ((w) != NULL)	/* R3 has no gadgets to tell apart */

/* XUI's Xlib.h declares XListPixmapFormatValues, but Xlib has neither name:
   xui.c reads the list from the Display, and XFree knows it is not Xlib's. */
#define XListPixmapFormats XuiListPixmapFormats
#define XFree XuiFree

/* Root window events cannot be sent to a widget: the cut buffer is still
   read on <Enter>. */
#define _XtRegisterWindow(win, w) ((void)0)

/* R3 returns nothing from these */
#define XtAppSetErrorHandler XuiSetErrorHandler
#define XtAppAddActions XuiAddActions

extern Widget XtVaAppInitialize(XtAppContext *app, String appClass,
				XrmOptionDescRec *options, Cardinal nOptions,
				int *argc, String *argv, String *fallback,
				...);
extern Widget XtVaCreateManagedWidget(String name, WidgetClass wc,
				      Widget parent, ...);
extern Widget XtVaCreatePopupShell(const char *name, WidgetClass wc,
				   Widget parent, ...);
extern void XtVaSetValues(Widget w, ...);
extern void XtVaGetValues(Widget w, ...);
extern void XtVaGetApplicationResources(Widget w, XtPointer base,
					XtResource *res, Cardinal nres, ...);
extern void XtGetApplicationResources();
extern void XtCallActionProc(Widget w, const char *name, XEvent *ev,
			     String *params, Cardinal nparams);
extern XPixmapFormatValues *XuiListPixmapFormats(Display *d, int *count);
extern int XuiFree(void *p);
extern XtErrorHandler XuiSetErrorHandler(XtAppContext app, XtErrorHandler h);
extern void XuiAddActions(XtAppContext app, XtActionsRec *a, Cardinal n);

#endif /* XUI_H */
