# Camera

Camera takes photos with the built-in camera or a USB webcam, and shows them in Gallery.
[How to Use It](../../docs/1-using-qubix-os/6-apps/05-camera.md) · [Design](../../docs/3-changing-qubix-os/4-apps/12-camera.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It chooses the camera and starts the app. |
| [screen.zig](src/screen.zig) | It has the camera screen, Gallery and the steps of taking a photo. |
| [source.zig](src/source.zig) | It gives one interface to every kind of camera. |
| [rpicam.zig](src/rpicam.zig) | It runs the built-in camera. |
| [v4l2.zig](src/v4l2.zig) | It runs a USB webcam. |
| [scene.zig](src/scene.zig) | It draws the scene that stands in for a camera. |
| [image.zig](src/image.zig) | It converts colours, and does zoom, pan and scaling. |
| [photos.zig](src/photos.zig), [png.zig](src/png.zig) | They save, list and open photos. |

## How It Works

```text
rpicam-vid ─> pipe ─> newest I420 frame ─> crop and scale ─> RGB ─> viewfinder
rpicam-still ─> pipe ─> I420 frame ─> RGB ─> crop ─> PNG ─> ~/photos
```

### Which Camera

`QUBIX_CAMERA` can name one. Otherwise the app uses the drawn scene in the emulator. On the device it takes the built-in camera, or the first of `/dev/video0` to `/dev/video9`
that works.

### The Viewfinder

The app starts a program of Raspberry Pi's camera tools and reads frames from its output:

```text
rpicam-vid --nopreview --timeout 0 --codec yuv420 --width 704 --height 528 --framerate 36
           --output - --flush --mode 1640:1232:10:P --rotation 180 --encoder-libs /nonexistent
           --preview-libs /nonexistent --post-process-libs /nonexistent
```

- **`--mode`** makes the sensor use its whole area. Without it the viewfinder would show only the middle, and the photo more. **`--rotation`** turns the picture, as the camera is mounted upside down.
- **`--flush`** sends each frame when it is ready. Without it the end of a frame waits for the next one, and frames arrive in pairs.
- **`--encoder-libs`** and the two like it name a folder that isn't there. Otherwise the program loads every plugin before it opens the camera: about a second for the encoders and a quarter of one for the rest. If the program ends without a picture although there is a camera, the app starts it once more without these options, and keeps to that if it works.
- **`--framerate 36`** gives 30 pictures a second, as this sensor sends five for six that are asked for.
- **The size** is the smallest one whose third, the largest zoom, still has a pixel of the camera for each pixel of the viewfinder.
- **The frames are I420**, a format without compression: brightness for each pixel, and colour for each block of 2 x 2. A frame has 557,568 bytes.
- **Each [tick](../../docs/2-making-apps/07-how-an-app-works.md#time)**, every 10 ms, reads all that has arrived and keeps only the newest whole frame. The screen is drawn only for a new one. Only the part that shows is converted, at the size of the screen, with the standard BT.601. Y, U and V are averaged first and then converted, many columns at a time. That takes the device 4 ms, and took 14 before.
- **The pipe** gets room for a whole frame, 1 MiB instead of 64 KB. While the rest of a frame is being written the tick waits for it, up to 3 ms for each part and 20 ms in all. A frame that stays in parts waits for the next tick, so that no key waits for it.
- **Behind Gallery** the app goes on reading, every 33 ms. Otherwise an old frame would show on the way back.

### Taking a Photo

Only one program can use the camera at a time, so the app does this:

1. It keeps the zoom and the part of the frame from the moment of the key press.
2. It ends `rpicam-vid` and runs `rpicam-still` with `--timeout 300 --encoding yuv420 --width 1640 --height 1232`, the same mode and rotation, and no plugins. This may take 10 seconds. The pipe gets 1 MiB here too.
3. It starts the viewfinder again, and only then converts the photo.
4. A second task crops the photo and saves it, as this takes the device a few seconds. The screen goes on meanwhile.

The file is a PNG with 8 bits for each colour, compressed at the fastest level, and keeps every pixel of the part that the viewfinder showed. It gets its name when it is whole, and
never takes the place of another file.

### Zoom and Pan

Zoom goes from 1.0 to 3.0 in steps of a tenth, and pan moves by a quarter of the visible part. Zoom only crops, so a photo at 2x has half the width and
height. The same crop is used for the viewfinder and the photo. A pixel on the screen is the average of all pixels that it covers.

### A USB Webcam

The app uses V4L2, the video interface of Linux, directly through `ioctl` calls and four buffers that it shares with the kernel. It accepts only YUYV, a format without
compression, near 640 x 480 pixels. When several frames wait, the older ones go back to the driver unread. A photo is the newest frame. A webcam that sends only MJPEG is refused.

### Behind Other Apps

The app finishes a photo in progress and then lets go of the camera. It starts the viewfinder again when it is back in front. It also reads the names in `~/photos` again, as Files may have
removed some: the count, the small picture and Gallery follow them.

### Gallery

The kit reads photos beside the screen with [picture_reader.zig](../../kit/picture_reader.zig), row by row, and makes them smaller on the way. So a whole photo is never in memory, and no key waits. The rows show as they come, and a photo is whole after a third of a second.
The small picture above `4` is read in the same way, but only after the first picture of the camera.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/photos/photo-20261220-141502.png` | It is a photo, named by the local time. A second one in the same second gets `-2`. |
| `QUBIX_CAMERA` | It can be `scene`, the path of a PNG, `rpicam` or a device such as `/dev/video1`. |
| `QUBIX_HOME` | It gives another home folder. |
| `TZ` | It gives the time zone. Without it `/etc/localtime` counts. |

## Limits

| Limit | Why |
| --- | --- |
| A photo has up to 1640 x 1232 pixels. | It is the sensor's mode for its whole area with 2 x 2 pixels joined. |
| Gallery opens photos of up to 50 million pixels. | The device would need over seven seconds for more. |
| A PNG that stands in for the camera has up to 2048 x 1536 pixels in all, and 4,096 in a row. | The buffers have a fixed size. |
| Gallery lists the newest 1,000 photos. | The list has a fixed size. The count still includes all. |
| One photo is taken at a time. | There is one buffer for a photo. |

## When Something Fails

- If the viewfinder ends before its first frame, `rpicam-vid --list-cameras` tells whether there is a camera at all. Without one the app looks for a webcam, and then says `There is no camera.` With one it tries again with the plugins.
- If the camera is there but stops, the app says `The camera stopped.` Another program may be using it.
- A failed photo gives a message, such as `The camera gave no photo.` or `The card is full. No photo was saved.` The count does not change.
- When the app is closed while a photo is saved, it waits for the end of that.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=camera cargo run           # The drawn scene.
QUBIX_OPEN=camera QUBIX_CAMERA=/home/ada/picture.png cargo run
```

`./qubix test camera` runs the tests, as `zig build test` does in this folder. Small shell scripts stand in for the camera programs, and also fail, stop and send half a frame.
The drawn scene has a band of another colour at each edge, so a test can check the framing of a photo. The tests for V4L2 that need Linux are skipped elsewhere.
Then the real program runs without a screen and takes a photo of the scene.
