# Camera

Camera takes photos with the built-in camera or a USB webcam, and shows them in Gallery. [Source](../../../apps/camera) · [How to Use It](../../1-using-qubix-os/6-apps/05-camera.md)

| Camera at 2x | Gallery |
| --- | --- |
| ![The zoom scale is at 2x beside a lighthouse scene, with the shutter and the latest photo.](../../pictures/camera.png) | ![Gallery shows the third of three photos.](../../pictures/gallery.png) |

## What It Does Now

- Zoom goes from 1x to 3x. The photo is the part of the frame that the viewfinder shows.
- A held key takes one photo.
- The shutter is lit while a photo is saved, which takes the device a few seconds. **Enter** takes the next photo once it is done.
- The count and the small picture above `4` change only after a photo is saved. If that fails, a notification says why, such as
  `The card is full: photo not saved.`.
- Gallery opens on the newest photo. Z goes to older ones, C to newer ones, and both go around at the ends. Esc returns to
  the same zoom and the same part of the frame.
- Until the first frame is there, the screen says `Starting the camera.`.

## Decisions

| Choice | Why |
| --- | --- |
| At 1x the whole frame fits on the screen, and the controls stand in two narrow strips beside it. | What you see is what you save, and nothing covers the picture. |
| The camera screen has no title and no hints. Fn+H lists its keys. | The picture gets the whole height of the screen. |
| The viewfinder and the photo both read the whole sensor. | Otherwise the photo would keep another part than the viewfinder showed. |
| The picture is turned by 180 degrees. | The camera is mounted upside down. |
| Behind another app, Camera lets go of the camera and starts it again when it is back. | Only one program at a time can use the camera. |
| The screen timeout waits while Camera is in front. | You look at the picture without pressing keys. |

## How It Works

| File | What It Does |
| --- | --- |
| [screen.zig](../../../apps/camera/src/screen.zig) | It draws the camera screen and Gallery. |
| [source.zig](../../../apps/camera/src/source.zig) | It says where frames come from: the camera, a webcam, or a drawn scene. |
| [rpicam.zig](../../../apps/camera/src/rpicam.zig) | It runs the built-in camera. `rpicam-vid` streams the viewfinder. For a photo it stops, `rpicam-still` takes one frame of 1640 x 1232 pixels, and the viewfinder starts again. |
| [v4l2.zig](../../../apps/camera/src/v4l2.zig) | It runs a USB webcam through V4L2, the video interface of Linux. It reads only the format YUYV, so a webcam that sends only MJPEG is refused. |
| [image.zig](../../../apps/camera/src/image.zig) | It handles zoom, pan, scaling and colours. |
| [photos.zig](../../../apps/camera/src/photos.zig) | It manages the folder `~/photos`. A photo such as `photo-20261220-141502.png` has the ending `.part` until it is whole. |

In the emulator, [`QUBIX_CAMERA`](README.md#samples-for-hardware-that-isnt-there) gives a drawn scene or a picture.

## Tested

- **On the device, on Dec 21, 2026:** The picture is upright. A photo shows what the viewfinder framed, at 1x and zoomed.
  One press takes one photo. Other programs can use the camera while the app is out of the front.
- It was tested **headless**, without a screen, with stand-ins for the camera programs.
- A webcam, and a CardputerZero Lite, which has no camera, **haven't been tried**.

**Next:** [Recorder](13-recorder.md) · **Back:** [The Design of the Apps](README.md)
