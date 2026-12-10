# TenoxVNC

VNC viewer for vintage Unix, VMS, Windows & macOS in plain C, X11, Win32/GDI and Cocoa.

Based on TightVNC, with TigerVNC feature backports (dynamic desktop resizing, continuous updates, fence, desktop name, ZRLE).

![TenoxVNC running on HP-UX](tenoxvnc.png)

Mostly used to run a modern web browser on vintage hardware, via
[VNCBRAVE](https://github.com/tenox7/vncbrave) (Brave) and
[VNCFOX](https://github.com/tenox7/vncfox) (Firefox).

## Downloads

Statically linked binaries for many OSes available under [Releases](https://github.com/tenox7/tenoxvnc/releases).


## Connection Parameters

Shown when no server is given on the command line.

![Connection dialog](connect.png)

- **Server** — `host`, `host:display` or `host::port`.
- **Password** — VNC password, sent only if the server asks.
- **Shared** *(server)* — don't kick off other viewers.
- **View only** *(client)* — never send keyboard or mouse.
- **Continuous updates** *(server)* — server pushes updates unrequested.
- **Resize remote desktop** *(server)* — window resize resizes the server framebuffer.
- **Encoding** *(server)* — Auto, Tight, ZRLE, Hextile or Raw.
- **JPEG** *(server)* — allow lossy JPEG in Tight.
- **Quality** *(server)* — JPEG quality 0-9.
- **Compress** *(server)* — zlib level 0-9, auto = 1.
- **Color** *(server)* — Full, Medium (BGR233), Low (BGR222), Very low (BGR111).
- **True color** *(client)* — force a TrueColor X visual.
- **Own colormap** *(client)* — force PseudoColor with a private colormap.
- **Depth** *(client)* — X visual depth 8/15/16/24/32, needs True color.

The F8 menu's **Settings...** reopens the same options during a session.
Encoding, JPEG, quality and compression apply straight away; Shared and Color
reconnect to the same server; True color, Own colormap and Depth are greyed
out, since an X visual cannot change under a window that is already up.

## Supported Platforms

- AIX 4.x; 5.x
- DG/UX 4.x
- Dell UNIX SVR4 2.2
- HP-UX 10.x; 11.x
- IRIX 5.x; 6.x
- Tru64 (DEC Unix / OSF/1) 5.x
- SCO OpenServer 5.x; 6.x
- SCO UnixWare 7.x
- SINIX-N & Z 5.x 
- SunOS 4.x; 5.x (Solaris)
- VAX/VMS 5.5 (DECwindows XUI); OpenVMS 7.x; 8.x
- Windows NT 3.x; 4.x
- PINT 3.5 and 4.0 (Windows NT on the Raspberry Pi)
- macOS 10.13 and up, Intel and Apple Silicon (`tenoxvnc-macos.dmg`)

## Build for macOS

```
make -f Makefile.mac          # macbuild/TenoxVNC.app
make -f Makefile.mac release  # signed and notarized macbuild/TenoxVNC.dmg
```

On the Mac, Command is Alt. Option types its characters. F8 is Fn-F8.

## Build for PINT

PINT is Windows NT on the Raspberry Pi. Build TenoxVNC with the PINT SDK in Docker
([tenox7/pint40sdk](https://hub.docker.com/r/tenox7/pint40sdk) for PINT 4.0,
[tenox7/pint35sdk](https://hub.docker.com/r/tenox7/pint35sdk) for PINT 3.5;
its page tells how to set it up once):

```
docker run --rm -v msvc-arm32:/opt/msvc -v "$PWD":/src tenox7/pint40sdk nmake -f Makefile.w32
```

## Credits

- TightVNC (Constantin Kaplinsky, AT&T Labs Cambridge)
- TigerVNC extensions (Cendio AB)
- zlib (Gailly/Adler)
- IJG jpeg-6b.
