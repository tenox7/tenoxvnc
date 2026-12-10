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
 * vms.h - OpenVMS declarations, included from vncviewer.h.
 *
 * Only the C runtime differences are left here: DECwindows supplies the
 * Xlib and Xt that everything else is built on.
 */

#ifndef VMS_H
#define VMS_H

/*
 * /NAMES=UPPERCASE folds the Pause() action in misc.c onto the same external
 * name as the CRTL's pause(), so give ours a name of its own.  The "Pause"
 * action string in the table in argsresources.c is a string literal, so it is
 * untouched and translations keep working.
 */

#define Pause VncPause

/*
 * DEC C's library before OpenVMS 7.0 (VAX/VMS 5.5) has no strcasecmp,
 * strdup or ioctl: vms.c has the first ones, and without FIONBIO the socket
 * stays blocking and is read only when select() says so.  The vms5 folder
 * has the <sys/...> headers that DEC C 5 does not find.
 */

#if defined(__CRTL_VER) && __CRTL_VER < 70000000
#define VMS_OLD_CRTL
#define strcasecmp VmsStrcasecmp
#define strncasecmp VmsStrncasecmp
#define strdup VmsStrdup
extern int VmsStrcasecmp(const char *a, const char *b);
extern int VmsStrncasecmp(const char *a, const char *b, size_t n);
extern char *VmsStrdup(const char *s);
#endif

/* DECwindows XUI, the X of VMS 5.x, has an X11R3 Xt */

#ifndef XtSpecificationRelease
#include "xui.h"
#endif

/*
 * A DEC keyboard (LK201, LK401) has no BackSpace: its <X] key gives Delete
 * and DEC programs erase backwards with it.  Its Remove key (DEC's vendor
 * keysym) deletes forward.
 */

#define VmsKeysym(ks) ((ks) == XK_Delete ? XK_BackSpace : \
		       (ks) == 0x1000FF00 ? XK_Delete : (ks))

/* vms.c */

extern Bool VmsSocketReady(int sock, int msec);
extern char *VmsPrompt(const char *prompt, Bool echo);

#endif /* VMS_H */
