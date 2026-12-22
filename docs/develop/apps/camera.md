# Camera

## Design

| Camera at 2× | Gallery |
| --- | --- |
| ![The zoom scale at 2x beside a lighthouse scene, the shutter and the latest photo](../../pictures/camera.png) | ![The third of three photos](../../pictures/gallery.png) |

**Built: the first version.** Z/C zoom from 1× to 3×, Fn+F/X/Z/C pan when zoomed, Enter or 6
saves the zoomed part of the full frame as a PNG in `~/photos`, named by the local time, and
4 opens Gallery. A held key takes one photo. The screen goes on while a photo is saved, which
takes the device a few seconds: the shutter stays lit, and Enter takes the next photo once it
is done. The count and thumbnail change only after a successful save; when it fails, a
notification says why. On the device the built-in camera is read with `rpicam-vid` and
`rpicam-still`, turned by 180 degrees (`--rotation 180`), as the picture is upside down
without it. Both read the whole sensor (`--mode 1640:1232:10:P`), so the viewfinder frames
what the photo keeps. The screen says `Starting the camera.` until the first frame is
there. Out of the front the app lets go of the camera, for other programs, and starts it
again when it is back. A USB webcam is read through V4L2 (YUYV only); in the emulator `QUBIX_CAMERA` gives a drawn test scene or a PNG. The camera
screen fills the display without the bars; Gallery has them, with the photo from edge to
edge between them. Fn+H lists the keys of the camera screen. Gallery opens on the newest; Z goes to older photos and C to newer ones,
wrapping at the ends. Esc returns to the same zoom and framing. Tested headless, with
stand-ins for the camera programs. On the device, checked on Dec 21, 2026: the picture is upright,
a photo shows what the viewfinder framed at 1× and zoomed, one press takes one photo, and
the sensor is free while the app is out of the front. A webcam is untested.

At 1×, fit the entire photo on the screen. Keep its proportions
and use the side margins for controls. Leave the image clear from edge to
edge. The framing you see is what you save.

| Sketch · Full frame at 1× | Sketch · Zoomed to 2× |
| --- | --- |
| ![A lighthouse, birds and a boat between the zoom scale and shutter controls](../../pictures/sketch-camera-full.png) | ![Close view of the lighthouse with the zoom marker at 2×](../../pictures/sketch-camera-zoom.png) |

**Aperture** keeps the controls in two narrow strips. A marker on the left
scale follows the zoom level. On the right, the aperture icon flashes when
you take a photo. After a successful save, the count increases and the
thumbnail above `4` shows the latest shot. A failed save leaves both unchanged.

The sketches use an illustrated 4∶3 scene and example zoom levels.

Press `C` to zoom in and `Z` to zoom out. Enter or `6` takes a photo.
Press `4` to open Gallery. Use `Z/C` there to browse the shots.
Esc returns to the same framing.
