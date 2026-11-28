/*
 * macvnc.h - what the macos/ files share with each other.  Include it after
 * <Cocoa/Cocoa.h> and vncviewer.h.
 */

extern NSWindow *macWindow;
extern Bool macQuietExit;	/* set when quitting is what was asked for */

/* macxt.m */
extern void MacSetGeometry(const char *spec);
extern void MacActivate(void);

/* macdesk.m */
extern void MacMenuCommand(int id);
extern NSMenu *MacConnectionMenu(void);
extern void MacFlush(Bool force);
extern void MacCursorChanged(void);

/* the F8 menu entries, by tag */
enum {
  M_FULLSCREEN = 100, M_CONTINUOUS, M_REPAINT, M_REFRESH, M_CURSOR,
  M_HWCURSOR, M_CLIP_OUT, M_CLIP_IN, M_CTRLALTDEL, M_SENDF8, M_SETTINGS,
  M_DISMISS, M_QUIT
};

/* maccolor.c */
extern void MacColorTable(unsigned char *rgb);	/* 256 * 3 bytes */

/* maccurs.m */
extern void MacCursorInit(void);
extern NSCursor *MacCursor(void);

/* mackey.m */
extern void MacKeyEvent(NSEvent *e);
extern void MacReleaseKeys(void);

/* macmisc.m */
extern void MacActivated(Bool active);
