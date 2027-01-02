# Camera

Camera takes photos with the built-in camera or a USB webcam, and shows them in Gallery. [Source](../../../apps/camera) · [How to Use It](../../1-using-qubix-os/6-apps/05-camera.md)

| Camera at 2x | Gallery |
| --- | --- |
| ![The zoom scale is at 2x beside a lighthouse scene, with the shutter and the latest photo.](../../pictures/camera.png) | ![Gallery shows the third of three photos.](../../pictures/gallery.png) |

## What It Does Now

- Zoom goes from 1x to 3x. The photo is the part of the frame that the viewfinder shows.
- A held key takes one photo.
- The shutter is lit while a photo is saved, which takes the device about two seconds. **Enter** takes the next photo once it is done.
- The viewfinder shows the newest picture of the camera, about 30 a second.
- The count and the small picture above `4` follow the photos in the folder, also when Files has deleted some meanwhile. A new photo counts
  only after it is saved. If that fails, a notification says why, such as
  `The card is full. No photo was saved.`
- Gallery opens on the newest photo. Z goes to older ones, C to newer ones, and both go around at the ends. Esc returns to
  the same zoom and the same part of the frame.
- It records no sound, so it has no choice of a microphone.
- Until the first frame is there, the screen says `The camera is starting.` That takes the device 0.6 seconds, or 1.7 when the camera programs aren't in memory.
- The small picture above `4` and the photos in Gallery are read beside the screen, so the keys never wait for them.

## Decisions

| Choice | Why |
| --- | --- |
| At 1x the whole frame fits on the screen, and the controls stand in two narrow strips beside it. | What you see is what you save, and nothing covers the picture. |
| The camera screen has no title and no hints. Fn+H lists its keys. | The picture gets the whole height of the screen. |
| The viewfinder and the photo both read the whole sensor. | Otherwise the photo would keep another part than the viewfinder showed. |
| The picture is turned by 180 degrees. | The camera is mounted upside down. |
| Behind another app, Camera lets go of the camera and starts it again when it is back. | Only one program at a time can use the camera. |
| The camera programs start without their plugins. If that fails, they start once more with them. | Loading the plugins took most of the start, and Camera uses none of them. An older version of the programs may not know how to leave them out. |
| The latest photo is read only after the first picture of the camera. | At the start the camera needs the card and the processor for itself. |
| The viewfinder runs at 30 pictures a second and not at 25. | Each one is on the screen sooner. In the dark a picture then gets light for 33 ms and not for 40, so it may have a little more noise. |
| The app keeps the camera programs, and doesn't use libcamera itself as the stock app does. | The programs now start as quickly. A library of C++ would be a new dependency, and the app would no longer be one file for every image. |
| The screen shows each picture from a tick every 10 ms, without a second task for reading. | Converting was the slow part. A picture now waits about 5 ms for the tick, and a second task would save no more than that. |
| The screen timeout waits while Camera is in front. | You look at the picture without pressing keys. |

## How It Works

The [README of Camera](../../../apps/camera/README.md) explains the code: the camera programs, the picture formats, how a photo is saved, and the limits.

## Tested

This version and the one before were measured on the device in the same way on Jan 2, 2027, without the display. The stock app, `/usr/bin/camera_app`, was measured on the day before.

| What | Before | Now | Stock App |
| --- | --- | --- | --- |
| Start to First Picture | 1.9 to 2.7 s | 0.55 to 0.6 s | 0.6 to 0.8 s |
| The Same with Nothing in Memory | 6.3 to 6.6 s | 1.7 s | 1.5 to 1.6 s |
| Pictures in a Second | 25 | 30 | 25 |
| Camera Program to Frame Buffer | 26 ms | 17 ms | Not Measured |
| Share of One Processor Core | 52% | 37% | 33% |
| Picture Stands Still for a Photo | 3.0 to 3.5 s | 1.4 to 1.6 s | Not Measured |
| Enter to Saved Photo | 2.9 to 3.5 s | 2.0 to 2.1 s | Not Measured |
| Memory of the App | 6.5 MB | 3.1 MB | Not Measured |

The room was dark, and a stand-in for the camera program gave the time to the frame buffer. The time in the sensor and on the way to the display comes on top, and nobody has measured that. Photos in daylight **haven't been tried** since this change.

- **On the device, on Dec 21, 2026:** The picture is upright. A photo shows what the viewfinder framed, at 1x and zoomed.
  One press takes one photo. Other programs can use the camera while the app is out of the front.
- It was tested **headless**, without a screen, with stand-ins for the camera programs.
- A webcam, and a CardputerZero Lite, which has no camera, **haven't been tried**.

**Next:** [Recorder](13-recorder.md) · **Back:** [The Design of the Apps](README.md)
