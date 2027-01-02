# Camera

Camera takes photos with the built-in camera or a USB webcam, and shows them in Gallery. [Source](../../../apps/camera) · [How to Use It](../../1-using-qubix-os/6-apps/05-camera.md)

| Camera at 2x | Gallery |
| --- | --- |
| ![The zoom scale is at 2x beside a lighthouse scene, with the shutter and the latest photo.](../../pictures/camera.png) | ![Gallery shows the third of three photos.](../../pictures/gallery.png) |

## What It Does Now

- Zoom goes from 1x to 3x. The photo is the part of the frame that the viewfinder shows.
- A held key takes one photo.
- The shutter is lit while a photo is saved, which takes the device a few seconds. **Enter** takes the next photo once it is done.
- The viewfinder shows the newest picture of the camera, about 25 a second.
- The count and the small picture above `4` follow the photos in the folder, also when Files has deleted some meanwhile. A new photo counts
  only after it is saved. If that fails, a notification says why, such as
  `The card is full. No photo was saved.`
- Gallery opens on the newest photo. Z goes to older ones, C to newer ones, and both go around at the ends. Esc returns to
  the same zoom and the same part of the frame.
- It records no sound, so it has no choice of a microphone.
- Until the first frame is there, the screen says `The camera is starting.`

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

The [README of Camera](../../../apps/camera/README.md) explains the code: the camera programs, the picture formats, how a photo is saved, and the limits.

## Tested

- **On the device, on Dec 21, 2026:** The picture is upright. A photo shows what the viewfinder framed, at 1x and zoomed.
  One press takes one photo. Other programs can use the camera while the app is out of the front.
- **Checked on the device** (Dec 27, 2026): The camera gives a whole picture of 704 x 528 every 40 ms. With a stand-in for the camera, a picture is in the frame buffer 27 ms after it was sent, and it was 142 ms before. Camera takes about half of one processor core. The time in the sensor and on the way to the display comes on top, and nobody has measured that.
- It was tested **headless**, without a screen, with stand-ins for the camera programs.
- A webcam, and a CardputerZero Lite, which has no camera, **haven't been tried**.

**Next:** [Recorder](13-recorder.md) · **Back:** [The Design of the Apps](README.md)
