

CC = gcc
INCS = -I.
CFLAGS = -O2 $(INCS) -DMITSHM $(DEFS)
LDFLAGS = -lXt -lXext -lX11 -lm
TARGET = tenoxvnc
# Compile-time switches:
#   VNCSTATS=true    diagnostics page under the F8 menu, off by default
#   HWCURSOR=false   never let the X server draw the remote cursor; the F8
#                    menu switches it either way at run time regardless
DEFS = $(VNCSTATS:true=-DVNCSTATS) $(HWCURSOR:false=-DNO_HW_CURSOR)

VIEWER_SRCS = argsresources.c caps.c color.c cursor.c desktop.c dialogs.c \
	fullscreen.c listen.c misc.c popup.c rfbproto.c selection.c shm.c \
	sockets.c stats.c tunnel.c vncviewer.c vncauth.c d3des.c xwidgets.c \
	scroll.c

# corre.c hextile.c rre.c tight.c zlibenc.c zrle.c are #included by rfbproto.c

CODEC_OBJS = zlib.o jpeg.o

OBJECTS = $(VIEWER_SRCS:.c=.o) $(CODEC_OBJS)

# Auto detect OS
all:
	@s=`uname -s`; r=`uname -r`; v=`uname -v`; m=`uname -m`; \
	case "$$s" in \
	  Linux)   t=linux;; \
	  Darwin)  t=macos;; \
	  SunOS)   case "$$r" in 4.*) t=sunos4;; *) t=solaris;; esac;; \
	  AIX)     case "$$v" in 3) t=aix3;; *) t=aix;; esac;; \
	  OSF1)    t=osf1;; \
	  NetBSD)  t=netbsd;; \
	  FreeBSD) t=freebsd;; \
	  OpenBSD) t=openbsd;; \
	  DragonFly) t=dragonfly;; \
	  HP-UX)   case "$$r" in \
	             *.09.*) t=hpux9;; \
	             *.10.*) t=hpux10;; \
	             *.11.31*) case "$$m" in ia64) t=hpux1131ia64;; *) t=hpux1131;; esac;; \
	             *.11.2*) t=hpux1120;; \
	             *) t=hpux11;; \
	           esac;; \
	  IRIX*)   case "$$r" in 5.*) t=irix53;; *) t=irix65;; esac;; \
	  UnixWare|UNIX_SV) t=unixware;; \
	  SCO_SV)  case "$$v" in 6.*) t=osr6;; *) t=osr5;; esac;; \
	  ReliantUNIX*) t=reliant;; \
	  SINIX-Z) t=sinixz;; \
	  dgux)    t=dgux;; \
	  *) case "$$r $$m" in \
	       "4.0 i386") t=dellunix;; \
	       *) echo "$$s not known here, building with the defaults"; t=$(TARGET);; \
	     esac;; \
	esac; \
	echo "=> make $$t"; \
	$(MAKE) $$t

# Only hosts with git stamp the version; SVR make chokes on a phony prereq
VERSTAMP =

$(TARGET): $(VERSTAMP) $(OBJECTS)
	$(CC) $(OBJECTS) -o $(TARGET) $(LDFLAGS)

# version.h gets the latest git tag; no-op without git
version:
	@v=`git describe --tags --abbrev=0 2>/dev/null`; test -n "$$v" || exit 0; \
	sed 's/TENOXVNC_VERSION ".*"/TENOXVNC_VERSION "'"$$v"'"/' \
	  version.h > version.tmp; \
	cmp -s version.tmp version.h || \
	  { echo "=> version $$v"; cp version.tmp version.h; }; \
	rm -f version.tmp

# POSIX suffix rule, not a GNU "%.o: %.c" pattern rule: HP-UX native make
# ignores pattern rules and its built-in .c.o has no -o $@
.SUFFIXES: .c .o

.c.o:
	$(CC) $(CFLAGS) -c $< -o $@

linux:
	$(MAKE) VERSTAMP=version CFLAGS="-O2 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-lXt -lXext -lX11 -lm" $(TARGET)

macos:
	$(MAKE) VERSTAMP=version CFLAGS="-O2 $(INCS) -DMITSHM -I/opt/X11/include $(DEFS)" \
	  LDFLAGS="-L/opt/X11/lib -lXt -lXext -lX11 -lm" $(TARGET)

solaris:
	$(MAKE) CFLAGS="-O2 $(INCS) -DMITSHM -I/usr/openwin/include $(DEFS)" \
	  LDFLAGS="-L/usr/openwin/lib -R/usr/openwin/lib -lXt -lXext -lX11 -lm -lsocket -lnsl" $(TARGET)

# OpenWindows 3 is X11R4. Sockets are in libc and ld records -L for ld.so.
sunos4:
	$(MAKE) CC=gcc CFLAGS="-O2 $(INCS) -DMITSHM -I/usr/openwin/include $(DEFS)" \
	  LDFLAGS="-L/usr/openwin/lib -lXt -lXext -lX11 -lm" $(TARGET)

# All HP-UX targets need gmake and build with the bundled HP ANSI C compiler,
# which is at the same path on every release from 10.20 up.
HPUX_CC = /opt/ansic/bin/cc

# hpux9 uses X11R5 which has no XShm headers.
hpux9:
	$(MAKE) CC=cc CFLAGS="-Ae -O $(INCS) -I/usr/include/X11R5 -I/usr/contrib/X11R5/include $(DEFS)" \
	  LDFLAGS="-L/usr/lib/X11R5 -L/usr/contrib/X11R5/lib -lXt -lXext -lX11 -lm" $(TARGET)

# On 10.20 Xt is a static archive in /usr/contrib, hence explicit -lSM -lICE.
hpux10:
	$(MAKE) CC=$(HPUX_CC) CFLAGS="-Ae -O $(INCS) -DMITSHM -I/usr/include/X11R6 -I/usr/contrib/X11R6/include $(DEFS)" \
	  LDFLAGS="-L/usr/lib/X11R6 -L/usr/contrib/X11R6/lib -lXt -lSM -lICE -lXext -lX11 -lm" $(TARGET)

# 11i keeps all X11 headers in /usr/include/X11 and ships the shared libs only
# as /usr/lib/X11R6/libFOO.<N> — there are no libFOO.sl aliases, so ld cannot
# resolve -lXt and the libraries have to be named by full path.
HPUX11_X11 = /usr/lib/X11R6
HPUX11_XLIBS = $(HPUX11_X11)/libXt.3 $(HPUX11_X11)/libSM.2 $(HPUX11_X11)/libICE.2 \
  $(HPUX11_X11)/libXext.3 $(HPUX11_X11)/libX11.3

hpux11:
	$(MAKE) CC=$(HPUX_CC) CFLAGS="-Ae +O3 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="$(HPUX11_XLIBS) -lm" $(TARGET)

# 11i v1.5/v2 (11.20-11.23). Same /usr/lib/X11R6 layout with .sl aliases as
# 11.31 PA-RISC.
hpux1120:
	$(MAKE) CC=$(HPUX_CC) \
	  CFLAGS="-Ae +O3 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-L/usr/lib/X11R6 -lXt -lSM -lICE -lXext -lX11 -lm" $(TARGET)

# 11.31 on PA-RISC 2.0. Unlike 11i v1 this one does ship libFOO.sl aliases, so
# plain -l works.
hpux1131:
	$(MAKE) CC=$(HPUX_CC) \
	  CFLAGS="-Ae +O3 +DA2.0 +DS2.0 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-L/usr/lib/X11R6 -lXt -lSM -lICE -lXext -lX11 -lm" $(TARGET)

# 11.31 on Itanium; 11.31 also runs on PA-RISC, hence both are matched above.
# /usr/lib and /usr/lib/X11R6 are PA-RISC SOM: "Mismatched ABI (not an ELF
# file)". The ELF libs are in /usr/lib/hpux32, the aCC default. No gcc here.
hpux1131ia64:
	$(MAKE) CC=/opt/ansic/bin/aCC \
	  CFLAGS="-Ae +O3 +DSitanium2 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-L/usr/lib/hpux32 -lXt -lSM -lICE -lXext -lX11 -lm" $(TARGET)

aix:
	$(MAKE) CFLAGS="-O2 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-lXt -lXext -lX11 -lm" $(TARGET)

# AIX 3.2.5 ships XShm.h but its libXext has no XShm calls.
aix3:
	$(MAKE) CFLAGS="-O2 $(INCS) $(DEFS)" \
	  LDFLAGS="-lXt -lXext -lX11 -lm" $(TARGET)

# libXt.so pulls in the Smc*/Ice* session-management calls but does not record
# a dependency on them, so -lSM -lICE have to be named explicitly.
unixware:
	$(MAKE) CC=/usr/ccs/bin/cc CFLAGS="-O2 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-lXt -lSM -lICE -lXext -lX11 -lm -lsocket -lnsl" $(TARGET)

# OpenServer 5 and 6 both report uname -s SCO_SV, only uname -v distinguishes
# them (5.0.7 vs 6.0.0). On 6 the X11 tree moved to /usr/X11R6.
osr5:
	$(MAKE) CC=/udk/usr/ccs/bin/cc CFLAGS="-O $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-lXt -lSM -lICE -lXext -lX11 -lsocket -lnsl -lm" $(TARGET)

osr6:
	$(MAKE) CC=/udk/usr/ccs/bin/cc CFLAGS="-O -I/usr/X11R6/include $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-L/usr/X11R6/lib -lXt -lSM -lICE -lXext -lX11 -lsocket -lnsl -lm" $(TARGET)

# X11 headers and libFOO.so links come with the SINIX/windows Development
# package (siwind), which is not part of the base install.
reliant:
	$(MAKE) CFLAGS="-O2 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-lXt -lXext -lX11 -lsocket -lnsl -lm" $(TARGET)

# SINIX-Z keeps gcc in /usr/local/bin, off the default PATH. Its SVR4.0 libc
# has no strcasecmp or wait3, so those come from libucb, linked after -lc so
# that libc still wins for everything else.
sinixz:
	$(MAKE) CC=/usr/local/bin/gcc CFLAGS="-O2 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-lXt -lXext -lX11 -lsocket -lnsl -lm -lc /usr/ucblib/libucb.a" $(TARGET)

# Dell UNIX System V Release 4.0 Issue 2.2 (Intel): Dell's cc in ANSI mode
# (-Xa; its default, -Xt, keeps K&R's unsigned promotions). X11R5 is in
# /usr/X5 (/usr/lib's libX11.so is X11R4's). Its SVR4.0 libc has no
# strcasecmp, so libucb comes after -lc, as on SINIX-Z. Its cc refuses
# -c with -o x.o ("-o would overwrite x.o"), so the .c.o rule above does not
# work: this compiles each file in a loop. uname -s is the host's name, so
# "all" picks this for release 4.0 on i386.
DELLUNIX_CC = cc -Xa -O $(INCS) -I/usr/X5/include -DMITSHM $(DEFS)

dellunix:
	@for f in $(VIEWER_SRCS) zlib.c jpeg.c; do \
	  echo "$(DELLUNIX_CC) -c $$f"; $(DELLUNIX_CC) -c $$f || exit 1; \
	done
	cc -o $(TARGET) $(OBJECTS) -L/usr/X5/lib -lXt -lXext -lX11 -lsocket -lnsl -lm \
	  -lc /usr/ucblib/libucb.a

# DG/UX R4.20 ships gcc 2.7.2 as its system compiler. Its X11R5 has MIT-SHM
# in libXext but no XShm.h, so like hpux9 this builds without it. Its cpp
# cannot parse the ULL in ULLONG_MAX, so zlib.h gets Z_U8 up front. The
# link-time libXt.so hides _XtRegisterWindow, so the real one is named.
dgux:
	$(MAKE) CC=gcc CFLAGS="-O2 $(INCS) -DZ_U8='unsigned long long' $(DEFS)" \
	  LDFLAGS="/usr/dglib/libXt.so.2 -lXext -lX11 -lsocket -lnsl -lm" $(TARGET)

# DEC C defaults to K&R mode on V4.0 and leaves __STDC__ undefined, so zlib.h
# #defines const away and every prototype using it stops matching its
# definition.  -std is DEC C's relaxed ANSI mode, the analogue of HP's -Ae.
osf1:
	$(MAKE) CC=cc CFLAGS="-std -O2 $(INCS) -DMITSHM $(DEFS)" \
	  LDFLAGS="-lXt -lXext -lX11 -lm" $(TARGET)

# MIPSpro cc, -woff mutes unused-variable warnings. mips3 runs on any 6.5 box,
# mips4 needs R5000 or newer. MIPS V exists on paper only, MIPSpro stops at 4.
irix65:
	$(MAKE) CC=cc CFLAGS="-n32 -mips3 -O2 $(INCS) -DMITSHM -woff 1174,1552 $(DEFS)" \
	  LDFLAGS="-n32 -mips3 -lXt -lXext -lX11 -lm" $(TARGET)

irix65mips4:
	$(MAKE) CC=cc CFLAGS="-n32 -mips4 -O2 $(INCS) -DMITSHM -woff 1174,1552 $(DEFS)" \
	  LDFLAGS="-n32 -mips4 -lXt -lXext -lX11 -lm" $(TARGET)

IRIX5_GCCLIB = /usr/tgcware/gcc45/lib/gcc/mips-sgi-irix5.3/4.5.3
IRIX5_LD = /usr/tgcware/mips-sgi-irix5.3/bin/ld

# gcc fakes _COMPILER_VERSION, so SGI's offsetof() needs MIPSpro's __INTADDR__
irix53:
	$(MAKE) $(OBJECTS) CFLAGS="-O2 $(INCS) -isystem /usr/include -U_COMPILER_VERSION $(DEFS)"
	$(IRIX5_LD) -o $(TARGET) -init __gcc_init -fini __gcc_fini \
	  /usr/lib/crt1.o $(IRIX5_GCCLIB)/irix-crti.o $(IRIX5_GCCLIB)/crtbegin.o \
	  -L$(IRIX5_GCCLIB) -L$(IRIX5_GCCLIB)/../../.. -L/usr/lib \
	  $(OBJECTS) -lXt -lXext -lX11 -lm -lgcc -lgcc_eh -lc \
	  $(IRIX5_GCCLIB)/crtend.o $(IRIX5_GCCLIB)/irix-crtn.o /usr/lib/crtn.o

# Every BSD ships its system compiler as "cc" - clang on the modern ones, gcc
# on older releases - and none of them keep X11 in its default search path.
# FreeBSD and DragonFly both use the ports layout under /usr/local.
freebsd dragonfly:
	$(MAKE) CC=cc VERSTAMP=version CFLAGS="-O2 $(INCS) -DMITSHM -I/usr/local/include $(DEFS)" \
	  LDFLAGS="-L/usr/local/lib -lXt -lXext -lX11 -lm" $(TARGET)

netbsd:
	$(MAKE) CC=cc VERSTAMP=version CFLAGS="-O2 $(INCS) -DMITSHM -I/usr/X11R7/include $(DEFS)" \
	  LDFLAGS="-L/usr/X11R7/lib -R/usr/X11R7/lib -lXt -lXext -lX11 -lm" $(TARGET)

# Xenocara still installs to /usr/X11R6.
openbsd:
	$(MAKE) CC=cc VERSTAMP=version CFLAGS="-O2 $(INCS) -DMITSHM -I/usr/X11R6/include $(DEFS)" \
	  LDFLAGS="-L/usr/X11R6/lib -lXt -lXext -lX11 -lm" $(TARGET)

clean:
	rm -f *.o $(TARGET)

install: all
	cp $(TARGET) /usr/local/bin/
	-cp tenoxvnc.man /usr/local/man/man1/tenoxvnc.1

.PHONY: all version clean install linux macos solaris sunos4 hpux9 hpux10 hpux11 hpux1120 hpux1131 hpux1131ia64 aix aix3 unixware osr5 osr6 reliant sinixz dgux osf1 irix53 irix65 irix65mips4 netbsd freebsd openbsd dragonfly
