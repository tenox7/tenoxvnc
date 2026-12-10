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
 * xui.c - the X11R4 Xt calls of the viewer, done with the R3 Xt of
 * DECwindows XUI (VAX/VMS 5.x).  See xui.h.  Empty everywhere else.
 */

#include "vncviewer.h"

#ifdef XUI_H

#include <stdarg.h>

#undef XtAppSetErrorHandler
#undef XtAppAddActions
#undef XFree

#define MAX_ARGS 16

/* Turn the name, value pairs of an XtVa call into an ArgList. */
static Cardinal
VaArgs(va_list ap, Arg *args)
{
  Cardinal n = 0;
  String name;

  while ((name = va_arg(ap, String)) != NULL && n < MAX_ARGS) {
    XtSetArg(args[n], name, va_arg(ap, XtArgVal));
    n++;
  }
  return n;
}

/* R3 shells don't take the keyboard by default: without the input hint the
   window manager gives them no focus (no keys, no lit title bar). */
static Cardinal
ShellArgs(va_list ap, Arg *args)
{
  XtSetArg(args[0], XtNinput, True);
  return 1 + VaArgs(ap, args + 1);
}


/*
 * R3 has no fallback resources.  Put them in the display's database: the
 * viewer has no app-defaults file on VMS, and the command line options set
 * other resources.  R3 knows only "translations", not "baseTranslations".
 */
static void
AddFallback(Display *d, String *fallback)
{
  XrmDatabase db = XtDatabase(d);
  char line[1024];
  char *p;
  int i;

  for (i = 0; fallback[i]; i++) {
    strncpy(line, fallback[i], sizeof(line) - 1);
    line[sizeof(line) - 1] = '\0';
    if ((p = strstr(line, ".baseTranslations:")) != NULL)
      memmove(p + 1, p + 5, strlen(p + 5) + 1);
    XrmPutLineResource(&db, line);
  }
}

Widget
XtVaAppInitialize(XtAppContext *app, String appClass,
		  XrmOptionDescRec *options, Cardinal nOptions,
		  int *argc, String *argv, String *fallback, ...)
{
  Display *d;
  Arg args[MAX_ARGS + 1];
  Cardinal n;
  va_list ap;

  XtToolkitInitialize();
  *app = XtCreateApplicationContext();
  d = XtOpenDisplay(*app, NULL, "vncviewer", appClass, options, nOptions,
		    argc, argv);
  if (!d) {
    fprintf(stderr, "Cannot open the display: define DECW$DISPLAY, "
	    "or use SET DISPLAY/CREATE\n");
    exit(1);
  }
  if (fallback)
    AddFallback(d, fallback);

  va_start(ap, fallback);
  n = ShellArgs(ap, args);
  va_end(ap);

  return XtAppCreateShell("vncviewer", appClass, applicationShellWidgetClass,
			  d, args, n);
}

Widget
XtVaCreateManagedWidget(String name, WidgetClass wc, Widget parent, ...)
{
  Arg args[MAX_ARGS];
  Cardinal n;
  va_list ap;

  va_start(ap, parent);
  n = VaArgs(ap, args);
  va_end(ap);
  return XtCreateManagedWidget(name, wc, parent, args, n);
}

Widget
XtVaCreatePopupShell(const char *name, WidgetClass wc, Widget parent, ...)
{
  Arg args[MAX_ARGS + 1];
  Cardinal n;
  va_list ap;

  va_start(ap, parent);
  n = ShellArgs(ap, args);
  va_end(ap);
  return XtCreatePopupShell((String)name, wc, parent, args, n);
}

void
XtVaSetValues(Widget w, ...)
{
  Arg args[MAX_ARGS];
  Cardinal n;
  va_list ap;

  va_start(ap, w);
  n = VaArgs(ap, args);
  va_end(ap);
  XtSetValues(w, args, n);
}

void
XtVaGetValues(Widget w, ...)
{
  Arg args[MAX_ARGS];
  Cardinal n;
  va_list ap;

  va_start(ap, w);
  n = VaArgs(ap, args);
  va_end(ap);
  XtGetValues(w, args, n);
}

void
XtVaGetApplicationResources(Widget w, XtPointer base, XtResource *res,
			    Cardinal nres, ...)
{
  Arg args[MAX_ARGS];
  Cardinal n;
  va_list ap;

  va_start(ap, nres);
  n = VaArgs(ap, args);
  va_end(ap);
  XtGetApplicationResources(w, base, res, nres, args, n);
}


/* R3 has no XtCallActionProc: keep the tables given to XtAppAddActions. */

#define MAX_TABLES 8
static XtActionsRec *actTable[MAX_TABLES];
static Cardinal actCount[MAX_TABLES];
static int nTables = 0;

void
XuiAddActions(XtAppContext app, XtActionsRec *a, Cardinal n)
{
  if (nTables < MAX_TABLES) {
    actTable[nTables] = a;
    actCount[nTables] = n;
    nTables++;
  }
  XtAppAddActions(app, a, n);
}

void
XtCallActionProc(Widget w, const char *name, XEvent *ev, String *params,
		 Cardinal nparams)
{
  int t;
  Cardinal i;

  for (t = nTables - 1; t >= 0; t--)
    for (i = 0; i < actCount[t]; i++)
      if (strcmp(actTable[t][i].string, name) == 0) {
	(*actTable[t][i].proc)(w, ev, params, &nparams);
	return;
      }
  fprintf(stderr, "%s: no action %s\n", programName, name);
}


/* The pixmap formats the server sent at connection time */

#define MAX_FORMATS 8
static XPixmapFormatValues pixFormats[MAX_FORMATS];

XPixmapFormatValues *
XuiListPixmapFormats(Display *d, int *count)
{
  int i;

  for (i = 0; i < d->nformats && i < MAX_FORMATS; i++) {
    pixFormats[i].depth = d->pixmap_format[i].depth;
    pixFormats[i].bits_per_pixel = d->pixmap_format[i].bits_per_pixel;
    pixFormats[i].scanline_pad = d->pixmap_format[i].scanline_pad;
  }
  *count = i;
  return pixFormats;
}

int
XuiFree(void *p)
{
  if (p != (void *)pixFormats)
    XFree(p);
  return 1;
}


/* R3's XtAppSetErrorHandler does not return the old handler. */

static void
DefaultXtError(String message)
{
  fprintf(stderr, "X Toolkit Error: %s\n", message);
  exit(1);
}

XtErrorHandler
XuiSetErrorHandler(XtAppContext app, XtErrorHandler h)
{
  XtAppSetErrorHandler(app, h);
  return DefaultXtError;
}

#else

int xuiCompiledOut = 0;		/* not an empty translation unit */

#endif /* XUI_H */
