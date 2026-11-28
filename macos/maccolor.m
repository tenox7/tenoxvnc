/*
 * maccolor.m - the pixel format asked of the server, which is also the
 * format of the local image, so nothing is ever translated.  The Cocoa side
 * of color.c: full color is a 32 bit image, the reduced levels an 8 bit
 * one whose color table is the level's color cube.
 */

#import <Cocoa/Cocoa.h>
#include "vncviewer.h"
#include "macvnc.h"

unsigned long colorToPixel[256];
Bool useColorMap = False;
Colormap cmap;
Visual *vis;
unsigned int visdepth, visbpp;

static const struct {
  int redMax, greenMax, blueMax;
} colorLevels[] = {
  { 0, 0, 0 },			/* COLOR_FULL - not a reduced format */
  { 7, 7, 3 },			/* COLOR_MEDIUM */
  { 3, 3, 3 },			/* COLOR_LOW */
  { 1, 1, 1 }			/* COLOR_VERYLOW */
};

static int activeLevel = COLOR_FULL;


static int
Bits(int max)
{
  int n = 0;

  while (max) {
    n++;
    max >>= 1;
  }
  return n;
}

static void
SetColorFormat(void)
{
  activeLevel = appData.colorLevel;
  myFormat.trueColor = 1;
  myFormat.bigEndian = 0;

  /* B, G, R, X in memory: what Quartz draws fastest */
  if (activeLevel == COLOR_FULL) {
    visbpp = 32;
    visdepth = 24;
    myFormat.bitsPerPixel = 32;
    myFormat.depth = 24;
    myFormat.redMax = 255;
    myFormat.greenMax = 255;
    myFormat.blueMax = 255;
    myFormat.redShift = 16;
    myFormat.greenShift = 8;
    myFormat.blueShift = 0;

    fprintf(stderr, "Using 24 bit true color.  Pixel format:\n");
    PrintPixelFormat(&myFormat);
    return;
  }

  visbpp = 8;
  visdepth = 8;
  myFormat.bitsPerPixel = 8;
  myFormat.redMax = colorLevels[activeLevel].redMax;
  myFormat.greenMax = colorLevels[activeLevel].greenMax;
  myFormat.blueMax = colorLevels[activeLevel].blueMax;
  myFormat.redShift = 0;
  myFormat.greenShift = Bits(myFormat.redMax);
  myFormat.blueShift = myFormat.greenShift + Bits(myFormat.greenMax);
  myFormat.depth = myFormat.blueShift + Bits(myFormat.blueMax);

  fprintf(stderr, "Using %s.  Pixel format:\n", ColorModeName());
  PrintPixelFormat(&myFormat);
}

void
SetVisualAndCmap(void)
{
  SetColorFormat();
}

void
ReloadColorFormat(void)
{
  SetColorFormat();
}

Bool
ColorLevelSettable(void)
{
  return True;			/* the image is remade for every connection */
}

const char *
ColorModeName(void)
{
  static char name[16];

  if (activeLevel == COLOR_FULL)
    snprintf(name, sizeof(name), "%dbit", visdepth);
  else
    snprintf(name, sizeof(name), "bgr%d%d%d", Bits(myFormat.blueMax),
	     Bits(myFormat.greenMax), Bits(myFormat.redMax));

  return name;
}

/* the color cube of a reduced level, R G B by the pixel the server sends */
void
MacColorTable(unsigned char *rgb)
{
  int i;

  for (i = 0; i < 256; i++) {
    int r = (i >> myFormat.redShift) & myFormat.redMax;
    int g = (i >> myFormat.greenShift) & myFormat.greenMax;
    int b = (i >> myFormat.blueShift) & myFormat.blueMax;

    if (i >> myFormat.depth)
      r = g = b = 0;		/* past the end of the cube */

    rgb[i * 3] = (unsigned char)(myFormat.redMax ?
				 r * 255 / myFormat.redMax : 0);
    rgb[i * 3 + 1] = (unsigned char)(myFormat.greenMax ?
				     g * 255 / myFormat.greenMax : 0);
    rgb[i * 3 + 2] = (unsigned char)(myFormat.blueMax ?
				     b * 255 / myFormat.blueMax : 0);
  }
}
